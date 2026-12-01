import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_models.dart';
import 'package:echo_loop/models/collection.dart' as model;
import 'package:flutter_test/flutter_test.dart';

/// 同步投影只能修改本账号拥有的社区合集；仅本机合集、其它账号和普通合集不受影响。
void main() {
  late AppDatabase database;
  late CommunityCollectionRepository repository;
  late Directory directory;
  late Dio dio;

  Future<void> addCommunity(
    String id, {
    String? remoteId,
    String? owner,
    DateTime? deprecatedAt,
    String source = 'community',
  }) => database.collectionDao.upsert(
    CollectionsCompanion.insert(
      id: id,
      name: id,
      source: Value(source),
      remoteId: Value(remoteId),
      syncOwnerUserId: Value(owner),
      deprecatedAt: Value(deprecatedAt),
      createdDate: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  );

  Future<String?> ownerOf(String id) async =>
      (await database.collectionDao.getById(id))?.syncOwnerUserId;

  setUp(() {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    directory = Directory.systemTemp.createTempSync('subscription-projection-');
    dio = Dio();
    repository = CommunityCollectionRepository(
      database: database,
      api: CommunityCollectionApi.withDio(dio),
      docsDir: () async => directory,
    );
  });

  tearDown(() async {
    await database.close();
    dio.close();
    directory.deleteSync(recursive: true);
  });

  test('用户主动订阅使用发现页名称，无元数据时使用占位名', () async {
    final entry = PublicCollectionCatalogEntry(
      id: 'r7',
      name: '老友记',
      description: null,
      coverUrl: null,
      fileCount: 0,
      publishedAt: DateTime.utc(2026),
    );

    final withMetadata = await repository.createSubscription(
      userId: 'user-a',
      remoteId: 'r7',
      metadata: entry,
    );
    final withoutMetadata = await repository.createSubscription(
      userId: 'user-a',
      remoteId: 'r8',
    );

    expect(
      (await database.collectionDao.getById(withMetadata))!.name,
      '老友记',
    );
    expect(
      (await database.collectionDao.getById(withoutMetadata))!.name,
      model.Collection.syncedCommunityPlaceholderName,
    );
  });

  test('投影无变化时不写库并返回 false，有增删时返回 true', () async {
    await addCommunity('owned', remoteId: 'r1', owner: 'user-a');
    await addCommunity('legacy', remoteId: 'r2');
    await addCommunity('other', remoteId: 'r3', owner: 'user-b');
    await addCommunity('local', source: 'local');
    final before = await database.collectionDao.getById('owned');

    expect(await repository.projectSubscriptions('user-a', {'r1'}), isFalse);
    expect(await database.collectionDao.getById('owned'), before);

    // 新增与仅本机合集同 ID 时认领原合集，不创建重复占位。
    expect(
      await repository.projectSubscriptions('user-a', {'r1', 'r2'}),
      isTrue,
    );
    expect(await ownerOf('legacy'), 'user-a');
    expect(await database.collectionDao.getAllActive(), hasLength(4));

    // 空集合只移除本账号合集，其它账号与普通合集保留。
    expect(await repository.projectSubscriptions('user-a', {}), isTrue);
    expect(await database.collectionDao.getById('owned'), isNull);
    expect(await database.collectionDao.getById('legacy'), isNull);
    expect(await ownerOf('other'), 'user-b');
    expect(await database.collectionDao.getById('local'), isNotNull);
  });

  test('转为仅本机只作用于本账号合集，下架标记不覆盖已有时间', () async {
    final deprecated = DateTime.utc(2025);
    await addCommunity('owned', remoteId: 'r1', owner: 'user-a');
    await addCommunity(
      'owned-deprecated',
      remoteId: 'r2',
      owner: 'user-a',
      deprecatedAt: deprecated,
    );
    await addCommunity('other', remoteId: 'r3', owner: 'user-b');
    await addCommunity('legacy', remoteId: 'r4');

    expect(
      await repository.detachSubscription('user-a', 'r1', unavailable: false),
      isTrue,
    );
    final detached = await database.collectionDao.getById('owned');
    expect(detached!.syncOwnerUserId, isNull);
    expect(detached.deprecatedAt, isNull);

    expect(
      await repository.detachSubscription('user-a', 'r2', unavailable: true),
      isTrue,
    );
    expect(
      (await database.collectionDao.getById('owned-deprecated'))!.deprecatedAt!
          .isAtSameMomentAs(deprecated),
      isTrue,
    );

    for (final remoteId in ['r3', 'r4', 'missing']) {
      expect(
        await repository.detachSubscription(
          'user-a',
          remoteId,
          unavailable: true,
        ),
        isFalse,
      );
    }
    expect(await ownerOf('other'), 'user-b');
    expect(
      (await database.collectionDao.getById('legacy'))!.deprecatedAt,
      isNull,
    );
  });

  test('认领旧订阅可排除指定合集；释放归属可按账号或全部', () async {
    await addCommunity('legacy-1', remoteId: 'r1');
    await addCommunity('legacy-2', remoteId: 'r2');
    await addCommunity('other', remoteId: 'r3', owner: 'user-b');
    await addCommunity('local', source: 'local');

    expect(await repository.claimLegacy('user-a', except: {'r2'}), 1);
    expect(await ownerOf('legacy-1'), 'user-a');
    expect(await ownerOf('legacy-2'), isNull);
    expect(await ownerOf('local'), isNull);
    expect(await repository.otherSyncOwners('user-a'), {'user-b'});

    expect(await repository.releaseSyncOwnership(userId: 'user-a'), 1);
    expect(await ownerOf('legacy-1'), isNull);
    expect(await ownerOf('other'), 'user-b');
    expect(await repository.releaseSyncOwnership(), 1);
    expect(await ownerOf('other'), isNull);
    expect(await repository.otherSyncOwners('user-a'), isEmpty);
  });

  test('只有本账号未补全的订阅才触发内容补全重试', () async {
    await addCommunity('owned', remoteId: 'r1', owner: 'user-a');
    expect(await repository.pendingContentIds('user-a'), isEmpty);
    await repository.createSubscription(userId: 'user-b', remoteId: 'r2');
    expect(await repository.pendingContentIds('user-a'), isEmpty);
    expect(await repository.pendingContentIds('user-b'), isNotEmpty);
  });

  test('已下架的待补全订阅不触发每轮内容补全，交由常规基线重试', () async {
    await repository.createSubscription(userId: 'user-a', remoteId: 'r1');
    expect(await repository.pendingContentIds('user-a'), isNotEmpty);

    await (database.update(database.collections)
          ..where((row) => row.remoteId.equals('r1')))
        .write(CollectionsCompanion(deprecatedAt: Value(DateTime.utc(2026))));

    expect(await repository.pendingContentIds('user-a'), isEmpty);
  });
}
