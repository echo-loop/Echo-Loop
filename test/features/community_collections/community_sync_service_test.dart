import 'dart:async';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_file_lifecycle.dart';
import 'package:echo_loop/features/community_collections/data/community_content_failure_store.dart';
import 'package:echo_loop/features/community_collections/data/community_sync_service.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_models.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/models/media_tag.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/database/app_database.dart'
    show configureAppDatabaseConnection;

class _FakeCommunityApi extends CommunityCollectionApi {
  _FakeCommunityApi(
    this.catalogEntries,
    this.filesByCollection, {
    this.failId,
    this.pageSize,
  }) : super.withDio(Dio());

  final List<PublicCollectionCatalogEntry> catalogEntries;
  final Map<String, List<CommunityCollectionFile>> filesByCollection;
  final String? failId;

  /// 为空时返回全部文件；否则按游标分页，每页 [pageSize] 个。
  final int? pageSize;
  Future<void> Function()? beforeDetail;
  var collectionsCalls = 0;
  var failAll = false;
  final detailCalls = <String>[];

  /// 每次详情请求携带的游标（第一页为 null），用于断言请求了哪些分页。
  final cursors = <String?>[];

  @override
  Future<PublicCollectionPage> getCollections({
    String? categoryId,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    collectionsCalls++;
    return PublicCollectionPage(items: catalogEntries, nextCursor: null);
  }

  @override
  Future<CommunityCollectionDetailPage> getCollectionDetail(
    String collectionId, {
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    detailCalls.add(collectionId);
    cursors.add(cursor);
    if (failAll || collectionId == failId) {
      throw StateError('collection failed: $collectionId');
    }
    await beforeDetail?.call();
    final all =
        filesByCollection[collectionId] ?? const <CommunityCollectionFile>[];
    final start = cursor == null ? 0 : int.parse(cursor);
    final size = pageSize ?? all.length;
    final end = start + size > all.length ? all.length : start + size;
    return CommunityCollectionDetailPage(
      collection: catalogEntries.firstWhere((item) => item.id == collectionId),
      items: all.sublist(start, end),
      nextCursor: end < all.length ? '$end' : null,
    );
  }
}

/// 模拟远端文件移除失败（例如数据库写入异常）。
class _FailingFileLifecycle extends CommunityFileLifecycleService {
  _FailingFileLifecycle(db.AppDatabase database) : super(database: database);

  @override
  Future<CommunityFileRemovalResult> markUnavailable({
    required String audioItemId,
    required String localCollectionId,
  }) async {
    throw StateError('removal failed');
  }
}

void main() {
  late db.AppDatabase database;

  setUp(() {
    database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
  });

  tearDown(() async {
    await database.close();
  });

  test('资料待补全的新订阅绕过节流，成功后恢复常规刷新基线', () async {
    final now = DateTime(2026, 1, 1, 12);
    await _insertCollection(database, 'local-1', 'remote-1', '占位');
    await (database.update(
      database.collections,
    )..where((row) => row.id.equals('local-1'))).write(
      db.CollectionsCompanion(
        createdDate: Value(now),
        communityContentPending: const Value(true),
      ),
    );
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', '新资料')],
      {
        'remote-1': [_file('new-file', '文件')],
      },
    );
    final service = CommunitySyncService(
      database: database,
      api: api,
      now: () => now,
    );
    await service.syncAll();
    expect(api.detailCalls, ['remote-1']);
    expect(
      (await database.collectionDao.getById('local-1'))!
          .communityContentPending,
      isFalse,
    );
    expect((await database.collectionDao.getById('local-1'))!.name, '新资料');
    await service.syncAll();
    expect(api.detailCalls.length, 1);
  });

  test('从未补全过的订阅下架后保持待补全并隐藏，不在每轮同步中重试', () async {
    final now = DateTime(2026, 1, 1, 12);
    await _insertCollection(database, 'local-1', 'remote-1', '占位');
    await _markPending(database, 'local-1');
    final api = _NotFoundCommunityApi();
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => now,
    );

    await service.syncAll();
    await service.syncAll();

    final row = (await database.collectionDao.getById('local-1'))!;
    expect(row.deprecatedAt, isNotNull);
    expect(row.communityContentPending, isTrue);
    expect(await database.collectionDao.getAllVisible(), isEmpty);
    expect(api.detailCalls, ['remote-1']);
  });

