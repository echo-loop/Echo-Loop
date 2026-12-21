import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/collection_subscription_sync_handler.dart';
import 'package:echo_loop/features/user_sync/domain/podcast_subscription_sync_handler.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_sync_server.dart';

const _podcastKey = 'https://example.com/feed';

class TestClient {
  /// [activeEntityTypes] 为 null 时声明全部 Handler，模拟所有类别都开启。
  TestClient(
    this.server,
    String id, {
    Set<String>? activeEntityTypes,
    Set<String> deferredEntityTypes = const {},
  }) {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    repository = SyncRepository(
      database: database,
      createClientId: () => id,
      log: (_) {},
    );
    manager = SyncManager(
      repository: repository,
      remote: server,
      jitter: () => 0,
      now: () => fixedNow ?? DateTime.now(),
      log: (_) {},
      activeEntityTypes: activeEntityTypes,
      deferredEntityTypes: deferredEntityTypes,
      handlers: [
        PodcastSubscriptionSyncHandler(
          (_, _) async {},
          (_, key) async => podcastDetached.add(key),
        ),
        CollectionSubscriptionSyncHandler(
          // 与生产投影一致：只管理本账号拥有的合集，仅本机合集不受影响。
          writeSubscriptions: (scope, ids) async {
            projectionCount++;
            if (failProjection) throw StateError('模拟业务投影失败');
            await (database.delete(
              database.collections,
            )..where((row) => row.syncOwnerUserId.equals('user'))).go();
            for (final id in ids) {
              await database.collectionDao.upsert(
                CollectionsCompanion.insert(
                  id: id,
                  name: '同步占位',
                  remoteId: Value(id),
                  syncOwnerUserId: const Value('user'),
                  createdDate: DateTime.utc(2026),
                  updatedAt: DateTime.utc(2026),
                ),
              );
            }
          },
          detachSubscription: (scope, id, {required unavailable}) async {
            detached.add((id, unavailable));
            await (database.update(
              database.collections,
            )..where((row) => row.remoteId.equals(id))).write(
              const CollectionsCompanion(syncOwnerUserId: Value(null)),
            );
          },
        ),
      ],
    );
  }
  final MemoryServer server;
  DateTime? fixedNow;
  late final AppDatabase database;
  late final SyncRepository repository;
  late final SyncManager manager;
  late SyncScope scope;
  int projectionCount = 0;
  bool failProjection = false;
  final List<(String, bool)> detached = [];
  final List<String> podcastDetached = [];
  Future<void> initialize() async {
    scope = (await repository.getOrCreateClient('user')).scope;
  }

  Future<void> enqueue(
    String action, {
    int? baseVersion,
    String id = collectionId,
  }) async {
    await repository.enqueue(
      scope: scope,
      entityType: 'collection_subscription',
      naturalKey: id,
      action: action,
      baseVersion: baseVersion,
      data: {'collectionId': id},
      writeLocal: (_) async {},
    );
  }

  /// 本机是否保留该合集（含已转为仅本机的合集）。
  Future<bool> get subscribed async =>
      (await database.collectionDao.getById(collectionId)) != null;

  /// 合集是否仍由云端投影管理。
  Future<bool> get owned async =>
      (await database.collectionDao.getById(collectionId))?.syncOwnerUserId ==
      'user';
  Future<void> close() async {
    await manager.dispose();
    await database.close();
  }
}

