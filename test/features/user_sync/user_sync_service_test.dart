import 'dart:async';
import 'dart:io';

import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/models/collection.dart' as model;
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/cloud_drive_subscription_repository.dart';
import 'package:echo_loop/features/user_sync/data/podcast_subscription_repository.dart';
import 'package:echo_loop/features/user_sync/data/subscription_collection_removal.dart';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_models.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:echo_loop/features/user_sync/domain/user_sync_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fake_async/fake_async.dart';
import 'package:mocktail/mocktail.dart';

import 'support/memory_sync_server.dart';

class MockCommunityApi extends Mock implements CommunityCollectionApi {}

void main() {
  late AppDatabase database;
  late SyncRepository repository;
  late CommunityCollectionRepository collections;
  late MemoryServer server;
  late UserSyncService service;
  late Directory directory;
  String? currentUser;
  var clientSequence = 0;
  var localRefreshes = 0;
  var contentRefreshes = 0;
  final contentTargets = <String>[];
  Future<void> start() => service.onSessionChanged(currentUser);
  Future<SyncScope> scope() async =>
      (await repository.getOrCreateClient(currentUser!)).scope;
  Future<void> addLegacy({
    String id = 'legacy',
    String? owner,
    String remoteId = collectionId,
    DateTime? deprecatedAt,
  }) => database.collectionDao.upsert(
    CollectionsCompanion.insert(
      id: id,
      name: '旧订阅',
      source: const Value('community'),
      remoteId: Value(remoteId),
      syncOwnerUserId: Value(owner),
      deprecatedAt: Value(deprecatedAt),
      createdDate: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  );

  Future<void> addLegacyPodcast({
    String id = 'legacy-podcast',
    String inputUrl = 'https://example.com/legacy-feed',
  }) => database.collectionDao.upsert(
    CollectionsCompanion.insert(
      id: id,
      name: '旧播客',
      source: const Value('podcast'),
      syncOwnerUserId: const Value(null),
      podcastInputUrl: Value(inputUrl),
      podcastFeedUrl: Value(inputUrl),
      createdDate: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  );

  /// 给合集加入一条独占音频，用于确认未共享的学习资料是否被删除。
  Future<void> addAudio(String collection, String audioId) async {
    await database.audioItemDao.upsert(
      AudioItemsCompanion.insert(
        id: audioId,
        name: '已学习的音频',
        addedDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await database.collectionDao.addAudio(collection, audioId);
  }

  UserSyncService createService({bool enabled = true}) => UserSyncService(
    repository: repository,
    collections: collections,
    createRemote: (_) => server,
    currentUserId: () => currentUser,
    refreshLocal: () async => localRefreshes++,
    refreshContent: (localCollectionId) async {
      contentRefreshes++;
      contentTargets.add(localCollectionId);
    },
    enabled: enabled,
    podcasts: PodcastSubscriptionRepository(
      database,
      SubscriptionCollectionRemoval(database, docsDir: () async => directory),
    ),
    cloudDrives: CloudDriveSubscriptionRepository(
      database,
      SubscriptionCollectionRemoval(database, docsDir: () async => directory),
    ),
  );

  model.Collection cloudCollection(String id, {String accountId = '123'}) =>
      model.Collection(
        id: id,
        name: '我的网盘合集',
        createdDate: DateTime.utc(2026),
        source: model.CollectionSource.cloudDrive,
        cloudFolder: (provider: 'baidu', accountId: accountId, path: '/英语/BBC'),
      );

  setUp(() async {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    repository = SyncRepository(
      database: database,
      createClientId: () => 'client-${++clientSequence}',
    );
    directory = Directory.systemTemp.createTempSync('user-sync-third-');
    collections = CommunityCollectionRepository(
      database: database,
      api: MockCommunityApi(),
      docsDir: () async => directory,
    );
    currentUser = 'user-a';
    server = MemoryServer();
    service = createService();
  });
  tearDown(() async {
    await service.dispose();
    await database.close();
    directory.deleteSync(recursive: true);
  });

  test('首次合并同时同步合集与播客，远端退订移除播客占位', () async {
    await addLegacy();
    server.applyRemote(
      'https://podcasts.apple.com/podcast/id123',
      subscribe: true,
      entityType: 'podcast_subscription',
    );
    await start();
    expect(service.state.awaitingChoice, isTrue);

    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    final rows = await database.collectionDao.getAllActive();
    expect(
      rows.map((row) => row.source),
      unorderedEquals(['community', 'podcast']),
    );
    final podcast = rows.singleWhere((row) => row.source == 'podcast');
    expect(podcast.podcastInputUrl, 'https://podcasts.apple.com/podcast/id123');

    server.applyRemote(
      'https://podcasts.apple.com/podcast/id123',
      subscribe: false,
      entityType: 'podcast_subscription',
    );
    await service.requestSync();
    expect(await database.collectionDao.getById(podcast.id), isNull);
    expect(server.isSubscribed(collectionId), isTrue);
  });

  test('首次合并对同类订阅取并集，重叠订阅不重复写入', () async {
    const cloudOnlyId = '33333333-3333-4333-8333-333333333333';
    await addLegacy(id: 'local-only', remoteId: collectionId);
    await addLegacy(id: 'overlap', remoteId: otherCollectionId);
    server.applyRemote(otherCollectionId, subscribe: true);
    server.applyRemote(cloudOnlyId, subscribe: true);

    await start();
    expect(service.state.awaitingChoice, isTrue);

    await service.chooseInitialStrategy(InitialSyncStrategy.merge);

    final subscriptions = await collections.subscriptions(
      currentUser!,
      includeLegacy: true,
    );
    expect(
      subscriptions.map((row) => row.remoteId),
      unorderedEquals([collectionId, otherCollectionId, cloudOnlyId]),
    );
    expect(
      subscriptions.where((row) => row.remoteId == otherCollectionId),
      hasLength(1),
    );
    expect(server.sent, hasLength(1));
    expect(server.sent.single.naturalKey, collectionId);
    expect(server.sent.single.action, 'subscribe');
    expect(server.isSubscribed(collectionId), isTrue);
    expect(server.isSubscribed(otherCollectionId), isTrue);
    expect(server.isSubscribed(cloudOnlyId), isTrue);
  });

  test('离线播客订阅与待发操作一起落库，重复键不新增待发操作', () async {
    server.offline = true;
    await start();
    final podcast = model.Collection(
      id: 'podcast',
      name: '播客',
      createdDate: DateTime.utc(2026),
      source: model.CollectionSource.podcast,
      podcastInputUrl: 'https://example.com/feed/',
      podcastFeedUrl: 'https://example.com/feed/',
    );
    await service.subscribePodcast(podcast);
    await expectLater(
      service.subscribePodcast(podcast.copyWith()),
      throwsStateError,
    );
    final queue = await repository.pendingMutations(await scope());
    expect(queue.single.mutation.entityType, 'podcast_subscription');
    expect(queue.single.mutation.naturalKey, 'https://example.com/feed/');
    expect(
      (await database.collectionDao.getById(podcast.id))?.syncOwnerUserId,
      currentUser,
    );
  });

  test('全新云端自动上传本机订阅', () async {
    await addLegacy();
    await start();
    expect(service.state.awaitingChoice, isFalse);
    expect(server.subscribed, isTrue);
    expect(
      (await repository.requireClient(await scope())).firstSyncCompleted,
      isTrue,
    );
  });

  test('已同步备份重新拉取云端，旧订阅不会自动恢复', () async {
    await addLegacy();
    await start();
    final pushes = server.sent.length;
    server.applyRemote(collectionId, subscribe: false);
    await service.suspendForDatabaseReplacement();
    await resetUserSyncForRestoredDatabase(
      repository: repository,
      collections: collections,
      userId: currentUser,
    );
    await service.dispose();
    service = createService();
    await start();
    expect(service.state.awaitingChoice, isFalse);
    expect(server.sent, hasLength(pushes));
    expect(server.subscribed, isFalse);
  });

  test('升级后自动补传已有播客，不要求重新选择同步策略', () async {
    const podcastUrl = 'https://example.com/legacy-feed';
    await addLegacyPodcast(inputUrl: podcastUrl);
    final client = await repository.getOrCreateClient(currentUser!);
    await (database.update(
      database.syncClientStates,
    )..where((row) => row.userId.equals(currentUser!))).write(
      const SyncClientStatesCompanion(
        bootstrapCompleted: Value(true),
        firstSyncCompleted: Value(true),
        initialSyncPlanJson: Value('{"strategy":"cloud"}'),
      ),
    );

    await start();

    expect(service.state.awaitingChoice, isFalse);
    expect(server.isSubscribed(podcastUrl), isTrue);
    expect(server.sent.single.entityType, 'podcast_subscription');
    expect(server.sent.single.naturalKey, podcastUrl);
    expect(
      (await database.collectionDao.getById('legacy-podcast'))?.syncOwnerUserId,
      currentUser,
    );
    expect(
      InitialSyncPlan.decode(
        (await repository.requireClient(client.scope)).initialSyncPlanJson!,
      ).entityTypes,
      contains('podcast_subscription'),
    );

    await service.dispose();
    service = createService();
    await start();
    expect(server.sent, hasLength(1));
  });

  test('旧设备先关闭同步，开启后完整拉取并补传播客', () async {
    const url = 'https://example.com/legacy-feed';
    await addLegacyPodcast(inputUrl: url);
    await repository.getOrCreateClient(currentUser!);
    await (database.update(
      database.syncClientStates,
    )..where((row) => row.userId.equals(currentUser!))).write(
      const SyncClientStatesCompanion(
        bootstrapCompleted: Value(true),
        firstSyncCompleted: Value(true),
      ),
    );
    await service.dispose();
    service = createService(enabled: false);
    await start();
    expect(server.calls, isEmpty);
    await service.setEnabled(true);
    expect(server.sent.single.naturalKey, url);
    expect(service.state.awaitingChoice, isFalse);
  });

  test('备份中的待传操作触发首次选择，旧队列不自动重放', () async {
    await addLegacy();
    await start();
    final original = await scope();
    await repository.enqueue(
      scope: original,
      entityType: 'collection_subscription',
      naturalKey: collectionId,
      action: 'unsubscribe',
      baseVersion: null,
      data: {'collectionId': collectionId},
      writeLocal: (_) async {},
    );
    await service.suspendForDatabaseReplacement();
    await resetUserSyncForRestoredDatabase(
      repository: repository,
      collections: collections,
      userId: currentUser,
    );
    await service.dispose();
    service = createService();
    await start();
    expect(service.state.awaitingChoice, isTrue);
    expect((await scope()).clientId, isNot(original.clientId));
    expect(server.sent, hasLength(1));
  });

  test('同一 Apple 节目的不同链接分别还原与退订', () async {
    const first = 'https://podcasts.apple.com/us/podcast/show/id123?i=456';
    const second = 'https://podcasts.apple.com/gb/podcast/show/id123';
    server.applyRemote(
      first,
      subscribe: true,
      entityType: 'podcast_subscription',
    );
    server.applyRemote(
      second,
      subscribe: true,
      entityType: 'podcast_subscription',
    );
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    final rows = await database.collectionDao.getAllActive();
    expect(
      rows.map((row) => row.podcastInputUrl),
      unorderedEquals([first, second]),
    );
    expect(rows.map((row) => row.podcastFeedUrl), everyElement(isNull));
    await service.unsubscribeFeedCollection(
      rows.singleWhere((row) => row.podcastInputUrl == first).id,
    );
    await service.requestSync();
    expect(server.isSubscribed(first), isFalse);
    expect(server.isSubscribed(second), isTrue);
  });

  test('云端网盘订阅投影为以目录命名的合集，本机取消订阅同步到云端', () async {
    const key = 'baidu:123:/英语/BBC';
    server.applyRemote(
      key,
      subscribe: true,
      entityType: 'cloud_drive_subscription',
    );
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    final row = (await database.collectionDao.getAllActive()).singleWhere(
      (row) => row.source == 'cloudDrive',
    );
    expect(row.name, 'BBC');
    expect(row.syncOwnerUserId, currentUser);
    expect(
      (row.cloudProvider, row.cloudAccountId, row.cloudFolderPath),
      ('baidu', '123', '/英语/BBC'),
    );

    await addAudio(row.id, 'cloud-audio');
    await service.unsubscribeFeedCollection(row.id);
    expect(await database.collectionDao.getById(row.id), isNull);
    expect(await database.audioItemDao.getById('cloud-audio'), isNull);
    await service.requestSync();
    expect(server.isSubscribed(key), isFalse);
    expect(server.sent.last.entityType, 'cloud_drive_subscription');
    expect(server.sent.last.data, {'folderKey': key});
  });

  test('本机网盘订阅上传后，其它设备取消时移除本机合集', () async {
    const key = 'baidu:123:/英语/BBC';
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.subscribeCloudDrive(cloudCollection('cloud-local'));
    await service.requestSync();
    expect(server.isSubscribed(key), isTrue);
    final row = await database.collectionDao.getById('cloud-local');
    expect(row!.syncOwnerUserId, currentUser);
    expect(row.name, '我的网盘合集');

    server.applyRemote(
      key,
      subscribe: false,
      entityType: 'cloud_drive_subscription',
    );
    await service.requestSync();
    expect(await database.collectionDao.getById('cloud-local'), isNull);
  });

  test('关闭订阅的合集同步或目录无法同步时，网盘订阅只保存在本机', () async {
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.subscribeCloudDrive(
      cloudCollection('unsyncable', accountId: 'bad account'),
    );
    await service.setCategories({UserSyncCategory.studyTime});
    await service.subscribeCloudDrive(cloudCollection('paused'));
    for (final id in ['unsyncable', 'paused']) {
      expect((await database.collectionDao.getById(id))!.syncOwnerUserId, isNull);
    }
    expect(await repository.pendingMutations(await scope()), isEmpty);

    await service.unsubscribeFeedCollection('paused');
    expect(await database.collectionDao.getById('paused'), isNull);
    expect(await repository.pendingMutations(await scope()), isEmpty);
    expect(server.sent, isEmpty);
  });

  test('退出只清凭证，云端播客占位与无法同步的本机订阅都保留', () async {
    server.applyRemote(
      'https://podcasts.apple.com/podcast/id123',
      subscribe: true,
      entityType: 'podcast_subscription',
    );
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.subscribePodcast(
      model.Collection(
        id: 'local-only',
        name: '本机播客',
        createdDate: DateTime.utc(2026),
        source: model.CollectionSource.podcast,
        podcastInputUrl: 'https://private@example.com/feed',
        podcastFeedUrl: 'https://private@example.com/feed',
      ),
    );
    await service.signOut(
      syncFirst: false,
      signOut: () async => currentUser = null,
    );
    final listed = await database.collectionDao.getAllActive();
    expect(listed, hasLength(2));
    expect(listed.map((row) => row.id), contains('local-only'));
    expect(
      server.isSubscribed('https://podcasts.apple.com/podcast/id123'),
      isTrue,
    );
  });

  test('退出保留本机收藏、查词历史、本地合集与同步身份', () async {
    service = UserSyncService(
      repository: repository,
      collections: collections,
      createRemote: (_) => server,
      currentUserId: () => currentUser,
      refreshLocal: () async {},
      refreshContent: (_) async {},
      favorites: FavoriteSyncRepository(database: database),
    );
    await database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: 'my-local',
        name: '我的合集',
        createdDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await database
        .into(database.savedWords)
        .insert(
          SavedWordsCompanion(
            word: const Value('run'),
            sentenceText: const Value('Local context.'),
            createdAt: Value(DateTime.utc(2026)),
            updatedAt: Value(DateTime.utc(2026)),
          ),
        );
    await database
        .into(database.lookupHistories)
        .insert(
          LookupHistoriesCompanion.insert(
            word: 'hello',
            lookedUpAt: DateTime.utc(2026),
          ),
        );
    // 云端为空时首次同步自动按合并处理，无需手动选择。
    await start();

    final clientId = (await scope()).clientId;
    await service.signOut(
      syncFirst: false,
      signOut: () async => currentUser = null,
    );

    expect((await database.collectionDao.getAllActive()).map((row) => row.id), [
      'my-local',
    ]);
    expect(await database.select(database.savedWords).get(), hasLength(1));
    expect(await database.select(database.lookupHistories).get(), hasLength(1));
    expect((await repository.findClient('user-a'))?.scope.clientId, clientId);
  });

  test('离线订阅立即落库并入队，不等待远端元数据', () async {
    server.offline = true;
    await start();
    final id = await service.subscribe(
      collectionId,
      metadata: PublicCollectionCatalogEntry(
        id: collectionId,
        name: '已缓存合集',
        description: null,
        coverUrl: null,
        fileCount: 1,
        publishedAt: DateTime.utc(2026),
      ),
    );
    final local = await database.collectionDao.getById(id);
    expect(local!.name, '已缓存合集');
    expect(local.syncOwnerUserId, currentUser);
    expect(
      (await repository.pendingMutations(await scope())).single.mutation.action,
      'subscribe',
    );
    expect(server.sent, isEmpty);
  });

  test('未登录时业务入口拒绝订阅和取消', () async {
    currentUser = null;
    await start();
    await expectLater(service.subscribe(collectionId), throwsStateError);
    await expectLater(service.unsubscribe('local'), throwsStateError);
    expect(await database.collectionDao.getAllActive(), isEmpty);
  });

  test('重复取消同一合集不报错，只入队一次取消操作', () async {
    await start();
    final id = await service.subscribe(collectionId);
    server.offline = true;
    await service.unsubscribe(id);

    await service.unsubscribe(id);

    final actions = (await repository.pendingMutations(await scope()))
        .map((entry) => entry.mutation.action);
    expect(actions.where((action) => action == 'unsubscribe'), hasLength(1));
  });

  test('旧订阅检查失败时不认领、不投影、不误判云端为空', () async {
    await addLegacy();
    server.offline = true;
    await start();
    expect(
      (await database.collectionDao.getById('legacy'))!.syncOwnerUserId,
      isNull,
    );
    expect(service.state.awaitingChoice, isFalse);
    expect(server.sent, isEmpty);
  });

  for (final strategy in InitialSyncStrategy.values) {
    test('首次 ${strategy.name} 策略持久化并完成安全确认', () async {
      await addLegacy();
      // 仅有删除记录也表示云端有历史。
      server.version = 3;
      server.subscribed = false;
      await start();
      expect(service.state.awaitingChoice, isTrue);
      expect(service.state.hasCloudHistory, isTrue);
      expect(
        (await database.collectionDao.getById('legacy'))!.syncOwnerUserId,
        isNull,
      );
      await service.chooseInitialStrategy(strategy);
      await service.requestSync();
      final client = await repository.requireClient(await scope());
      expect(client.firstSyncCompleted, isTrue);
      expect(
        InitialSyncPlan.decode(client.initialSyncPlanJson!).strategy,
        strategy,
      );
      expect(
        InitialSyncPlan.decode(client.initialSyncPlanJson!).entityTypes,
        contains('podcast_subscription'),
      );
      expect(server.subscribed, strategy != InitialSyncStrategy.cloud);
      expect(
        (await collections.subscriptions(currentUser!)).isNotEmpty,
        strategy != InitialSyncStrategy.cloud,
      );
      // 云端只剩删除记录时订阅直接恢复，不再经过冲突重试。
      expect(server.sent.length, strategy == InitialSyncStrategy.cloud ? 0 : 1);
    });
  }

  test('选择前本地操作重建 Client ID，选择后的取消不会被初始化覆盖', () async {
    server.version = 1;
    await start();
    final before = await scope();
    final id = await service.subscribe(collectionId);
    server.offline = true;
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    final after = await scope();
    expect(after.clientId, isNot(before.clientId));
    await service.unsubscribe(id);
    server.offline = false;
    await service.requestSync();
    expect(server.subscribed, isFalse);
    expect(await collections.subscriptions(currentUser!), isEmpty);
    expect((await repository.requireClient(after)).firstSyncCompleted, isTrue);
  });

  test('选择后断网重启恢复计划，不再次弹出选择', () async {
    server.version = 1;
    await addLegacy();
    await start();
    server.offline = true;
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    final previous = await scope();
    await service.dispose();
    service = createService();
    await start();
    expect(service.state.awaitingChoice, isFalse);
    expect((await scope()).clientId, previous.clientId);
    server.offline = false;
    await service.requestSync();
    expect(server.subscribed, isTrue);
    expect(
      (await repository.requireClient(previous)).firstSyncCompleted,
      isTrue,
    );
  });

  test('推迟首次选择会跨重启保留，重置状态后恢复入口', () async {
    server.version = 1;
    await addLegacy();
    await start();
    expect(service.state.awaitingChoice, isTrue);

    await service.deferInitialChoice(expectedUserId: currentUser);
    expect(service.state.awaitingChoice, isTrue);
    expect(service.state.initialChoiceDeferred, isTrue);

    await service.dispose();
    service = createService();
    await start();
    expect(service.state.awaitingChoice, isTrue);
    expect(service.state.initialChoiceDeferred, isTrue);

    await service.resetSyncState(expectedUserId: currentUser);
    expect(service.state.awaitingChoice, isTrue);
    expect(service.state.initialChoiceDeferred, isFalse);

    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    expect(service.state.awaitingChoice, isFalse);
    expect(service.state.initialChoiceDeferred, isFalse);
  });

  test('同步并退出失败时保留登录；直接退出保留队列，再次登录后继续上传', () async {
    await start();
    await service.subscribe(collectionId);
    server.offline = true;
    expect(await service.unsyncedCountBeforeSignOut(), 1);
    await expectLater(
      service.signOut(
        syncFirst: true,
        signOut: () async {
          currentUser = null;
        },
      ),
      throwsStateError,
    );
    expect(currentUser, 'user-a');
    expect(await service.pendingCount(), 1);
    final oldScope = await scope();
    await service.signOut(
      syncFirst: false,
      signOut: () async {
        currentUser = null;
      },
    );
    expect(await collections.subscriptions('user-a'), hasLength(1));
    expect(await repository.pendingMutations(oldScope), hasLength(1));
    expect(server.sent, isEmpty);

    server.offline = false;
    currentUser = 'user-a';
    await start();
    await service.requestSync();
    expect((await scope()).clientId, oldScope.clientId);
    expect(await repository.pendingMutations(oldScope), isEmpty);
    expect(server.isSubscribed(collectionId), isTrue);
  });

  test('非主动认证失效只暂停，换账号清理旧投影并保留旧队列', () async {
    await start();
    await service.subscribe(collectionId);
    final oldScope = await scope();
    currentUser = null;
    await start();
    expect((await collections.subscriptions('user-a')).length, 1);
    expect((await repository.pendingMutations(oldScope)).length, 1);
    currentUser = 'user-b';
    await start();
    expect(await collections.subscriptions('user-a'), isEmpty);
    expect((await repository.pendingMutations(oldScope)).length, 1);
    expect(
      (await repository.requireClient(await scope())).lastIssuedMutationId,
      0,
    );
  });

  test('取消订阅与入队失败一起回滚，资料不会被清理', () async {
    server.version = 1;
    await start();
    final id = await service.subscribe(collectionId);
    final now = DateTime.utc(2026);
    await database.audioItemDao.upsert(
      AudioItemsCompanion.insert(
        id: 'rollback-audio',
        name: '音频',
        addedDate: now,
        updatedAt: now,
      ),
    );
    await database.collectionDao.addAudio(id, 'rollback-audio');
    await database
        .into(database.savedWords)
        .insert(
          SavedWordsCompanion.insert(
            word: 'rollback',
            audioItemId: const Value('rollback-audio'),
            sentenceText: const Value('来源'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await database.bookmarkDao.addBookmark(
      BookmarksCompanion.insert(
        audioItemId: 'rollback-audio',
        memorySubjectId: const Value('rollback'),
        sentenceText: '来源',
        startTime: 0,
        endTime: 1,
        createdAt: now,
        updatedAt: now,
      ),
    );
    await database
        .into(database.memorySchedules)
        .insert(
          MemorySchedulesCompanion.insert(
            id: 'rollback',
            namespace: 'saved_sentence',
            subjectId: 'rollback',
            profileId: 'test',
            profileVersion: 1,
            modelId: 'test',
            modelStateVersion: 1,
            phase: 'newItem',
            status: 'active',
            dueAt: now,
            createdAt: now,
            updatedAt: now,
          ),
        );
    // 内存日志是有上限的环形缓冲，按下标截取在缓冲已满时会失效，这里先清空。
    AppLogger.instance.clear();
    await database.customStatement(
      "CREATE TRIGGER reject_unsubscribe BEFORE INSERT ON sync_mutations WHEN NEW.action = 'unsubscribe' BEGIN SELECT RAISE(ABORT, '模拟队列失败'); END",
    );
    await expectLater(service.unsubscribe(id), throwsA(isA<Exception>()));
    final messages = AppLogger.instance.entries.map((e) => e.message);
    expect(
      messages.any((m) => m.contains('event=unsubscribe_rolled_back')),
      isTrue,
    );
    expect(
      messages.any((m) => m.contains('event=unsubscribe_committed')),
      isFalse,
    );
    expect(await database.collectionDao.getAudioIds(id), ['rollback-audio']);
    expect(await database.audioItemDao.getById('rollback-audio'), isNotNull);
    expect(
      (await database.select(database.savedWords).getSingle()).sentenceText,
      '来源',
    );
    expect(
      (await database.select(database.memorySchedules).getSingle()).status,
      'active',
    );
    expect(await database.collectionDao.getById(id), isNotNull);
    expect((await repository.pendingMutations(await scope())).length, 1);
  });

  test('账号切换丢弃旧的迟到 Bootstrap', () async {
    final gate = Completer<void>();
    server.pullGate = gate;
    final first = start();
    await Future<void>.delayed(Duration.zero);
    currentUser = 'user-b';
    final second = start();
    gate.complete();
    await Future.wait([first, second]);
    expect(
      (await repository.getOrCreateClient('user-a')).bootstrapCompleted,
      isFalse,
    );
    expect(
      (await repository.getOrCreateClient('user-b')).bootstrapCompleted,
      isTrue,
    );
  });
  test('前台每 5 分钟轮询，后台取消轮询及网络恢复触发', () {
    fakeAsync((clock) {
      var started = false;
      service.onSessionChanged(currentUser).then((_) {
        started = true;
      });
      clock.flushMicrotasks();
      expect(started, isTrue);
      final before = server.calls.length;
      clock.elapse(const Duration(minutes: 4, seconds: 59));
      clock.flushMicrotasks();
      expect(server.calls.length, before);
      clock.elapse(const Duration(seconds: 1));
      clock.flushMicrotasks();
      expect(server.calls.length, greaterThan(before));
      service.setForeground(false);
      clock.flushMicrotasks();
      final paused = server.calls.length;
      clock.elapse(const Duration(seconds: 90));
      clock.flushMicrotasks();
      service.requestSync();
      clock.flushMicrotasks();
      expect(server.calls.length, paused);
      service.setForeground(true);
      clock.flushMicrotasks();
      expect(server.calls.length, greaterThan(paused));
      service.setForeground(false);
      clock.flushMicrotasks();
    });
  });

  test('窗口重新获得焦点时补同步，一分钟内不重复', () {
    fakeAsync((clock) {
      service.onSessionChanged(currentUser);
      clock.flushMicrotasks();
      final started = server.calls.length;
      // 桌面端失焦只是 inactive，仍在前台；刚同步过时重新获得焦点不再请求。
      service.setForeground(true);
      clock.flushMicrotasks();
      expect(server.calls.length, started);

      clock.elapse(const Duration(minutes: 1));
      service.setForeground(true);
      clock.flushMicrotasks();
      expect(server.calls.length, greaterThan(started));
      service.setForeground(false);
      clock.flushMicrotasks();
    });
  });

  test('首次合并时旧订阅被拒绝：保留学习资料为仅本机，首次同步仍完成', () async {
    server.version = 1;
    await addLegacy();
    await addAudio('legacy', 'studied');
    server.unsubscribable.add(collectionId);
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.requestSync();
    final client = await repository.requireClient(await scope());
    expect(client.firstSyncCompleted, isTrue);
    expect(service.state.isInitializing, isFalse);
    final local = await database.collectionDao.getById('legacy');
    expect(local, isNotNull);
    expect(local!.syncOwnerUserId, isNull);
    expect(local.deprecatedAt, isNotNull);
    expect(await database.audioItemDao.getById('studied'), isNotNull);
    // 之后的轮询不会因云端没有该订阅而删除本机资料。
    await service.requestSync();
    expect(await database.collectionDao.getById('legacy'), isNotNull);
    // 仅本机合集由用户移除时只删本机资料，不生成云端取消。
    final sent = server.sent.length;
    await service.unsubscribe('legacy');
    await service.requestSync();
    expect(await database.collectionDao.getById('legacy'), isNull);
    expect(server.sent.length, sent);
  });

  test('首次选择不上传本机已知下架的旧订阅，保留为仅本机', () async {
    server.version = 1;
    await addLegacy(deprecatedAt: DateTime.utc(2026));
    await addLegacy(id: 'active', remoteId: otherCollectionId);
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.local);
    await service.requestSync();
    expect(server.sent.map((m) => m.naturalKey), [otherCollectionId]);
    expect(
      (await database.collectionDao.getById('legacy'))!.syncOwnerUserId,
      isNull,
    );
    expect(
      (await database.collectionDao.getById('active'))!.syncOwnerUserId,
      currentUser,
    );
    expect(
      (await repository.requireClient(await scope())).firstSyncCompleted,
      isTrue,
    );
  });

  test('无变化的轮询不刷新本地列表和内容，云端变化时才刷新', () async {
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.requestSync();
    final local = localRefreshes;
    final content = contentRefreshes;
    await service.requestSync();
    await service.requestSync();
    expect(localRefreshes, local);
    expect(contentRefreshes, content);
    // 其它设备订阅后，本机投影变化才刷新一次。
    server.applyRemote(collectionId, subscribe: true);
    await service.requestSync();
    expect(localRefreshes, local + 1);
    expect(contentRefreshes, content + 1);
    expect(await collections.subscriptions(currentUser!), hasLength(1));
  });

  test('前台加入订阅只补全该合集，不触发全量内容刷新', () async {
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.requestSync();
    contentTargets.clear();
    final id = await service.subscribe(collectionId);
    expect(contentTargets, isNotEmpty);
    expect(contentTargets, everyElement(id));
  });

  test('加入订阅后的同步循环只补全待补全合集，不发起全量内容刷新', () async {
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.requestSync();
    contentTargets.clear();
    final id = await service.subscribe(collectionId);
    await service.requestSync();
    expect(contentTargets, isNotEmpty);
    expect(contentTargets, everyElement(id));
  });

  test('后台加入订阅暂不补全，回到前台后再由待补全重试处理', () async {
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.requestSync();
    contentTargets.clear();
    await service.setForeground(false);
    await service.subscribe(collectionId);
    expect(contentTargets, isEmpty);
  });

  test('同步身份与服务端不一致时重置该账号，保留资料并重新首次选择', () async {
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    final id = await service.subscribe(collectionId);
    await service.requestSync();
    final previous = await scope();
    // 另一台设备从系统备份恢复后用同一身份推进了编号。
    server.committed[previous.clientId] = 5;
    await service.requestSync();
    await pumpEventQueue();
    final renewed = await scope();
    expect(renewed.clientId, isNot(previous.clientId));
    expect(service.state.awaitingChoice, isTrue);
    final local = await database.collectionDao.getById(id);
    expect(local, isNotNull);
    expect(local!.syncOwnerUserId, isNull);
    // 只自动重置一次，避免异常循环触发首次选择。
    server.committed[renewed.clientId] = 9;
    await service.requestSync();
    await pumpEventQueue();
    expect((await scope()).clientId, renewed.clientId);
  });

  test('恢复备份后重置全部同步身份，资料保留并重新首次选择', () async {
    server.version = 1;
    await start();
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    final id = await service.subscribe(collectionId);
    await service.requestSync();
    final previous = await scope();
    await service.suspendForDatabaseReplacement();
    await resetUserSyncForRestoredDatabase(
      repository: repository,
      collections: collections,
    );
    expect((await database.collectionDao.getById(id))!.syncOwnerUserId, isNull);
    await service.dispose();
    service = createService();
    await start();
    expect((await scope()).clientId, isNot(previous.clientId));
    expect(service.state.awaitingChoice, isTrue);
    await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    await service.requestSync();
    expect(server.subscribed, isTrue);
    expect(
      (await database.collectionDao.getById(id))!.syncOwnerUserId,
      currentUser,
    );
  });

  test('远程开关关闭时不请求同步、不提示选择，本地操作照常入队', () async {
    server.version = 1;
    service = createService(enabled: false);
    await start();
    expect(server.calls, isEmpty);
    expect(service.state.awaitingChoice, isFalse);
    await service.subscribe(collectionId);
    await service.requestSync();
    expect(server.calls, isEmpty);
    expect(await service.pendingCount(), 1);
    await service.setEnabled(true);
    await pumpEventQueue();
    expect(server.calls, contains('bootstrap'));
    expect(service.state.awaitingChoice, isTrue);
  });

  test('退出保留该账号订阅、普通合集、共享音频及其它账号队列', () async {
    server.version = 1;
    await start();
    final community = await service.subscribe(collectionId);
    await database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: 'local',
        name: '本地',
        createdDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await database.audioItemDao.upsert(
      AudioItemsCompanion.insert(
        id: 'shared',
        name: '音频',
        addedDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await database.collectionDao.addAudio('local', 'shared');
    await database.collectionDao.addAudio(community, 'shared');
    final other = await repository.getOrCreateClient('other');
    await repository.enqueue(
      scope: other.scope,
      entityType: 'collection_subscription',
      naturalKey: collectionId,
      action: 'subscribe',
      baseVersion: null,
      data: {'collectionId': collectionId},
      writeLocal: (_) async {},
    );
    await service.signOut(
      syncFirst: false,
      signOut: () async {
        currentUser = null;
      },
    );
    expect(await database.collectionDao.getById(community), isNotNull);
    expect(await database.collectionDao.getById('local'), isNotNull);
    expect(await database.audioItemDao.getById('shared'), isNotNull);
    expect((await repository.pendingMutations(other.scope)).length, 1);
    expect(server.sent, isEmpty);
  });

  test('认证退出失败恢复原账号同步，不清理本地资料', () async {
    await start();
    final id = await service.subscribe(collectionId);
    await expectLater(
      service.signOut(
        syncFirst: false,
        signOut: () async {
          throw StateError('模拟认证退出失败');
        },
      ),
      throwsStateError,
    );
    expect(service.activeUserId, 'user-a');
    expect(await database.collectionDao.getById(id), isNotNull);
    await service.unsubscribe(id);
  });

  test('旧账号弹窗的选择和退出不能作用到新账号', () async {
    await start();
    currentUser = 'user-b';
    await start();
    await expectLater(
      service.chooseInitialStrategy(
        InitialSyncStrategy.local,
        expectedUserId: 'user-a',
      ),
      throwsStateError,
    );
    var signedOut = false;
    await expectLater(
      service.signOut(
        syncFirst: false,
        expectedUserId: 'user-a',
        signOut: () async {
          signedOut = true;
        },
      ),
      throwsStateError,
    );
    expect(signedOut, isFalse);
  });
  test('同步后退出等待期间换账号，不退出新账号', () async {
    await start();
    final gate = Completer<void>();
    server.pullGate = gate;
    var signedOut = false;
    final logout = service.signOut(
      syncFirst: false,
      expectedUserId: 'user-a',
      signOut: () async {
        signedOut = true;
      },
    );
    final assertion = expectLater(logout, throwsStateError);
    currentUser = 'user-b';
    final switched = start();
    gate.complete();
    await assertion;
    await switched;
    expect(signedOut, isFalse);
    expect(service.activeUserId, 'user-b');
  });
  test('陌生合集占位保持真实加入时间并持久化待补全状态', () async {
    server.offline = true;
    await start();
    final id = await service.subscribe(collectionId);
    final local = await database.collectionDao.getById(id);
    expect(local!.createdDate.year, DateTime.now().year);
    expect(local.name, isNot(collectionId));
    expect(local.communityContentPending, isTrue);
    await service.dispose();
    service = createService();
    await start();
    expect(
      (await database.collectionDao.getById(id))!.communityContentPending,
      isTrue,
    );
  });
  test('429 冷却期间轮询、网络恢复及前台恢复都不提前发请求', () {
    fakeAsync((clock) {
      server.failure = const SyncApiException(
        statusCode: 429,
        code: 'RATE_LIMITED',
        message: '模拟限流',
        retryAfter: Duration(seconds: 60),
      );
      service.onSessionChanged(currentUser);
      clock.flushMicrotasks();
      final before = server.calls.length;
      clock.elapse(const Duration(seconds: 30));
      clock.flushMicrotasks();
      service.requestSync();
      clock.flushMicrotasks();
      expect(server.calls.length, before);
      service.setForeground(false);
      clock.flushMicrotasks();
      service.setForeground(true);
      clock.flushMicrotasks();
      expect(server.calls.length, before);
      service.setForeground(false);
      clock.flushMicrotasks();
    });
  });
  test('无待传修改时退出不依赖额外同步请求', () async {
    await start();
    final before = server.calls.length;
    await service.signOut(
      syncFirst: false,
      signOut: () async {
        currentUser = null;
      },
    );
    expect(server.calls.length, before);
    expect(service.activeUserId, isNull);
  });
}