  test('已展示过的合集下架后仍然可见，供用户看到下架状态', () async {
    await _insertCollection(database, 'local-1', 'remote-1', '已展示');

    await CommunitySyncService(
      database: database,
      api: _NotFoundCommunityApi(),
    ).syncAll(force: true);

    final visible = await database.collectionDao.getAllVisible();
    expect(visible.single.id, 'local-1');
    expect(visible.single.deprecatedAt, isNotNull);
  });

  test('从未补全过的下架订阅在基线到期后重试，恢复后补全并可见', () async {
    var clock = DateTime(2026, 1, 1, 12);
    await _insertCollection(database, 'local-1', 'remote-1', '占位');
    await _markPending(database, 'local-1');
    final api = _ToggleCommunityApi(
      [_catalogEntry('remote-1', '新资料')],
      {
        'remote-1': [_file('new-file', '文件')],
      },
    )..missing = true;
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => clock,
    );

    await service.syncAll();
    expect(await database.collectionDao.getAllVisible(), isEmpty);

    api.missing = false;
    clock = clock.add(CommunitySyncService.throttleWindow);
    await service.syncAll();

    final row = (await database.collectionDao.getById('local-1'))!;
    expect(row.deprecatedAt, isNull);
    expect(row.communityContentPending, isFalse);
    expect(row.name, '新资料');
    expect((await database.collectionDao.getAllVisible()).single.id, 'local-1');
  });

  test('移除订阅后的迟到内容响应不能重新创建音频或关联', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {
        'remote-1': [_file('new-file', '迟到文件')],
      },
    );
    api.beforeDetail = () => database.collectionDao.hardDelete('local-1');
    final service = CommunitySyncService(database: database, api: api);
    final outcome = await service.syncAll(force: true);
    expect(
      outcome,
      isA<CommunitySyncCompleted>().having(
        (result) => result.failedCollections,
        '丢弃迟到响应',
        1,
      ),
    );
    expect(await database.collectionDao.getById('local-1'), isNull);
    expect(await database.audioItemDao.getByRemoteAudioId('new-file'), isNull);
    expect(await database.select(database.collectionAudioItems).get(), isEmpty);
  });

  test('单合集同步失败后记入失败记录，恢复成功后移出', () async {
    await _insertCollection(database, 'local-1', 'remote-1', '占位');
    await _markPending(database, 'local-1');
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', '新资料')],
      {
        'remote-1': [_file('new-file', '文件')],
      },
    )..failAll = true;
    final failures = CommunityContentFailureStore();
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      contentFailures: failures,
    );

    final failed = await service.syncCollection('local-1');
    expect(failed, isA<CommunitySyncCompleted>());
    expect((failed as CommunitySyncCompleted).failedCollections, 1);
    expect(failures.ids, {'local-1'});

    api.failAll = false;
    await service.syncCollection('local-1');
    expect(failures.ids, isEmpty);
    expect(
      (await database.collectionDao.getById('local-1'))!
          .communityContentPending,
      isFalse,
    );
  });

  test('同 key 的全量同步在途时，新请求共享该任务并记录 merged=true', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final gate = Completer<void>();
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {
        'remote-1': [_file('file-1', 'File one')],
      },
    )..beforeDetail = () => gate.future;
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => DateTime(2026, 1, 1, 12),
    );

    final first = service.syncAll(force: true);
    final second = service.syncAll(force: true);
    gate.complete();
    await Future.wait([first, second]);

    expect(api.detailCalls, ['remote-1']);
    expect(
      AppLogger.instance.entries.any(
        (entry) => entry.message.contains('merged=true'),
      ),
      isTrue,
    );
  });

  test('单合集同步不与在途全量同步合并：全量快照之后加入的合集随后被补全', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One'), _catalogEntry('remote-2', 'Two')],
      {
        'remote-1': [_file('file-1', 'File one')],
        'remote-2': [_file('file-2', 'File two')],
      },
    );
    var subscribedDuringFullSync = false;
    api.beforeDetail = () async {
      // 全量快照在第一个详情请求前已取好，此后加入的 remote-2 只能由单合集同步补全。
      if (subscribedDuringFullSync) return;
      subscribedDuringFullSync = true;
      await _insertCollection(database, 'local-2', 'remote-2', '占位');
      await _markPending(database, 'local-2');
    };
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => DateTime(2026, 1, 1, 12),
    );

    final full = service.syncAll(force: true);
    final single = service.syncCollection('local-2');
    await Future.wait([full, single]);

    expect(api.detailCalls, containsAll(['remote-1', 'remote-2']));
    final row = (await database.collectionDao.getById('local-2'))!;
    expect(row.communityContentPending, isFalse);
    expect(row.name, 'Two');
  });

  test('仅补全模式下，合集已不再待补全时跳过拉取', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {
        'remote-1': [_file('file-1', 'File one')],
      },
    );
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => DateTime(2026, 1, 1, 12),
    );

    final outcome = await service.syncCollection(
      'local-1',
      onlyIfPending: true,
    );

    expect(outcome, isA<CommunitySyncSkipped>());
    expect(api.detailCalls, isEmpty);
  });

  test('全量同步已补全待补全合集后，排队的仅补全请求不再重复拉取', () async {
    await _insertCollection(database, 'local-1', 'remote-1', '占位');
    await _markPending(database, 'local-1');
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', '新资料')],
      {
        'remote-1': [_file('file-1', '文件')],
      },
    );
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => DateTime(2026, 1, 1, 12),
    );

    final full = service.syncAll(force: true);
    final queued = service.syncCollection('local-1', onlyIfPending: true);
    await Future.wait([full, queued]);

    expect(api.detailCalls, ['remote-1']);
    expect(
      (await database.collectionDao.getById('local-1'))!
          .communityContentPending,
      isFalse,
    );
  });

  group('内容版本未变化时的增量同步', () {
    test('没有到期合集时也输出 sync_summary，与未变化跳过可以区分', () async {
      final now = DateTime(2026, 1, 10, 12);
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: DateTime.utc(2026, 2, 1),
      );
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      // 上次同步在 10 分钟前，仍处于 2 小时基线内，本次不应有任何远端请求。
      await preferences.setInt(
        'community_collection_last_sync_at_v2:local-1',
        now.subtract(const Duration(minutes: 10)).millisecondsSinceEpoch,
      );
      final api = _FakeCommunityApi([
        _catalogEntry('remote-1', 'One', updatedAt: DateTime.utc(2026, 2, 1)),
      ], const {});
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      final outcome = await service.syncAll();

      expect(outcome, isA<CommunitySyncThrottled>());
      expect(api.detailCalls, isEmpty);
      expect(
        AppLogger.instance.entries.any(
          (entry) => entry.message.contains(
            'event=sync_summary scanned=0 unchanged=0',
          ),
        ),
        isTrue,
      );
    });

    final now = DateTime(2026, 1, 10, 12);
    // 本地记录的内容版本（整秒），远端返回的毫秒应被视为相同版本。
    final localRevision = DateTime.utc(2026, 2, 1, 8, 30, 15);
    final sameRevision = DateTime.utc(2026, 2, 1, 8, 30, 15, 450);
    final newRevision = DateTime.utc(2026, 2, 2, 9);
    final files = {
      'remote-1': [
        _file('file-1', 'File one'),
        _file('file-2', 'File two'),
        _file('file-3', 'File three'),
      ],
    };

    Future<SharedPreferences> preferencesWithFullFetch(DateTime at) async {
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      await _seedFullFetch(preferences, 'local-1', at);
      return preferences;
    }

    test('未变化的合集只请求第一页，不应用远端文件，并推进检查基线', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 1)),
      );
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: sameRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      final outcome = await service.syncAll();

      expect(outcome, isA<CommunitySyncThrottled>());
      expect(api.detailCalls, ['remote-1']);
      expect(api.cursors, [null]);
      expect(await database.audioItemDao.getByRemoteAudioId('file-1'), isNull);
      expect(
        preferences.getInt('community_collection_last_sync_at_v2:local-1'),
        now.millisecondsSinceEpoch,
      );
      expect(
        AppLogger.instance.entries.any(
          (entry) => entry.message.contains('event=collection_unchanged'),
        ),
        isTrue,
      );
      expect(
        AppLogger.instance.entries.any(
          (entry) =>
              entry.message.contains('event=sync_summary') &&
              entry.message.contains('scanned=1 unchanged=1'),
        ),
        isTrue,
      );
    });

    test('内容版本未变化但词汇量与难度区间不同时只写入统计信息', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 1)),
      );
      const range = DifficultyRange(
        min: CommunityDifficulty.b1,
        max: CommunityDifficulty.c1,
      );
      final api = _FakeCommunityApi(
        [
          PublicCollectionCatalogEntry(
            id: 'remote-1',
            name: 'One',
            description: null,
            coverUrl: null,
            fileCount: 1,
            vocabularyCount: 13351,
            difficultyRange: range,
            publishedAt: DateTime(2026, 1, 1),
            updatedAt: sameRevision,
          ),
        ],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      final outcome = await service.syncAll();

      // 返回 Completed 资源库才会重新加载出难度区间。
      expect(outcome, isA<CommunitySyncCompleted>());
      expect(api.detailCalls, ['remote-1']);
      final collection = await database.collectionDao.getById('local-1');
      expect(collection?.vocabularyCount, 13351);
      expect(collection?.difficultyMin, 'B1');
      expect(collection?.difficultyMax, 'C1');
      expect(await database.audioItemDao.getByRemoteAudioId('file-1'), isNull);
    });

    test('内容版本有变化时拉取全部分页并应用，本地版本更新为远端版本', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 1)),
      );
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: newRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      final outcome = await service.syncAll();

      expect(outcome, isA<CommunitySyncCompleted>());
      expect(api.cursors, [null, '1', '2']);
      expect(
        await database.audioItemDao.getByRemoteAudioId('file-3'),
        isNotNull,
      );
      final row = (await database.collectionDao.getById('local-1'))!;
      expect(
        row.updatedAt.millisecondsSinceEpoch ~/ 1000,
        newRevision.millisecondsSinceEpoch ~/ 1000,
      );
      expect(
        preferences.getInt(
          'community_collection_last_full_fetch_at_v2:local-1',
        ),
        now.millisecondsSinceEpoch,
      );
    });

    test('首次同步或升级后没有完整拉取记录时，即使版本未变化也完整拉取', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: sameRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      await service.syncAll();

      expect(api.cursors, [null, '1', '2']);
    });

    test('待补全合集即使内容版本未变化也完整拉取', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      await _markPending(database, 'local-1');
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 1)),
      );
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: sameRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      final outcome = await service.syncAll();

      expect(outcome, isA<CommunitySyncCompleted>());
      expect(api.cursors, [null, '1', '2']);
      expect(
        (await database.collectionDao.getById('local-1'))!
            .communityContentPending,
        isFalse,
      );
    });

    test('已下架的合集恢复时即使内容版本未变化也完整拉取', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      await (database.update(database.collections)
            ..where((row) => row.id.equals('local-1')))
          .write(db.CollectionsCompanion(deprecatedAt: Value(now)));
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 1)),
      );
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: sameRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      await service.syncAll();

      expect(api.cursors, [null, '1', '2']);
      expect(
        (await database.collectionDao.getById('local-1'))!.deprecatedAt,
        isNull,
      );
    });

    test('强制同步与单合集同步即使内容版本未变化也完整拉取', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 1)),
      );
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: sameRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      await service.syncAll(force: true);
      await service.syncCollection('local-1');

      expect(api.cursors, [null, '1', '2', null, '1', '2']);
    });

    test('距上次完整拉取超过兜底周期时即使内容版本未变化也完整拉取', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 8)),
      );
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: sameRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => now,
      );

      await service.syncAll();

      expect(api.cursors, [null, '1', '2']);
    });

    test('没有偏好存储时无法记录完整拉取，始终完整拉取', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: sameRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        now: () => now,
      );

      final outcome = await service.syncAll();

      expect(outcome, isA<CommunitySyncCompleted>());
      expect(api.cursors, [null, '1', '2']);
    });

    test('完整拉取成功后，之后版本未变化的扫描只请求第一页', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      SharedPreferences.setMockInitialValues({});
      final preferences = await SharedPreferences.getInstance();
      var clock = now;
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: newRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        now: () => clock,
      );

      await service.syncAll();
      // 超过 2 小时基线后再次扫描，远端版本仍为 newRevision。
      clock = clock.add(const Duration(hours: 3));
      await service.syncAll();

      expect(api.cursors, [null, '1', '2', null]);
    });

    test('移除远端已下架文件失败时清除完整拉取记录，下次扫描重新拉取', () async {
      await _insertCollection(
        database,
        'local-1',
        'remote-1',
        'One',
        updatedAt: localRevision,
      );
      await _insertFile(database, 'local-1', 'old-file', 'Old');
      final preferences = await preferencesWithFullFetch(
        now.subtract(const Duration(days: 1)),
      );
      var clock = now;
      final api = _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One', updatedAt: newRevision)],
        files,
        pageSize: 1,
      );
      final service = CommunitySyncService(
        database: database,
        api: api,
        preferences: preferences,
        fileLifecycle: _FailingFileLifecycle(database),
        now: () => clock,
      );

      await service.syncAll();

      expect(
        preferences.getInt(
          'community_collection_last_full_fetch_at_v2:local-1',
        ),
        isNull,
      );
      clock = clock.add(const Duration(hours: 3));
      await service.syncAll();

      // 版本已推进，但记录被清除，第二次扫描必须再次完整拉取。
      expect(api.cursors, [null, '1', '2', null, '1', '2']);
    });
  });

  test('全量同步时移出已不在订阅中的合集失败记录', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final failures = CommunityContentFailureStore();
    final service = CommunitySyncService(
      database: database,
      api: _FakeCommunityApi(
        [_catalogEntry('remote-1', 'One')],
        const {},
        failId: 'remote-1',
      ),
      preferences: preferences,
      contentFailures: failures,
    );

    await service.syncAll(force: true);
    expect(failures.ids, {'local-1'});

    await (database.update(database.collections)
          ..where((row) => row.id.equals('local-1')))
        .write(db.CollectionsCompanion(deletedAt: Value(DateTime(2026, 1, 2))));
    await service.syncAll(force: true);
    expect(failures.ids, isEmpty);
  });

  test('一个合集请求失败不会阻止其它已订阅合集更新', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertCollection(database, 'local-2', 'remote-2', 'Two');
    await _insertFile(database, 'local-1', 'file-1', 'Old one');
    await _insertFile(database, 'local-2', 'file-2', 'Old two');

    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One'), _catalogEntry('remote-2', 'Two')],
      {
        'remote-2': [_file('file-2', 'Updated two')],
      },
      failId: 'remote-1',
    );
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    var now = DateTime(2026, 1, 1, 12);
    final failures = CommunityContentFailureStore();
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => now,
      contentFailures: failures,
    );

    final outcome = await service.syncAll(force: true);
    final updated = await database.audioItemDao.getByRemoteAudioId('file-2');

    expect(outcome, isA<CommunitySyncCompleted>());
    final completed = outcome as CommunitySyncCompleted;
    expect(completed.failedCollections, 1);
    expect(failures.ids, {'local-1'});
    expect(updated?.name, 'Updated two');
    expect(api.collectionsCalls, 0);
    expect(api.detailCalls, unorderedEquals(['remote-1', 'remote-2']));
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-1'),
      isNull,
    );
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-2'),
      now.millisecondsSinceEpoch,
    );

    now = now.add(const Duration(minutes: 1));
    await service.syncAll();

    expect(api.detailCalls.where((id) => id == 'remote-1'), hasLength(2));
    expect(api.detailCalls.where((id) => id == 'remote-2'), hasLength(1));
  });

  test('同步会把其它合集已有的远端音频关联到当前合集', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertCollection(database, 'local-2', 'remote-2', 'Two');
    await _insertFile(database, 'local-1', 'file-shared', 'Shared audio');

    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One'), _catalogEntry('remote-2', 'Two')],
      {
        'remote-1': [_file('file-shared', 'Shared audio')],
        'remote-2': [_file('file-shared', 'Shared audio')],
      },
    );

    final outcome = await CommunitySyncService(
      database: database,
      api: api,
    ).syncAll(force: true);

    final firstCollectionAudioIds = await database.collectionDao.getAudioIds(
      'local-1',
    );
    final secondCollectionAudioIds = await database.collectionDao.getAudioIds(
      'local-2',
    );
    final audioRows = await (database.select(
      database.audioItems,
    )..where((row) => row.remoteAudioId.equals('file-shared'))).get();
    final filesAdded = switch (outcome) {
      CommunitySyncCompleted(:final filesAdded) => filesAdded,
      _ => null,
    };

    expect(outcome, isA<CommunitySyncCompleted>());
    expect(filesAdded, 1);
    expect(firstCollectionAudioIds, ['local-file-shared']);
    expect(secondCollectionAudioIds, ['local-file-shared']);
    expect(audioRows, hasLength(1));
  });

  test('已加入合集从详情接口判断下架，不依赖公开合集目录', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    final api = _NotFoundCommunityApi();

    final outcome = await CommunitySyncService(
      database: database,
      api: api,
    ).syncAll(force: true);

    final collection = await (database.select(
      database.collections,
    )..where((row) => row.id.equals('local-1'))).getSingle();
    expect(outcome, isA<CommunitySyncCompleted>());
    expect(collection.deprecatedAt, isNotNull);
    expect(api.collectionsCalls, 0);
    expect(api.detailCalls, ['remote-1']);
  });

  test('合集同步更新列表排序，同时保留已有本地时长', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertFile(database, 'local-1', 'file-1', 'Old one', duration: 42);
    await (database.update(database.collectionAudioItems)
          ..where((row) => row.audioItemId.equals('local-file-1')))
        .write(const db.CollectionAudioItemsCompanion(sortOrder: Value(220)));

    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {
        'remote-1': [_file('file-1', 'Updated one', duration: null)],
      },
    );

    await CommunitySyncService(
      database: database,
      api: api,
    ).syncAll(force: true);

    final row = await database.audioItemDao.getByRemoteAudioId('file-1');
    final collectionAudioItem = await (database.select(
      database.collectionAudioItems,
    )..where((row) => row.collectionId.equals('local-1'))).getSingle();
    expect(row?.totalDuration, 42);
    expect(collectionAudioItem.sortOrder, 0);
  });

  test('同步写入服务端难度并在服务端清空时移除本地难度', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertFile(database, 'local-1', 'file-1', 'Lesson');
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {
        'remote-1': [
          _file('file-1', 'Lesson', difficulty: CommunityDifficulty.b1),
        ],
      },
    );
    final service = CommunitySyncService(database: database, api: api);

    await service.syncAll(force: true);
    expect(
      (await database.audioItemDao.getByRemoteAudioId('file-1'))?.difficulty,
      'B1',
    );

    api.filesByCollection['remote-1'] = [
      _file('file-1', 'Lesson', difficulty: null),
    ];
    await service.syncAll(force: true);

    expect(
      (await database.audioItemDao.getByRemoteAudioId('file-1'))?.difficulty,
      isNull,
    );
  });

  test('同步写入服务端标签并在服务端清空时移除', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertFile(database, 'local-1', 'file-1', 'Lesson');
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {
        'remote-1': [
          _file(
            'file-1',
            'Lesson',
            tags: const [
              MediaTag(id: 'science', names: {'en': 'Science'}),
            ],
          ),
        ],
      },
    );
    final service = CommunitySyncService(database: database, api: api);
    Future<List<MediaTag>> storedTags() async => MediaTag.decodeFromStorage(
      (await database.audioItemDao.getByRemoteAudioId('file-1'))
          ?.communityTagsJson,
    );

    await service.syncAll(force: true);
    expect((await storedTags()).single.nameFor('en'), 'Science');

    api.filesByCollection['remote-1'] = [_file('file-1', 'Lesson')];
    await service.syncAll(force: true);
    expect(await storedTags(), isEmpty);
  });

  test('同步持久化文件描述：去除首尾空白，并在服务端清空时移除', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertFile(database, 'local-1', 'file-1', 'Lesson');
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {
        'remote-1': [
          _file('file-1', 'Lesson', description: '  A puma at large.  \n'),
        ],
      },
    );
    final service = CommunitySyncService(database: database, api: api);

    await service.syncAll(force: true);
    expect(
      (await database.audioItemDao.getByRemoteAudioId('file-1'))?.description,
      'A puma at large.',
    );

    api.filesByCollection['remote-1'] = [
      _file('file-1', 'Lesson', description: '   '),
    ];
    await service.syncAll(force: true);

    expect(
      (await database.audioItemDao.getByRemoteAudioId('file-1'))?.description,
      isNull,
    );
  });

  test('后台同步会持久化社区合集作者昵称', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    final api = _FakeCommunityApi(
      [
        _catalogEntry(
          'remote-1',
          'One',
          authorNickname: 'Echo Studio',
          coverUrlChina: 'https://cn.example/cover.jpg',
          updatedAt: DateTime(2026, 2, 1),
        ),
      ],
      {'remote-1': const []},
    );

    await CommunitySyncService(
      database: database,
      api: api,
    ).syncAll(force: true);

    final collection = await (database.select(
      database.collections,
    )..where((row) => row.id.equals('local-1'))).getSingle();
    expect(collection.authorNickname, 'Echo Studio');
    expect(collection.coverUrlChina, 'https://cn.example/cover.jpg');
    expect(collection.publishedAt, DateTime(2026, 1, 1));
    expect(collection.updatedAt, DateTime(2026, 2, 1));
  });

  test('后台同步节流，force 可以绕过节流', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {'remote-1': const []},
    );
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => DateTime(2026, 1, 1, 12),
    );

    await service.syncAll(force: true);
    final throttled = await service.syncAll();
    await service.syncAll(force: true);

    expect(throttled, isA<CommunitySyncThrottled>());
    expect(api.collectionsCalls, 0);
    expect(api.detailCalls, ['remote-1', 'remote-1']);
  });

  test('后台全量同步过期后刷新所有已订阅合集', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertCollection(database, 'local-2', 'remote-2', 'Two');
    await _insertFile(database, 'local-1', 'file-1', 'Old one');
    await _insertFile(database, 'local-2', 'file-2', 'Old two');

    const legacyLastSyncAtKey = 'community_collection_last_sync_at_v2';
    final now = DateTime(2026, 1, 1, 12);
    final previousSyncAt = now
        .subtract(const Duration(hours: 3))
        .millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({
      legacyLastSyncAtKey: previousSyncAt,
    });
    final preferences = await SharedPreferences.getInstance();
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One'), _catalogEntry('remote-2', 'Two')],
      {
        'remote-1': [_file('file-1', 'Updated one')],
        'remote-2': [_file('file-2', 'Updated two')],
      },
    );
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => now,
    );

    final outcome = await service.syncAll();
    final firstAudio = await database.audioItemDao.getByRemoteAudioId('file-1');
    final secondAudio = await database.audioItemDao.getByRemoteAudioId(
      'file-2',
    );

    expect(outcome, isA<CommunitySyncCompleted>());
    expect(api.detailCalls, unorderedEquals(['remote-1', 'remote-2']));
    expect(firstAudio?.name, 'Updated one');
    expect(secondAudio?.name, 'Updated two');
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-1'),
      now.millisecondsSinceEpoch,
    );
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-2'),
      now.millisecondsSinceEpoch,
    );
    expect(preferences.getInt(legacyLastSyncAtKey), previousSyncAt);
  });

  test('单合集强制同步只更新目标合集及其独立基线', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertCollection(database, 'local-2', 'remote-2', 'Two');
    await _insertFile(database, 'local-1', 'file-1', 'Old one');
    await _insertFile(database, 'local-2', 'file-2', 'Old two');

    const legacyLastSyncAtKey = 'community_collection_last_sync_at_v2';
    final previousSyncAt = DateTime(2026, 1, 1, 11, 30).millisecondsSinceEpoch;
    SharedPreferences.setMockInitialValues({
      legacyLastSyncAtKey: previousSyncAt,
    });
    final preferences = await SharedPreferences.getInstance();
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One'), _catalogEntry('remote-2', 'Two')],
      {
        'remote-1': [_file('file-1', 'Unexpected update')],
        'remote-2': [_file('file-2', 'Updated two')],
      },
    );
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => DateTime(2026, 1, 1, 12),
    );

    final outcome = await service.syncCollection('local-2');
    final targetAudio = await database.audioItemDao.getByRemoteAudioId(
      'file-2',
    );
    final otherAudio = await database.audioItemDao.getByRemoteAudioId('file-1');
    final nextFullSync = await service.syncAll();

    expect(outcome, isA<CommunitySyncCompleted>());
    expect(switch (outcome) {
      CommunitySyncCompleted(:final collectionsScanned) => collectionsScanned,
      _ => 0,
    }, 1);
    expect(api.collectionsCalls, 0);
    expect(api.detailCalls, ['remote-2']);
    expect(targetAudio?.name, 'Updated two');
    expect(otherAudio?.name, 'Old one');
    expect(preferences.getInt(legacyLastSyncAtKey), previousSyncAt);
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-2'),
      DateTime(2026, 1, 1, 12).millisecondsSinceEpoch,
    );
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-1'),
      isNull,
    );
    expect(nextFullSync, isA<CommunitySyncThrottled>());
  });

  test('全量同步只刷新各自基线已过期的合集', () async {
    await _insertCollection(database, 'local-1', 'remote-1', 'One');
    await _insertCollection(database, 'local-2', 'remote-2', 'Two');
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One'), _catalogEntry('remote-2', 'Two')],
      {'remote-1': const [], 'remote-2': const []},
    );
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    var now = DateTime(2026, 1, 1, 12);
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => now,
    );

    await service.syncAll(force: true);
    now = now.add(const Duration(minutes: 90));
    await service.syncCollection('local-1');
    now = DateTime(2026, 1, 1, 14, 1);
    final outcome = await service.syncAll();

    // remote-2 的远端版本未变化：到期扫描只请求第一页，结果为 Throttled，资源库不会重新加载。
    expect(outcome, isA<CommunitySyncThrottled>());
    expect(api.detailCalls.where((id) => id == 'remote-1'), hasLength(2));
    expect(api.detailCalls.where((id) => id == 'remote-2'), hasLength(2));
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-1'),
      DateTime(2026, 1, 1, 13, 30).millisecondsSinceEpoch,
    );
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-2'),
      now.millisecondsSinceEpoch,
    );
  });

  test('新加入的合集以加入时间为初始后台刷新基线', () async {
    final now = DateTime(2026, 1, 1, 12);
    await _insertCollection(
      database,
      'local-1',
      'remote-1',
      'One',
      createdDate: now.subtract(const Duration(minutes: 30)),
    );
    final api = _FakeCommunityApi(
      [_catalogEntry('remote-1', 'One')],
      {'remote-1': const []},
    );
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    final service = CommunitySyncService(
      database: database,
      api: api,
      preferences: preferences,
      now: () => now,
    );

    final outcome = await service.syncAll();

    expect(outcome, isA<CommunitySyncThrottled>());
    expect(api.detailCalls, isEmpty);
    expect(
      preferences.getInt('community_collection_last_sync_at_v2:local-1'),
      isNull,
    );
  });
}

