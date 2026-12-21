import 'dart:io';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;
  late SyncRepository repository;
  late SyncScope scope;

  Future<void> writeCollection(AppDatabase db) => db.collectionDao.upsert(
    CollectionsCompanion.insert(
      id: 'local-1',
      name: '测试合集',
      createdDate: DateTime.utc(2026),
      updatedAt: DateTime.utc(2026),
    ),
  );

  Future<SyncMutation> enqueue({
    Future<void> Function(AppDatabase)? writeLocal,
  }) => repository.enqueue(
    scope: scope,
    entityType: 'collection_subscription',
    naturalKey: 'collection-1',
    action: 'subscribe',
    baseVersion: null,
    data: {'collectionId': 'collection-1'},
    writeLocal: writeLocal ?? (_) async {},
  );

  setUp(() async {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    var nextClient = 0;
    repository = SyncRepository(
      database: database,
      createClientId: () => 'client-${++nextClient}',
    );
    scope = (await repository.getOrCreateClient('user-a')).scope;
  });

  tearDown(() => database.close());

  SyncAuthoritativeRecord record({
    String naturalKey = 'collection-1',
    int version = 5,
  }) => SyncAuthoritativeRecord(
    entityType: 'collection_subscription',
    naturalKey: naturalKey,
    entityId: 'entity-1',
    serverVersion: version,
    deleted: false,
    data: {'collectionId': naturalKey, 'serverVersion': version},
  );

  Future<void> applyPage({
    required int? serverLast,
    required int? acknowledged,
    List<SyncOriginChange> applied = const [],
    int cursor = 5,
  }) => repository.applyRemotePage(
    scope: scope,
    records: [for (final change in applied) change.record],
    cursor: cursor,
    serverLastMutationId: serverLast,
    acknowledgedMutationId: acknowledged,
    replacedEntityTypes: null,
    appliedMutations: applied,
    matchesIntent: (_, _) => true,
    onIntentFailed: (_) async {},
    isCurrent: () => true,
    project: null,
  );

  SyncPushResponse pushResponse(Map<String, Object?> result) =>
      SyncPushResponse.fromJson({
        'committedMutationId': 1,
        'results': [
          {'mutationId': 1, ...result},
        ],
      });

  test('本地业务变更与连续编号入队同时提交', () async {
    final first = await enqueue(writeLocal: writeCollection);
    final second = await enqueue();
    final client = await repository.requireClient(scope);

    expect(await database.collectionDao.getById('local-1'), isNotNull);
    expect([first.mutationId, second.mutationId], [1, 2]);
    expect(client.lastIssuedMutationId, 2);
    expect(client.acknowledgedMutationId, 0);
    expect((await repository.pendingMutations(scope)).length, 2);
  });

  test('业务写入抛错时回滚业务、队列和编号', () async {
    await expectLater(
      enqueue(
        writeLocal: (db) async {
          await writeCollection(db);
          throw StateError('模拟本地写入失败');
        },
      ),
      throwsStateError,
    );
    expect(await database.collectionDao.getById('local-1'), isNull);
    expect(await repository.pendingMutations(scope), isEmpty);
    expect((await enqueue()).mutationId, 1);
  });

  test('队列写入失败时本地业务写入也回滚', () async {
    await database.customStatement('''
      CREATE TRIGGER reject_sync_mutation BEFORE INSERT ON sync_mutations
      BEGIN SELECT RAISE(ABORT, '模拟队列写入失败'); END
    ''');
    await expectLater(
      enqueue(writeLocal: writeCollection),
      throwsA(isA<Exception>()),
    );
    expect(await database.collectionDao.getById('local-1'), isNull);
    expect((await repository.requireClient(scope)).lastIssuedMutationId, 0);
  });

  test('并发入队仍分配连续且唯一的编号', () async {
    final mutations = await Future.wait(List.generate(10, (_) => enqueue()));
    expect(mutations.map((m) => m.mutationId).toSet().length, 10);
    expect(
      (await repository.pendingMutations(scope))
          .map((m) => m.mutation.mutationId),
      List.generate(10, (i) => i + 1),
    );
  });

  test('账号不共享 Client ID、队列或编号', () async {
    await enqueue();
    final other = await repository.getOrCreateClient('user-b');
    expect(other.scope.clientId, isNot(scope.clientId));
    expect(other.lastIssuedMutationId, 0);
    expect(await repository.pendingMutations(other.scope), isEmpty);
    final forged = SyncScope(userId: 'user-b', clientId: scope.clientId);
    await expectLater(repository.pendingMutations(forged), throwsStateError);
  });

  test('已发送操作只能重试原内容，拒绝修改基础版本', () async {
    final mutation = await enqueue();
    final first = await repository.prepareToSend(scope, mutation.mutationId);
    final retry = await repository.prepareToSend(scope, mutation.mutationId);
    expect(retry.toJson(), first.toJson());
    await expectLater(
      repository.prepareToSend(scope, mutation.mutationId, baseVersion: 9),
      throwsStateError,
    );
  });

  test('整行替换实体：同键未发送的操作被改写，已发送后才追加新操作', () async {
    Future<SyncMutation> upsert(int studyTimeMs) => repository.enqueue(
      scope: scope,
      entityType: 'study_time_day',
      naturalKey: 'client-1/2026-12-02',
      action: 'upsert',
      baseVersion: null,
      data: {'studyTimeMs': studyTimeMs},
      writeLocal: (_) async {},
      replaceUnsent: true,
    );

    final first = await upsert(1000);
    final second = await upsert(2000);
    expect(second.mutationId, first.mutationId);
    final pending = await repository.pendingMutations(scope);
    expect(pending.single.mutation.data, {'studyTimeMs': 2000});
    expect(
      (await repository.requireClient(scope)).lastIssuedMutationId,
      first.mutationId,
    );

    final sent = await repository.prepareToSend(scope, first.mutationId);
    expect(sent.data, {'studyTimeMs': 2000});
    final third = await upsert(3000);
    expect(third.mutationId, first.mutationId + 1);
    final after = await repository.pendingMutations(scope);
    expect(after.map((entry) => entry.mutation.data['studyTimeMs']), [
      2000,
      3000,
    ]);
    expect(after.last.predecessorMutationId, first.mutationId);
  });

  test('同一实体连续操作记录依赖，未发送操作可确定后继基础版本', () async {
    await enqueue();
    await enqueue();
    final pending = await repository.pendingMutations(scope);
    expect(pending.first.predecessorMutationId, isNull);
    expect(pending.last.predecessorMutationId, 1);
    final prepared = await repository.prepareToSend(scope, 2, baseVersion: 9);
    expect(prepared.baseVersion, 9);
    expect(
      (await repository.prepareToSend(scope, 2)).toJson(),
      prepared.toJson(),
    );
  });

  test('伪造账号范围不能执行本地业务写入', () async {
    final forged = SyncScope(userId: 'other-user', clientId: scope.clientId);
    await expectLater(
      repository.enqueue(
        scope: forged,
        entityType: 'collection_subscription',
        naturalKey: 'key',
        action: 'subscribe',
        baseVersion: null,
        data: {},
        writeLocal: writeCollection,
      ),
      throwsStateError,
    );
    expect(await database.collectionDao.getById('local-1'), isNull);
  });

  test('Push 提交与 conflict 结果持久化，但不安全确认或删除队列', () async {
    await enqueue();
    await repository.prepareToSend(scope, 1);
    await repository.savePushResponse(
      scope,
      SyncPushResponse.fromJson({
        'committedMutationId': 1,
        'results': [
          {
            'mutationId': 1,
            'status': 'conflict',
            'entityId': 'server-1',
            'naturalKey': 'collection-1',
            'currentState': 'unsubscribed',
            'currentServerVersion': 7,
          },
        ],
      }),
    );
    final client = await repository.requireClient(scope);
    final pending = await repository.pendingMutations(scope);
    expect(client.committedMutationId, 1);
    expect(client.acknowledgedMutationId, 0);
    expect(pending.single.result, isA<SyncMutationConflict>());
    await repository.savePushResponse(
      scope,
      SyncPushResponse.fromJson({
        'committedMutationId': 1,
        'results': [
          {'mutationId': 1, 'status': 'duplicate'},
        ],
      }),
    );
    expect(
      (await repository.pendingMutations(scope)).single.result,
      isA<SyncMutationConflict>(),
    );
  });

  test('非法 Push 结果不会推进提交水位或覆盖已存结果', () async {
    await enqueue();
    await expectLater(
      repository.savePushResponse(
        scope,
        SyncPushResponse.fromJson({
          'committedMutationId': 2,
          'results': [
            {'mutationId': 2, 'status': 'duplicate'},
          ],
        }),
      ),
      throwsA(isA<SyncIdentityException>()),
    );
    expect((await repository.requireClient(scope)).committedMutationId, 0);
  });

  test('权威版本守卫防止旧更新复活已删除的记录并按账号隔离', () async {
    SyncAuthoritativeRecord record(int version, bool deleted) =>
        SyncAuthoritativeRecord(
          entityType: 'collection_subscription',
          naturalKey: 'collection-1',
          entityId: 'server-1',
          serverVersion: version,
          deleted: deleted,
          data: {'collectionId': 'collection-1', 'serverVersion': version},
        );
    expect(
      await repository.saveAuthoritativeRecord(scope, record(9, true)),
      isTrue,
    );
    expect(
      await repository.saveAuthoritativeRecord(scope, record(8, false)),
      isFalse,
    );
    expect(
      await repository.saveAuthoritativeRecord(scope, record(9, false)),
      isFalse,
    );
    expect(
      (await repository.authoritativeRecords(scope)).single.deleted,
      isTrue,
    );
    final other = await repository.getOrCreateClient('user-b');
    expect(await repository.authoritativeRecords(other.scope), isEmpty);
  });

  test('磁盘重启恢复 Client ID、队列、发送内容和编号', () async {
    await database.close();
    final dir = Directory.systemTemp.createTempSync('user_sync_restart_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/test.sqlite');
    var disk = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    var store = SyncRepository(database: disk);
    final original = await store.getOrCreateClient('disk-user');
    final mutation = await store.enqueue(
      scope: original.scope,
      entityType: 'collection_subscription',
      naturalKey: 'collection-1',
      action: 'subscribe',
      baseVersion: null,
      data: {'collectionId': 'collection-1'},
      writeLocal: (_) async {},
    );
    await store.prepareToSend(original.scope, mutation.mutationId);
    await disk.close();
    disk = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(disk.close);
    store = SyncRepository(database: disk);
    final restored = await store.getOrCreateClient('disk-user');
    expect(restored.scope.clientId, original.scope.clientId);
    expect(restored.lastIssuedMutationId, 1);
    final pending = (await store.pendingMutations(restored.scope)).single;
    expect(pending.mutation.toJson(), mutation.toJson());
    expect(pending.firstSentAt, isNotNull);
  });

  for (final kind in ['sentence', 'word', 'sense_group']) {
    test('删除 $kind 收藏时，关联复习删除不覆盖主操作结果', () async {
      final key = kind == 'sentence'
          ? '12345678-1234-4234-8234-123456789abc'
          : 'echo';
      final type = 'favorite_$kind';
      await repository.enqueue(
        scope: scope,
        entityType: type,
        naturalKey: key,
        action: 'delete',
        baseVersion: 1,
        data: {},
        writeLocal: (_) async {},
      );
      await repository.prepareToSend(scope, 1);
      await repository.savePushResponse(
        scope,
        pushResponse({'status': 'duplicate'}),
      );
      SyncAuthoritativeRecord deletion(
        String entityType,
        String naturalKey,
        int version,
      ) => SyncAuthoritativeRecord(
        entityType: entityType,
        naturalKey: naturalKey,
        entityId: 'entity-$version',
        serverVersion: version,
        deleted: true,
        data: {},
      );
      final primary = (mutationId: 1, record: deletion(type, key, 3));
      final review = (
        mutationId: 1,
        record: deletion('favorite_review', '$kind/$key', 4),
      );
      if (kind == 'word') {
        await expectLater(
          applyPage(
            serverLast: 1,
            acknowledged: 0,
            applied: [
              (
                mutationId: 1,
                record: deletion('favorite_review', 'word/other', 4),
              ),
            ],
          ),
          throwsA(isA<SyncIdentityException>()),
        );
        await applyPage(
          serverLast: 1,
          acknowledged: 0,
          cursor: 3,
          applied: [primary],
        );
        await applyPage(serverLast: 1, acknowledged: 0, applied: [review]);
      } else {
        await applyPage(
          serverLast: 1,
          acknowledged: 0,
          applied: kind == 'sense_group'
              ? [review, primary]
              : [primary, review],
        );
      }
      final entry = await repository.journalEntry(scope, 1);
      expect((entry!.result as SyncMutationAccepted).serverVersion, 3);
      expect(await repository.authoritativeRecords(scope), hasLength(2));
    });
  }

  test('来源编号恢复丢失结果，未发送后继依赖的前驱在修剪时保留', () async {
    await enqueue();
    await repository.prepareToSend(scope, 1);
    await repository.savePushResponse(
      scope,
      pushResponse({'status': 'duplicate'}),
    );
    await repository.enqueue(
      scope: scope,
      entityType: 'collection_subscription',
      naturalKey: 'collection-1',
      action: 'unsubscribe',
      baseVersion: null,
      data: {'collectionId': 'collection-1'},
      writeLocal: (_) async {},
    );
    await applyPage(
      serverLast: 1,
      acknowledged: 1,
      applied: [(mutationId: 1, record: record())],
    );
    final recovered = await repository.journalEntry(scope, 1);
    expect(recovered!.reconciliation, isNull);
    expect((recovered.result! as SyncMutationAccepted).serverVersion, 5);
    expect(
      (await repository.pendingMutations(scope)).single.mutation.mutationId,
      2,
    );
  });

  test('推送响应丢失后拉取级联复习删除，按来源编号恢复结果且不判为身份异常', () async {
    // 按同步契约，收藏删除会级联产生复习删除，两条记录共享同一来源编号。
    String keyOf(int id) => '00000000-0000-4000-8000-00000000000$id';
    SyncAuthoritativeRecord deletion(
      String entityType,
      String naturalKey,
      int version,
    ) => SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: naturalKey,
      entityId: 'entity-$version',
      serverVersion: version,
      deleted: true,
      data: {},
    );

    for (var id = 1; id <= 3; id++) {
      await repository.enqueue(
        scope: scope,
        entityType: 'favorite_sentence',
        naturalKey: keyOf(id),
        action: 'delete',
        baseVersion: id,
        data: {},
        writeLocal: (_) async {},
      );
      await repository.prepareToSend(scope, id);
    }
    // 推送响应丢失：服务端已提交 1-3，本机没有收到任何 Push 结果。
    await applyPage(
      serverLast: 3,
      acknowledged: 0,
      applied: [
        for (var id = 1; id <= 3; id++) ...[
          (
            mutationId: id,
            record: deletion('favorite_sentence', keyOf(id), 10 + id),
          ),
          (
            mutationId: id,
            record: deletion(
              'favorite_review',
              'sentence/${keyOf(id)}',
              20 + id,
            ),
          ),
        ],
      ],
    );
    for (var id = 1; id <= 3; id++) {
      final entry = await repository.journalEntry(scope, id);
      expect((entry!.result! as SyncMutationAccepted).serverVersion, 10 + id);
    }
  });

  test('来源编号与本机日志不符时视为身份异常，整页不提交', () async {
    await enqueue();
    await repository.prepareToSend(scope, 1);
    await expectLater(
      applyPage(
        serverLast: 1,
        acknowledged: null,
        applied: [(mutationId: 1, record: record(naturalKey: 'collection-2'))],
      ),
      throwsA(isA<SyncIdentityException>()),
    );
    final client = await repository.requireClient(scope);
    expect(client.pullCursor, 0);
    expect(client.committedMutationId, 0);
    expect(await repository.authoritativeRecords(scope), isEmpty);
  });

  test('来源编号与已保存的拒绝结果矛盾时停止，不覆盖原结果', () async {
    await enqueue();
    await repository.prepareToSend(scope, 1);
    await repository.savePushResponse(
      scope,
      pushResponse({
        'status': 'rejected',
        'naturalKey': 'collection-1',
        'code': 'COLLECTION_NOT_FOUND',
        'message': '模拟拒绝',
      }),
    );
    await expectLater(
      applyPage(
        serverLast: 1,
        acknowledged: 1,
        applied: [(mutationId: 1, record: record())],
      ),
      throwsStateError,
    );
    expect(
      (await repository.journalEntry(scope, 1))!.result,
      isA<SyncMutationRejected>(),
    );
    expect((await repository.requireClient(scope)).acknowledgedMutationId, 0);
  });

  test('未确认的失败仍属于连续队列，安全确认后不再保留在日志中', () async {
    await enqueue();
    await repository.prepareToSend(scope, 1);
    await repository.savePushResponse(
      scope,
      pushResponse({
        'status': 'rejected',
        'naturalKey': 'collection-1',
        'code': 'COLLECTION_NOT_FOUND',
        'message': '模拟拒绝',
      }),
    );
    expect(await repository.pendingMutations(scope), hasLength(1));

    await applyPage(serverLast: 1, acknowledged: 1);
    expect(await repository.pendingMutations(scope), isEmpty);
    expect(await repository.journal(scope), isEmpty);
  });
}