void main() {
  setUpAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });
  tearDownAll(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = false;
  });
  late MemoryServer server;
  late TestClient a;
  late TestClient b;
  setUp(() async {
    server = MemoryServer();
    a = TestClient(server, 'client-a');
    b = TestClient(server, 'client-b');
    await a.initialize();
    await b.initialize();
  });
  tearDown(() async {
    await a.close();
    await b.close();
  });

  test('同一会话空拉取跳过投影，远端变更和会话重启仍投影', () async {
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.projectionCount, 1);
    await a.manager.requestSync();
    expect(a.manager.status.phase, SyncPhase.idle);
    expect(a.projectionCount, 1);

    await b.enqueue('subscribe');
    await b.manager.start(b.scope, synchronizeLocal: true);
    await a.manager.requestSync();
    expect(await a.owned, isTrue);
    expect(a.projectionCount, 2);
    await a.manager.requestSync();
    expect(a.projectionCount, 2);
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.projectionCount, 3);
  });

  test('两个客户端完整往返收敛，连续操作继承前次成功版本', () async {
    await a.enqueue('subscribe');
    await a.enqueue('unsubscribe');
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.idle);
    expect(server.sent.map((m) => m.baseVersion), [null, 1, 2]);
    expect(server.pushBatches, [1, 1, 1]);
    await b.manager.start(b.scope, synchronizeLocal: true);
    expect(await a.subscribed, isTrue);
    expect(await b.subscribed, isTrue);
    await b.enqueue('unsubscribe', baseVersion: 3);
    await b.manager.requestSync();
    await a.manager.requestSync();
    expect(await a.subscribed, isFalse);
    expect(await b.subscribed, isFalse);
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
    // 已安全确认且无人依赖的成功操作不再保留在日志中。
    expect(await a.repository.journal(a.scope), isEmpty);
    expect(server.calls.take(3), ['bootstrap', 'pull', 'push']);
  });

  test('离线保留队列，恢复后两个客户端收敛', () async {
    await a.enqueue('subscribe');
    server.offline = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.offline);
    expect(a.manager.status.retryAfter, const Duration(seconds: 1));
    expect((await a.repository.pendingMutations(a.scope)).length, 1);
    server.offline = false;
    await a.manager.requestSync();
    await b.manager.start(b.scope, synchronizeLocal: true);
    expect(await a.subscribed, isTrue);
    expect(await b.subscribed, isTrue);
  });

  test('服务端提交后响应丢失，由 Pull 安全确认且不重复上传', () async {
    await a.enqueue('subscribe');
    server.loseResponse = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.offline);
    expect(
      (await a.repository.requireClient(a.scope)).acknowledgedMutationId,
      0,
    );
    await a.manager.requestSync();
    await b.manager.start(b.scope, synchronizeLocal: true);
    expect(server.sent.length, 1);
    expect(
      (await a.repository.requireClient(a.scope)).acknowledgedMutationId,
      1,
    );
    expect(await a.subscribed, isTrue);
    expect(await b.subscribed, isTrue);
  });

  test('过期视图的取消订阅接受 conflict，不覆盖其它设备重新加入的订阅', () async {
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    await b.manager.start(b.scope, synchronizeLocal: true);
    // A 取消后又重新订阅（v3），B 仍以 v1 视图取消。
    await a.enqueue('unsubscribe', baseVersion: 1);
    await a.manager.requestSync();
    await a.enqueue('subscribe', baseVersion: 2);
    await a.manager.requestSync();
    await b.enqueue('unsubscribe', baseVersion: 1);
    await b.manager.requestSync();
    expect(server.subscribed, isTrue);
    expect(await b.owned, isTrue);
    expect(await b.repository.pendingMutations(b.scope), isEmpty);
    expect(server.sent.length, 4);
  });

  test('订阅不比较版本：Bootstrap 未返回已删除订阅的设备再次订阅直接恢复', () async {
    await a.enqueue('subscribe');
    await a.enqueue('unsubscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(server.subscribed, isFalse);
    // B 的 Bootstrap 不含已删除的订阅，只能以 baseVersion=null 订阅。
    await b.manager.start(b.scope, synchronizeLocal: true);
    await b.enqueue('subscribe');
    await b.manager.requestSync();
    expect(server.subscribed, isTrue);
    expect(await b.owned, isTrue);
    await a.manager.requestSync();
    expect(await a.owned, isTrue);
  });

  test('Push 响应丢失时由 Pull 来源编号恢复结果，后继操作继承准确版本', () async {
    await a.enqueue('subscribe');
    await a.enqueue('unsubscribe');
    server.loseResponse = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.offline);
    await a.manager.requestSync();
    expect(a.manager.status.phase, SyncPhase.idle);
    // 后继取消以恢复出的 v1 为基础，不会因原版本约束冲突而丢失用户意图。
    expect(server.sent.map((m) => m.baseVersion), [null, 1]);
    expect(server.subscribed, isFalse);
    expect(await a.subscribed, isFalse);
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
  });

  test('未完成首次选择只读基线，不覆盖本地或上传队列', () async {
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: false);
    expect(server.sent, isEmpty);
    expect(await a.subscribed, isFalse);
    expect((await a.repository.pendingMutations(a.scope)).length, 1);
    expect(
      (await a.repository.requireClient(a.scope)).firstSyncCompleted,
      isFalse,
    );
  });

  test('Bootstrap 分页失败不会提交半份基线或 Cursor', () async {
    server.subscribed = true;
    server.version = 1;
    server.pagedBootstrap = true;
    server.failBootstrapPage = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.error);
    expect(await a.repository.authoritativeRecords(a.scope), isEmpty);
    expect(
      (await a.repository.requireClient(a.scope)).bootstrapCompleted,
      isFalse,
    );
    expect(await a.subscribed, isFalse);
  });

  test('投影失败时基线、Cursor 和安全确认一起回滚', () async {
    await a.manager.start(a.scope, synchronizeLocal: true);
    await a.enqueue('subscribe');
    a.failProjection = true;
    // 首次 Pull 投影失败，尚未 Push。
    await a.manager.requestSync();
    expect(server.sent, isEmpty);
    a.failProjection = false;
    server.loseResponse = true;
    await a.manager.requestSync();
    a.failProjection = true;
    await a.manager.requestSync();
    final client = await a.repository.requireClient(a.scope);
    expect(client.pullCursor, 0);
    expect(client.acknowledgedMutationId, 0);
    expect(await a.repository.authoritativeRecords(a.scope), isEmpty);
    a.failProjection = false;
    await a.manager.requestSync();
    expect(
      (await a.repository.requireClient(a.scope)).acknowledgedMutationId,
      1,
    );
  });

  test('并发触发合并，停止后迟到响应不写库', () async {
    await a.manager.start(a.scope, synchronizeLocal: true);
    final gate = Completer<void>();
    server.pullGate = gate;
    final run = a.manager.requestSync();
    final second = a.manager.requestSync();
    expect(identical(run, second), isTrue);
    a.manager.stop();
    gate.complete();
    await run;
    expect(a.manager.status.phase, SyncPhase.stopped);
    expect((await a.repository.requireClient(a.scope)).pullCursor, 0);
    expect(server.maxActivePushes, 0);
  });

  test('服务端水位超过本机历史时报告身份异常，不上传新编号', () async {
    server.committed['client-a'] = 3;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.error);
    expect(a.manager.status.error, isA<SyncIdentityException>());
    expect(server.sent, isEmpty);
    expect(
      (await a.repository.requireClient(a.scope)).bootstrapCompleted,
      isFalse,
    );
  });
  test('重复 Push 后安全确认，响应丢失不臆造结果且不删除本机资料', () async {
    await a.enqueue('subscribe');
    server.reject = true;
    server.loseResponse = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    server.hideWatermark = true;
    await a.manager.requestSync();
    expect(server.sent.length, 2);
    expect(server.sent[0].toJson(), server.sent[1].toJson());
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
    // 失败已安全确认并随日志修剪删除；原因未知时不标记下架，本机资料保留为仅本机。
    expect(await a.repository.journal(a.scope), isEmpty);
    expect(a.detached, [(collectionId, false)]);
    expect(await a.subscribed, isTrue);
    expect(await a.owned, isFalse);
  });

  test('首次发送后失败重试信封保持原样', () async {
    await a.enqueue('subscribe');
    server.failBeforeCommit = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(
      (await a.repository.pendingMutations(a.scope)).single.firstSentAt,
      isNotNull,
    );
    await a.manager.requestSync();
    expect(server.sent.length, 2);
    expect(server.sent[0].toJson(), server.sent[1].toJson());
    expect(await a.subscribed, isTrue);
  });

  test('Bootstrap 分页间取消由增量重放补齐，只投影最终结果', () async {
    server.subscribed = true;
    server.version = 1;
    server.pagedBootstrap = true;
    server.onSecondBootstrapPage = () async {
      server.subscribed = false;
      server.version = 2;
      server.changes.add({'seq': 2, ...remoteRecord(2, deleted: true)});
    };
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.idle);
    expect(await a.subscribed, isFalse);
    expect(
      (await a.repository.authoritativeRecords(a.scope)).single.serverVersion,
      2,
    );
    expect((await a.repository.requireClient(a.scope)).pullCursor, 2);
  });

  test('Push 后 Cursor 过期重建保留已知删除版本和待传操作', () async {
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    await a.enqueue('unsubscribe', baseVersion: 1);
    await a.manager.requestSync();
    await a.enqueue('subscribe', baseVersion: 2);
    server.expiredPulls = 1;
    server.expireAfterPush = true;
    await a.manager.requestSync();
    expect(a.manager.status.phase, SyncPhase.idle);
    expect(await a.subscribed, isTrue);
    expect(server.sent.last.baseVersion, 2);
    expect(
      (await a.repository.requireClient(a.scope)).acknowledgedMutationId,
      3,
    );
  });

  test('取消订阅冲突返回的权威版本补入基线，投影恢复云端订阅', () async {
    server.subscribed = true;
    server.version = 4;
    await a.manager.start(a.scope, synchronizeLocal: true);
    server.version = 5;
    server.subscribed = true;
    await a.enqueue('unsubscribe', baseVersion: 4);
    await a.manager.requestSync();
    final record = (await a.repository.authoritativeRecords(a.scope)).single;
    expect(record.deleted, isFalse);
    expect(record.serverVersion, 5);
    expect(await a.owned, isTrue);
    expect(server.sent.length, 1);
  });

  test('未知实体停止同步，不保存 Cursor 或覆盖业务表', () async {
    server.subscribed = true;
    server.version = 1;
    server.unknownEntity = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.error);
    expect(a.manager.status.error, isA<FormatException>());
    expect(
      (await a.repository.requireClient(a.scope)).bootstrapCompleted,
      isFalse,
    );
    expect(await a.repository.authoritativeRecords(a.scope), isEmpty);
  });

  test('429 遵循 Retry-After，认证失效暂停自动及手动重试', () async {
    a.fixedNow = DateTime.utc(2026);
    server.failure = const SyncApiException(
      statusCode: 429,
      code: 'RATE_LIMITED',
      message: '模拟限流',
      retryAfter: Duration(seconds: 60),
    );
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.retryAfter, const Duration(seconds: 60));
    final limitedCalls = server.calls.length;
    await a.manager.requestSync();
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(server.calls.length, limitedCalls);
    a.fixedNow = a.fixedNow!.add(const Duration(seconds: 61));
    server.failure = const SyncApiException(
      statusCode: 401,
      code: 'UNAUTHORIZED',
      message: '模拟会话失效',
    );
    await a.manager.requestSync();
    expect(a.manager.status.phase, SyncPhase.authenticationRequired);
    final count = server.calls.length;
    server.failure = null;
    await a.manager.requestSync();
    expect(server.calls.length, count);
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.idle);
  });

  test('退避按 1、2、4、8、16、30 秒增长并封顶', () async {
    server.offline = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.retryAfter, const Duration(seconds: 1));
    for (final seconds in [2, 4, 8, 16, 30, 30]) {
      await a.manager.requestSync();
      expect(a.manager.status.retryAfter, Duration(seconds: seconds));
    }
    a.manager.stop();
    expect(a.manager.status.phase, SyncPhase.stopped);
    server.offline = false;
  });

  test('事务投影期间停止，提交前会话守卫回滚所有写入', () async {
    var current = true;
    await expectLater(
      a.repository.applyRemotePage(
        scope: a.scope,
        records: [
          CollectionSubscriptionSyncHandler(
            writeSubscriptions: (_, _) async {},
            detachSubscription: (_, _, {required unavailable}) async {},
          ).decode(SyncRemoteRecord.fromJson(remoteRecord(1))),
        ],
        cursor: 1,
        serverLastMutationId: null,
        acknowledgedMutationId: null,
        replacedEntityTypes: const {'collection_subscription'},
        appliedMutations: const [],
        matchesIntent: (_, _) => false,
        onIntentFailed: (_) async {},
        isCurrent: () => current,
        project: (_, _) async {
          await a.database.collectionDao.upsert(
            CollectionsCompanion.insert(
              id: collectionId,
              name: '测试',
              createdDate: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          );
          current = false;
        },
      ),
      throwsStateError,
    );
    expect(await a.subscribed, isFalse);
    expect(await a.repository.authoritativeRecords(a.scope), isEmpty);
    expect((await a.repository.requireClient(a.scope)).pullCursor, 0);
  });
  test('Push 提交水位不等于安全确认，未确认期间保留乐观操作', () async {
    await a.enqueue('subscribe');
    server.acknowledgementOverride = 0;
    await a.manager.start(a.scope, synchronizeLocal: true);
    final client = await a.repository.requireClient(a.scope);
    expect(client.committedMutationId, 1);
    expect(client.acknowledgedMutationId, 0);
    expect((await a.repository.pendingMutations(a.scope)).length, 1);
    expect(await a.subscribed, isTrue);
    await a.manager.requestSync();
    expect(server.sent.length, 1);
    server.acknowledgementOverride = null;
    await a.manager.requestSync();
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
  });

  test('订阅被拒绝时保留本机资料为仅本机，并保留具体失败', () async {
    server.unsubscribable.add(collectionId);
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.detached, [(collectionId, true)]);
    expect(await a.subscribed, isTrue);
    expect(await a.owned, isFalse);
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
    // 后续轮询不会因为云端没有该订阅而删除本机资料。
    await a.manager.requestSync();
    expect(await a.subscribed, isTrue);
    // 失败只记诊断日志，安全确认后不再保留在队列中。
    expect(await a.repository.journal(a.scope), isEmpty);
  });

  test('被后续操作取代的失败在安全确认后清理', () async {
    server.unsubscribable.add(collectionId);
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    server.unsubscribable.clear();
    await a.enqueue('subscribe');
    await a.manager.requestSync();
    expect(await a.repository.journal(a.scope), isEmpty);
    expect(server.subscribed, isTrue);
  });

  test('服务端报告 Mutation 编号缺口时转为身份异常', () async {
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    // 服务端丢失了该客户端记录，本机下一条编号不再连续。
    server.committed.remove('client-a');
    await a.enqueue('unsubscribe', baseVersion: 1);
    await a.manager.requestSync();
    expect(a.manager.status.phase, SyncPhase.error);
    expect(a.manager.status.error, isA<SyncIdentityException>());
    expect(server.subscribed, isTrue);
  });

  test('暂停不取消在途请求，恢复后继续同步', () async {
    await a.manager.start(a.scope, synchronizeLocal: true);
    await a.enqueue('subscribe');
    final gate = Completer<void>();
    server.pullGate = gate;
    final run = a.manager.requestSync();
    a.manager.pause();
    // 暂停期间的触发不会开始新循环。
    await a.manager.requestSync().timeout(Duration.zero, onTimeout: () {});
    gate.complete();
    server.pullGate = null;
    await run;
    expect(server.subscribed, isTrue);
    final calls = server.calls.length;
    await a.manager.requestSync();
    expect(server.calls.length, calls);
    await a.manager.resume();
    expect(server.calls.length, greaterThan(calls));
    expect(a.manager.status.phase, SyncPhase.idle);
  });

  test('已启动的第二客户端逐页 Pull 三次变化后收敛', () async {
    await b.manager.start(b.scope, synchronizeLocal: true);
    await a.enqueue('subscribe');
    await a.enqueue('unsubscribe');
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    final before = server.calls.where((call) => call == 'pull').length;
    await b.manager.requestSync();
    expect(server.calls.where((call) => call == 'pull').length - before, 3);
    expect(await b.subscribed, isTrue);
    expect((await b.repository.requireClient(b.scope)).pullCursor, 3);
  });

  test('Pull 不能确认尚未发送的本地操作', () async {
    await a.enqueue('subscribe');
    server.committed['client-a'] = 1;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.error);
    expect(a.manager.status.error, isA<SyncIdentityException>());
    expect(
      (await a.repository.requireClient(a.scope)).acknowledgedMutationId,
      0,
    );
    expect(
      (await a.repository.pendingMutations(a.scope)).single.firstSentAt,
      isNull,
    );
    expect(server.sent, isEmpty);
  });
  test('已分配编号但日志丢失时停止，不报告同步成功', () async {
    await a.enqueue('subscribe');
    await a.database.delete(a.database.syncMutations).go();
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.error);
    expect(a.manager.status.error, isA<SyncIdentityException>());
    expect(server.sent, isEmpty);
    expect(
      (await a.repository.requireClient(a.scope)).lastSuccessfulSyncAt,
      isNull,
    );
  });
  test('社区 Handler 拒绝错配 UUID 和未知冲突状态', () async {
    final handler = CollectionSubscriptionSyncHandler(
      writeSubscriptions: (_, _) async {},
      detachSubscription: (_, _, {required unavailable}) async {},
    );
    expect(
      () => handler.decode(
        SyncRemoteRecord.fromJson({
          ...remoteRecord(1),
          'naturalKey': '22222222-2222-4222-8222-222222222222',
        }),
      ),
      throwsFormatException,
    );
    await a.enqueue('subscribe');
    final entry = (await a.repository.pendingMutations(a.scope)).single;
    expect(
      () => handler.recordFromResult(
        SyncJournalEntry(
          mutation: entry.mutation,
          predecessorMutationId: null,
          createdAt: DateTime.utc(2026),
          firstSentAt: null,
          result: SyncMutationResult.fromJson({
            'mutationId': 1,
            'status': 'conflict',
            'entityId': 'server-1',
            'naturalKey': collectionId,
            'currentState': 'future_state',
            'currentServerVersion': 1,
          }),
        ),
      ),
      throwsFormatException,
    );
  });
  test('多条待传操作合并为一次 Push，同键后继操作等前驱结果返回后再发', () async {
    const second = '22222222-2222-4222-8222-222222222222';
    const third = '33333333-3333-4333-8333-333333333333';
    await a.enqueue('subscribe');
    await a.enqueue('subscribe', id: second);
    await a.enqueue('subscribe', id: third);
    // 前驱同在第一批，结果未知，基础版本要等前驱成功后才能确定。
    await a.enqueue('unsubscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(server.pushBatches, [3, 1]);
    expect(server.calls.where((call) => call == 'push'), hasLength(2));
    expect(server.isSubscribed(collectionId), isFalse);
    expect(server.isSubscribed(second), isTrue);
    expect(server.isSubscribed(third), isTrue);
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
  });
  test('自动触发时待传只有延后上传的实体则不推送，其它触发一起上传', () async {
    final c = TestClient(
      server,
      'client-c',
      deferredEntityTypes: {'collection_subscription'},
    );
    await c.initialize();
    addTearDown(c.close);
    await c.manager.start(c.scope, synchronizeLocal: true);
    await c.enqueue('subscribe');
    await c.manager.requestSync(reason: 'poll', uploadDeferred: false);
    expect(server.sent, isEmpty);
    expect(await c.repository.pendingMutations(c.scope), hasLength(1));

    await c.manager.requestSync(reason: 'study_session_end');
    expect(server.sent.map((m) => m.action), ['subscribe']);
    expect(await c.repository.pendingMutations(c.scope), isEmpty);
  });
  test('推送开始后新入队的操作留到下一次触发，不在同一轮接连推送', () async {
    await a.enqueue('subscribe');
    Future<void>? enqueuedDuringPush;
    server.beforePush = (_) {
      // 模拟学习过程中高频写入：首条推送在途时又产生新的待传操作。
      enqueuedDuringPush ??= a.enqueue('unsubscribe');
    };
    await a.manager.start(a.scope, synchronizeLocal: true);
    await enqueuedDuringPush;
    expect(server.sent.map((m) => m.action), ['subscribe']);
    expect(await a.repository.pendingMutations(a.scope), hasLength(1));

    server.beforePush = null;
    await a.manager.requestSync(reason: 'poll');
    expect(server.sent.map((m) => m.action), ['subscribe', 'unsubscribe']);
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
  });
  test('循环结束通知期间的新触发不会丢失', () async {
    var idleCount = 0;
    final secondIdle = Completer<void>();
    Future<void>? followup;
    final subscription = a.manager.statuses.listen((status) {
      if (status.phase != SyncPhase.idle) return;
      idleCount++;
      if (idleCount == 1) {
        followup = a.manager.requestSync();
      } else if (!secondIdle.isCompleted) {
        secondIdle.complete();
      }
    });
    addTearDown(subscription.cancel);
    await a.manager.start(a.scope, synchronizeLocal: true);
    await followup;
    await Future<void>.delayed(Duration.zero);
    expect(secondIdle.isCompleted, isTrue);
    expect(idleCount, 2);
  });
  test('Bootstrap 只替换声明实体的基线，未声明（关闭类别）实体的基线保留', () async {
    final c = TestClient(
      server,
      'client-c',
      activeEntityTypes: {'collection_subscription'},
    );
    addTearDown(c.close);
    await c.initialize();
    for (final (entityType, key, field) in [
      ('podcast_subscription', _podcastKey, 'podcastKey'),
      ('collection_subscription', collectionId, 'collectionId'),
    ]) {
      await c.repository.saveAuthoritativeRecord(
        c.scope,
        SyncAuthoritativeRecord(
          entityType: entityType,
          naturalKey: key,
          entityId: 'server-$key',
          serverVersion: 1,
          deleted: false,
          data: {field: key, 'serverVersion': 1},
        ),
      );
    }

    await c.manager.start(c.scope, synchronizeLocal: true);

    final baseline = {
      for (final record in await c.repository.authoritativeRecords(c.scope))
        record.entityType: (record.serverVersion, record.deleted),
    };
    // 声明的实体以快照为准：快照中没有即已删除；未声明的实体不在快照范围内，原样保留。
    expect(baseline, {
      'collection_subscription': (1, true),
      'podcast_subscription': (1, false),
    });
  });

  test('关闭类别的操作响应丢失时按结果未知对账，不按过期基线判为未生效', () async {
    final c = TestClient(
      server,
      'client-c',
      activeEntityTypes: {'collection_subscription'},
    );
    addTearDown(c.close);
    await c.initialize();
    await c.repository.enqueue(
      scope: c.scope,
      entityType: 'podcast_subscription',
      naturalKey: _podcastKey,
      action: 'subscribe',
      baseVersion: null,
      data: {'podcastKey': _podcastKey},
      writeLocal: (_) async {},
    );
    server.loseResponse = true;
    await c.manager.start(c.scope, synchronizeLocal: true);
    expect(c.manager.status.phase, SyncPhase.offline);

    // 未声明的实体不随 Pull 返回，基线停留在关闭时，不能据此断定操作未生效。
    await c.manager.requestSync();
    expect(c.manager.status.phase, SyncPhase.idle);
    expect(server.sent, hasLength(1));
    expect(await c.repository.pendingMutations(c.scope), isEmpty);
    expect(c.podcastDetached, isEmpty);
  });
}