class _NotFoundCommunityApi extends _FakeCommunityApi {
  _NotFoundCommunityApi() : super(const [], const {});

  @override
  Future<CommunityCollectionDetailPage> getCollectionDetail(
    String collectionId, {
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    detailCalls.add(collectionId);
    throw CommunityCollectionNotFound(collectionId);
  }
}

/// [missing] 为 true 时详情返回 404，否则正常返回，用于模拟合集下架后重新上架。
class _ToggleCommunityApi extends _FakeCommunityApi {
  _ToggleCommunityApi(super.catalogEntries, super.filesByCollection);

  var missing = false;

  @override
  Future<CommunityCollectionDetailPage> getCollectionDetail(
    String collectionId, {
    String? cursor,
    CancelToken? cancelToken,
  }) {
    if (missing) {
      detailCalls.add(collectionId);
      throw CommunityCollectionNotFound(collectionId);
    }
    return super.getCollectionDetail(
      collectionId,
      cursor: cursor,
      cancelToken: cancelToken,
    );
  }
}

PublicCollectionCatalogEntry _catalogEntry(
  String id,
  String name, {
  String? authorNickname,
  String? coverUrlChina,
  DateTime? updatedAt,
}) {
  return PublicCollectionCatalogEntry(
    id: id,
    name: name,
    description: null,
    coverUrl: null,
    coverUrlChina: coverUrlChina,
    authorNickname: authorNickname,
    fileCount: 1,
    publishedAt: DateTime(2026, 1, 1),
    updatedAt: updatedAt,
  );
}

CommunityCollectionFile _file(
  String id,
  String title, {
  int? duration = 10,
  CommunityDifficulty? difficulty,
  List<MediaTag> tags = const [],
  String? description,
}) {
  return CommunityCollectionFile(
    id: id,
    title: title,
    description: description,
    mediaType: CommunityMediaType.audio,
    durationSec: duration,
    fileSizeBytes: null,
    difficulty: difficulty,
    tags: tags,
    publishedAt: null,
    sortOrder: 0,
    mediaUrl: 'https://example.com/$id.m4a',
  );
}

Future<void> _insertCollection(
  db.AppDatabase database,
  String localId,
  String remoteId,
  String name, {
  DateTime? createdDate,
  DateTime? updatedAt,
}) {
  final createdAt = createdDate ?? DateTime(2026, 1, 1);
  return database.collectionDao.upsert(
    db.CollectionsCompanion(
      id: Value(localId),
      name: Value(name),
      createdDate: Value(createdAt),
      updatedAt: Value(updatedAt ?? createdAt),
      source: const Value('community'),
      remoteId: Value(remoteId),
    ),
  );
}

/// 模拟新订阅尚未取得完整资料的状态。
/// 写入上次完整拉取的时间，用于判断内容版本未变化时能否跳过分页。
Future<void> _seedFullFetch(
  SharedPreferences preferences,
  String localId,
  DateTime at,
) {
  return preferences.setInt(
    'community_collection_last_full_fetch_at_v2:$localId',
    at.millisecondsSinceEpoch,
  );
}

Future<void> _markPending(db.AppDatabase database, String localId) {
  return (database.update(
    database.collections,
  )..where((row) => row.id.equals(localId))).write(
    const db.CollectionsCompanion(communityContentPending: Value(true)),
  );
}

Future<void> _insertFile(
  db.AppDatabase database,
  String collectionId,
  String remoteId,
  String name, {
  int duration = 10,
}) async {
  await database.audioItemDao.upsert(
    db.AudioItemsCompanion(
      id: Value('local-$remoteId'),
      name: Value(name),
      addedDate: Value(DateTime(2026, 1, 1)),
      updatedAt: Value(DateTime(2026, 1, 1)),
      totalDuration: Value(duration),
      remoteAudioId: Value(remoteId),
    ),
  );
  await database
      .into(database.collectionAudioItems)
      .insert(
        db.CollectionAudioItemsCompanion(
          collectionId: Value(collectionId),
          audioItemId: Value('local-$remoteId'),
          addedAt: Value(DateTime(2026, 1, 1)),
          sortOrder: const Value(0),
        ),
      );
}
