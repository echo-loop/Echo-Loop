import 'dart:async';

import 'package:drift/drift.dart' show Value, driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/collection_subscription_sync_handler.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/memory_sync_server.dart';

class TestClient {
  TestClient(this.server, String id) {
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
      handlers: [
        CollectionSubscriptionSyncHandler(
          writeSubscriptions: (scope, ids) async {
            if (failProjection) throw StateError('模拟业务投影失败');
            await database.delete(database.collections).go();
            for (final id in ids) {
              await database.collectionDao.upsert(
                CollectionsCompanion.insert(
                  id: id,
                  name: '同步占位',
                  remoteId: Value(id),
                  createdDate: DateTime.utc(2026),
                  updatedAt: DateTime.utc(2026),
                ),
              );
            }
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
  bool failProjection = false;
  Future<void> initialize() async {
    scope = (await repository.getOrCreateClient('user')).scope;
  }

  Future<void> enqueue(String action, {int? baseVersion}) async {
    await repository.enqueue(
      scope: scope,
      entityType: 'collection_subscription',
      naturalKey: collectionId,
      action: action,
      baseVersion: baseVersion,
      data: {'collectionId': collectionId},
      writeLocal: (_) async {},
    );
  }

  Future<bool> get subscribed async =>
      (await database.collectionDao.getById(collectionId)) != null;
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

  test('两个客户端完整往返收敛，连续操作继承前次成功版本', () async {
    await a.enqueue('subscribe');
    await a.enqueue('unsubscribe');
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.idle);
    expect(server.sent.map((m) => m.baseVersion), [null, 1, 2]);
    await b.manager.start(b.scope, synchronizeLocal: true);
    expect(await a.subscribed, isTrue);
    expect(await b.subscribed, isTrue);
    await b.enqueue('unsubscribe', baseVersion: 3);
    await b.manager.requestSync();
    await a.manager.requestSync();
    expect(await a.subscribed, isFalse);
    expect(await b.subscribed, isFalse);
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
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

  test('跨设备过期版本接受 conflict，不自动重提', () async {
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    await b.manager.start(b.scope, synchronizeLocal: true);
    await a.enqueue('unsubscribe', baseVersion: 1);
    await a.manager.requestSync();
    await b.enqueue('subscribe', baseVersion: 1);
    await b.manager.requestSync();
    expect(server.subscribed, isFalse);
    expect(await b.subscribed, isFalse);
    expect(
      (await b.repository.journalEntry(b.scope, 1))!.result,
      isA<SyncMutationConflict>(),
    );
    expect(await b.repository.pendingMutations(b.scope), isEmpty);
    expect(server.sent.length, 3);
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

  test('服务端水位超过本机历史时停止，不上传新编号', () async {
    server.committed['client-a'] = 3;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(a.manager.status.phase, SyncPhase.error);
    expect(server.sent, isEmpty);
    expect(
      (await a.repository.requireClient(a.scope)).bootstrapCompleted,
      isFalse,
    );
  });
  test('重复 Push 后安全确认，响应丢失不臆造成功结果', () async {
    await a.enqueue('subscribe');
    server.reject = true;
    server.loseResponse = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    server.hideWatermark = true;
    await a.manager.requestSync();
    expect(server.sent.length, 2);
    expect(server.sent[0].toJson(), server.sent[1].toJson());
    final entry = await a.repository.journalEntry(a.scope, 1);
    expect(entry!.result, isNull);
    expect(entry.reconciliation, SyncReconciliation.intentNotPresent);
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
    expect(await a.subscribed, isFalse);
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

  test('Push 后 Cursor 过期重建保留已知墓碑版本和待传操作', () async {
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

  test('墓碑未出现在 Bootstrap，conflict 补齐版本而不强制覆盖', () async {
    server.version = 4;
    await a.enqueue('subscribe');
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(await a.subscribed, isFalse);
    final record = (await a.repository.authoritativeRecords(a.scope)).single;
    expect(record.deleted, isTrue);
    expect(record.serverVersion, 4);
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
          CollectionSubscriptionSyncHandler(writeSubscriptions: (_, _) async {})
              .decode(SyncRemoteRecord.fromJson(remoteRecord(1))),
        ],
        cursor: 1,
        serverLastMutationId: null,
        acknowledgedMutationId: null,
        replaceBaseline: true,
        matchesIntent: (_, _) => false,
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

  test('已处理 rejected 保留具体失败并停止乐观重放', () async {
    await a.enqueue('subscribe');
    server.reject = true;
    await a.manager.start(a.scope, synchronizeLocal: true);
    expect(await a.subscribed, isFalse);
    expect(
      (await a.repository.journalEntry(a.scope, 1))!.result,
      isA<SyncMutationRejected>(),
    );
    expect(await a.repository.pendingMutations(a.scope), isEmpty);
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
    expect(a.manager.status.error, isA<StateError>());
    expect(server.sent, isEmpty);
    expect(
      (await a.repository.requireClient(a.scope)).lastSuccessfulSyncAt,
      isNull,
    );
  });
  test('社区 Handler 拒绝错配 UUID 和未知冲突状态', () async {
    final handler = CollectionSubscriptionSyncHandler(
      writeSubscriptions: (_, _) async {},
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
}
