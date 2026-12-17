import 'dart:async';

import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/domain/user_sync_settings.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_sync_server.dart';
import 'sync_device.dart';
import 'sync_scenario.dart';

/// 共享模拟服务端的多设备场景。
class _Scenario extends SyncScenario {
  _Scenario(super.tester);

  final server = MemoryServer()..version = 1;

  /// [accounts] 为其它账号使用的服务端；未列出的账号使用 [server]。
  Future<SyncDevice> device(
    String name, {
    String userId = 'user-a',
    bool enabled = true,
    Map<String, MemoryServer> accounts = const {},
  }) => addDevice(
    name,
    userId: userId,
    enabled: enabled,
    remoteFor: (id) => accounts[id] ?? server,
  );
}

void _scenario(String description, Future<void> Function(_Scenario) body) {
  testWidgets(description, (tester) async {
    final scenario = _Scenario(tester);
    try {
      await body(scenario);
    } finally {
      await scenario.dispose();
    }
  });
}

/// 用户同步多设备集成场景：真实 Drift、真实同步服务与界面、共享模拟服务端，
/// 通过结构化日志核对关键事件及其顺序。不访问任何真实数据库或后端。
void userSyncDeviceScenarios() {
  group('用户同步多设备场景', () {
    _scenario('关闭订阅的合集同步：新订阅只留本机、不拉取云端变化；重新开启时两端合并', (s) async {
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      await s.subscribe(a, collection(1));
      await s.firstSync(b, option: '合并两端');

      final off = s.logs.mark;
      await s.act(
        () => a.service.setCategories({UserSyncCategory.studyTime}),
      );
      s.logs.expectInOrder([
        ('sync_categories_changed', {}),
        ('entities_excluded', {'count': '3'}),
        ('session_categories', {'active': '0'}),
      ], from: off);

      final local = s.logs.mark;
      await s.act(() => a.service.subscribe(collection(2)));
      await s.until('subscribe_local_only', from: local);
      expect((await s.collectionOf(a, collection(2)))!.syncOwnerUserId, isNull);
      expect(s.server.isSubscribed(collection(2)), isFalse);

      await s.subscribe(b, collection(3));
      final poll = s.logs.mark;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      expect(s.logs.count('subscriptions_projected', from: poll), 0);
      expect(await s.collectionOf(a, collection(3)), isNull);
      // 关闭前已同步的订阅保留在本机。
      expect(await s.collectionOf(a, collection(1)), isNotNull);

      final on = s.logs.mark;
      await s.act(
        () => a.service.setCategories(UserSyncCategory.values.toSet()),
      );
      await s.until('entity_backfill_planned', from: on);
      await s.until('push_result', from: on);
      await s.expectSynced(a);
      expect(s.server.isSubscribed(collection(2)), isTrue);
      expect(
        (await s.collectionOf(a, collection(2)))!.syncOwnerUserId,
        'user-a',
      );
      expect(
        (await s.collectionOf(a, collection(3)))?.syncOwnerUserId,
        'user-a',
      );
      expect(s.server.isSubscribed(collection(1)), isTrue);
    });

    _scenario('网盘合集多端同步：A 订阅后 B 出现以目录命名的合集，A 取消后 B 移除', (s) async {
      const key = 'baidu:123456:/英语/BBC';
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      await s.subscribe(a, collection(1));
      await s.firstSync(b, option: '合并两端');

      final subscribed = s.logs.mark;
      await s.act(
        () => a.service.subscribeCloudDrive(
          Collection(
            id: 'cloud-a',
            name: '我的 BBC',
            createdDate: DateTime.utc(2026),
            source: CollectionSource.cloudDrive,
            cloudFolder: (
              provider: 'baidu',
              accountId: '123456',
              path: '/英语/BBC',
            ),
          ),
        ),
      );
      s.logs.expectInOrder([
        (
          'feed_subscribed',
          {'entityType': 'cloud_drive_subscription', 'synced': 'true'},
        ),
      ], from: subscribed);
      await s.until('push_result', from: subscribed);
      await s.expectSynced(a);
      expect(s.server.isSubscribed(key), isTrue);

      await s.act(() => b.service.requestSync(reason: 'poll'));
      final projected = await s.act(() => b.cloudDrives.subscriptions('user-a'));
      expect(projected, hasLength(1));
      expect(projected.single.name, 'BBC');
      expect(projected.single.cloudProvider, 'baidu');
      expect(projected.single.cloudAccountId, '123456');
      expect(projected.single.cloudFolderPath, '/英语/BBC');
      for (var i = 0; i < 100 && b.cloudDriveRefreshes == 0; i++) {
        await s.step();
      }
      expect(b.cloudDriveRefreshes, greaterThan(0));
      // 合集名称只保存在本机，不随同步覆盖。
      expect(
        (await s.act(() => a.cloudDrives.getById('cloud-a')))!.name,
        '我的 BBC',
      );

      final removed = s.logs.mark;
      await s.act(() => a.service.unsubscribeFeedCollection('cloud-a'));
      s.logs.expectInOrder([
        (
          'feed_unsubscribed',
          {'entityType': 'cloud_drive_subscription', 'synced': 'true'},
        ),
      ], from: removed);
      await s.until('push_result', from: removed);
      expect(s.server.isSubscribed(key), isFalse);
      await s.act(() => b.service.requestSync(reason: 'poll'));
      expect(await s.act(() => b.cloudDrives.subscriptions('user-a')), isEmpty);
    });

    _scenario('暂停同步期间修改只入队不上传；恢复后补传', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      await s.act(() => a.service.setEnabled(false));
      final paused = s.logs.mark;
      await s.act(() => a.service.subscribe(collection(1)));
      await s.act(() => a.service.requestSync(reason: 'poll'));
      expect(s.logs.count('cycle_start', from: paused), 0);
      expect(s.server.isSubscribed(collection(1)), isFalse);
      // 同步已暂停，退出登录时不提示未同步。
      expect(await s.act(a.service.unsyncedCountBeforeSignOut), 0);

      await s.act(() => a.service.setEnabled(true));
      await s.until('push_result', from: paused);
      await s.expectSynced(a);
      expect(s.server.isSubscribed(collection(1)), isTrue);
    });

    _scenario('同步并退出：离线时保留登录与队列，联网后上传完再退出', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      s.server.offline = true;
      await s.act(() => a.service.subscribe(collection(1)));
      expect(await s.act(a.service.unsyncedCountBeforeSignOut), 1);

      final failed = s.logs.mark;
      Object? failure;
      try {
        await s.act(
          () => a.service.signOut(
            syncFirst: true,
            signOut: () async => a.userId = null,
          ),
        );
      } on StateError catch (error) {
        failure = error;
      }
      expect(failure, isA<StateError>());
      await s.until('sign_out_sync_incomplete', from: failed);
      expect(a.userId, 'user-a');
      expect(await s.act(a.service.unsyncedCountBeforeSignOut), 1);

      s.server.offline = false;
      final retry = s.logs.mark;
      await s.act(
        () => a.service.signOut(
          syncFirst: true,
          signOut: () async => a.userId = null,
        ),
      );
      s.logs.expectInOrder([
        ('push_result', {}),
        ('signed_out', {}),
      ], from: retry);
      expect(a.userId, isNull);
      expect(s.server.isSubscribed(collection(1)), isTrue);
      expect(await s.collectionOf(a, collection(1)), isNotNull);
    });

    _scenario('直接退出保留本机订阅与队列；重新登录同一账号后继续上传，不再首次选择', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      final clientId = await s.act(a.clientId);
      s.server.offline = true;
      await s.act(() => a.service.subscribe(collection(1)));
      await s.act(
        () => a.service.signOut(
          syncFirst: false,
          signOut: () async => a.userId = null,
        ),
      );
      expect(await s.collectionOf(a, collection(1)), isNotNull);
      expect(s.server.isSubscribed(collection(1)), isFalse);

      s.server.offline = false;
      a.userId = 'user-a';
      final relogin = s.logs.mark;
      await s.act(a.start);
      await s.until('push_result', from: relogin);
      await s.expectSynced(a);
      expect(s.logs.count('initial_choice_saved', from: relogin), 0);
      expect(await s.act(a.clientId), clientId);
      expect(s.server.isSubscribed(collection(1)), isTrue);
    });

    _scenario('首次合并时已下架旧订阅被拒：保留学习资料为仅本机，提示后可清除', (s) async {
      final a = await s.device('A');
      s.server.unsubscribable.add(collection(1));
      await s.act(() async {
        await a.addCommunity(
          'legacy-x',
          collection(1),
          name: '旧合集甲',
          audios: ['audio-x'],
        );
        await a.addCommunity('legacy-y', collection(2), name: '合集乙');
      });
      await s.show();
      await s.firstSync(a);

      s.logs.expectInOrder([
        ('initial_choice_saved', {'strategy': 'merge', 'uploads': '2'}),
        (
          'push_result',
          {'status': 'rejected', 'code': 'COLLECTION_NOT_SUBSCRIBABLE'},
        ),
        (
          'mutation_failed',
          {'cause': 'rejected', 'code': 'COLLECTION_NOT_SUBSCRIBABLE'},
        ),
        ('subscription_detached', {'unavailable': 'true', 'audioCount': '1'}),
        ('first_sync_completed', {}),
      ]);
      final kept = await s.collectionOf(a, collection(1));
      expect(kept!.syncOwnerUserId, isNull);
      expect(kept.deprecatedAt, isNotNull);
      expect(await s.learning(a, 'audio-x'), isTrue);
      expect(
        (await s.collectionOf(a, collection(2)))!.syncOwnerUserId,
        'user-a',
      );
      expect(s.server.isSubscribed(collection(2)), isTrue);
      expect(s.server.isSubscribed(collection(1)), isFalse);
      // 失败不向用户展示，本机资料保留并标记为仅本机。
      expect(s.on(a, find.text('仅本机')), findsOneWidget);

      // 之后的轮询不会因云端没有该订阅而删除本机资料。
      final poll = s.logs.mark;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      expect(s.logs.count('subscriptions_projected', from: poll), 0);
      expect(await s.learning(a, 'audio-x'), isTrue);
      await s.expectSynced(a);
    });

    _scenario('另一设备取消订阅时硬删除本机资料；无变化轮询不写库也不刷新', (s) async {
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      final localId = await s.subscribe(a, collection(1));

      await s.firstSync(b, option: '合并两端');
      final mirrored = await s.collectionOf(b, collection(1));
      expect(mirrored!.syncOwnerUserId, 'user-a');
      await s.act(() => b.addStudiedAudio(mirrored.id, 'audio-b'));

      final idle = s.logs.mark;
      final refreshes = b.localRefreshes;
      await s.act(() async {
        await b.service.requestSync(reason: 'poll');
        await b.service.requestSync(reason: 'poll');
      });
      expect(s.logs.count('cycle_done', from: idle), 2);
      expect(s.logs.count('subscriptions_projected', from: idle), 0);
      expect(s.logs.count('local_refresh', from: idle), 0);
      expect(b.localRefreshes, refreshes);

      await s.unsubscribe(a, localId);
      final removed = s.logs.mark;
      await s.act(() => b.service.requestSync(reason: 'poll'));
      s.logs.expectInOrder([
        ('subscriptions_projected', {'added': '0', 'removed': '1'}),
        ('local_refresh', {}),
      ], from: removed);
      expect(await s.collectionOf(b, collection(1)), isNull);
      expect(await s.learning(b, 'audio-b'), isFalse);
      expect(
        await s.act(() => b.database.audioItemDao.getById('audio-b')),
        isNull,
      );
      await s.expectSynced(b);
      expect(
        s.on(
          b,
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(ListTile),
          ),
        ),
        findsNothing,
      );
    });

    _scenario('Push 响应丢失后立即取消：从 Pull 来源编号恢复结果，取消不冲突', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      s.server.loseResponse = true;
      final mark = s.logs.mark;
      await s.act(() async {
        final id = await a.service.subscribe(collection(1));
        await a.service.unsubscribe(id);
      });
      await s.until('cycle_failed', where: {'phase': 'offline'}, from: mark);
      await s.act(() => a.service.requestSync(reason: 'network'));
      await s.until(
        'push_result',
        where: {'mutationId': '2', 'status': 'applied'},
        from: mark,
      );
      s.logs.expectInOrder([
        ('push_sent', {'mutationId': '1', 'baseVersion': 'null'}),
        ('cycle_failed', {'phase': 'offline'}),
        ('result_recovered', {'mutationId': '1', 'serverVersion': '2'}),
        ('push_sent', {'mutationId': '2', 'baseVersion': '2'}),
        ('push_result', {'mutationId': '2', 'status': 'applied'}),
      ], from: mark);
      expect(
        s.logs.count(
          'reconciled',
          where: {'outcome': 'intentNotPresent'},
          from: mark,
        ),
        0,
      );
      expect(s.server.isSubscribed(collection(1)), isFalse);
      expect(await s.collectionOf(a, collection(1)), isNull);
      expect(await s.act(a.service.pendingCount), 0);
    });

    _scenario('离线订阅保存待传，恢复网络后同步完成', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      s.server.offline = true;
      final mark = s.logs.mark;
      await s.act(() => a.service.subscribe(collection(1)));
      await s.until('cycle_failed', where: {'phase': 'offline'}, from: mark);
      expect(await s.collectionOf(a, collection(1)), isNotNull);
      await s.expectPhase(a, SyncPhase.offline);
      expect(s.server.sent, isEmpty);
      // 离线时不尝试补全资料，等同步成功后再补。
      expect(s.logs.count('content_refresh', from: mark), 0);

      s.server.offline = false;
      await s.act(() => a.service.requestSync(reason: 'network'));
      await s.until('push_result', where: {'status': 'applied'}, from: mark);
      await s.until(
        'content_refresh',
        where: {'reason': 'pending_content'},
        from: mark,
      );
      await s.expectSynced(a);
      expect(s.server.isSubscribed(collection(1)), isTrue);
      expect(await s.act(a.service.pendingCount), 0);
    });

    _scenario('过期视图的取消订阅冲突：恢复云端订阅并提示，不覆盖其它设备', (s) async {
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      final localA = await s.subscribe(a, collection(1));
      await s.firstSync(b, option: '合并两端');

      // A 取消后重新订阅；B 未拉取，仍以旧版本取消。
      await s.unsubscribe(a, localA);
      await s.subscribe(a, collection(1));
      final conflict = s.logs.mark;
      await s.act(() async {
        final localB = (await b.byRemoteId(collection(1)))!.id;
        await b.service.unsubscribe(localB);
      });
      await s.until('mutation_failed', from: conflict);
      s.logs.expectInOrder([
        ('push_sent', {'action': 'unsubscribe', 'baseVersion': '2'}),
        ('push_result', {'status': 'conflict', 'currentState': 'subscribed'}),
        ('mutation_failed', {'cause': 'conflict'}),
        ('subscriptions_projected', {'added': '1'}),
      ], from: conflict);
      expect(s.server.isSubscribed(collection(1)), isTrue);
      expect(
        (await s.collectionOf(b, collection(1)))!.syncOwnerUserId,
        'user-a',
      );
    });

    _scenario('Bootstrap 不含已删除订阅的新设备再次订阅已取消的合集，不冲突', (s) async {
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      final id = await s.subscribe(a, collection(1));
      await s.unsubscribe(a, id);
      await s.firstSync(b, option: '合并两端');
      final mark = s.logs.mark;
      await s.subscribe(b, collection(1));
      await s.act(() => a.service.requestSync(reason: 'poll'));
      s.logs.expectInOrder([
        ('push_sent', {'action': 'subscribe', 'baseVersion': 'null'}),
        ('push_result', {'status': 'applied'}),
        ('subscriptions_projected', {'added': '1'}),
      ], from: mark);
      expect(s.logs.count('mutation_failed', from: mark), 0);
      expect(s.server.isSubscribed(collection(1)), isTrue);
    });

    _scenario('同步身份与服务端不一致：自动重置并重新首次选择，资料保留，只重置一次', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      final id = await s.subscribe(a, collection(1));
      await s.act(() => a.addStudiedAudio(id, 'audio-a'));
      final previous = await s.act(a.clientId);
      final mark = s.logs.mark;
      s.server.committed[previous] = 50;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      await s.until('session_start', from: mark);
      s.logs.expectInOrder([
        ('cycle_failed', {'errorType': 'SyncIdentityException'}),
        ('identity_reset', {}),
        ('sync_state_deleted', {'scope': 'account'}),
        ('ownership_released', {'scope': 'account', 'count': '1'}),
        ('session_start', {'firstSyncCompleted': 'false'}),
      ], from: mark);
      expect((await s.collectionOf(a, collection(1)))!.syncOwnerUserId, isNull);
      expect(await s.learning(a, 'audio-a'), isTrue);

      final choose = s.logs.mark;
      await s.confirmInitialChoice(option: '合并两端', from: choose);
      s.logs.expectInOrder([
        ('initial_choice_saved', {'uploads': '0', 'claimed': '1'}),
        ('first_sync_completed', {}),
      ], from: choose);
      final renewed = await s.act(a.clientId);
      expect(renewed, isNot(previous));
      expect(
        (await s.collectionOf(a, collection(1)))!.syncOwnerUserId,
        'user-a',
      );
      expect(await s.learning(a, 'audio-a'), isTrue);

      final again = s.logs.mark;
      s.server.committed[renewed] = 99;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      await s.until('identity_reset_skipped', from: again);
      expect(await s.act(a.clientId), renewed);
      await s.expectPhase(a, SyncPhase.error);
    });

    _scenario('恢复备份后重置全部同步身份，重新首次选择且不重复上传', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      final id = await s.subscribe(a, collection(1));
      await s.act(() => a.addStudiedAudio(id, 'audio-a'));
      final previous = await s.act(a.clientId);
      final pushes = s.server.sent.length;
      final mark = s.logs.mark;
      await s.act(() async {
        await a.service.suspendForDatabaseReplacement();
        await resetUserSyncForRestoredDatabase(
          repository: a.repository,
          collections: a.collections,
        );
      });
      await s.replaceService(a);
      await s.act(() => a.service.requestSync(reason: 'restore'));
      await s.confirmInitialChoice(option: '合并两端', from: mark);
      s.logs.expectInOrder([
        ('suspended_for_restore', {}),
        ('sync_state_deleted', {'scope': 'all'}),
        ('ownership_released', {'scope': 'all', 'count': '1'}),
        ('session_start', {'firstSyncCompleted': 'false'}),
        ('initial_choice_saved', {'uploads': '0'}),
        ('first_sync_completed', {}),
      ], from: mark);
      expect(await s.act(a.clientId), isNot(previous));
      expect(s.server.sent.length, pushes);
      expect(
        (await s.collectionOf(a, collection(1)))!.syncOwnerUserId,
        'user-a',
      );
      expect(await s.learning(a, 'audio-a'), isTrue);
    });

    _scenario('远程开关关闭时不发请求、不提示；开启后检查云端并首次选择', (s) async {
      s.server.applyRemote(collection(1), subscribe: true);
      final a = await s.device('A', enabled: false);
      await s.show();
      await s.act(() async {
        await a.start();
        await a.service.subscribe(collection(2));
        await a.service.requestSync(reason: 'manual');
      });
      for (var i = 0; i < 20; i++) {
        await s.step();
      }
      expect(s.server.calls, isEmpty);
      expect(find.byType(AlertDialog), findsNothing);
      expect(a.service.state.awaitingChoice, isFalse);
      expect(await s.act(a.service.pendingCount), 1);

      final mark = s.logs.mark;
      await s.act(() => a.service.setEnabled(true));
      await s.until('bootstrap_done', from: mark);
      s.logs.expectInOrder([
        ('sync_enabled_changed', {'enabled': 'true'}),
        ('manager_start', {'synchronizeLocal': 'false'}),
        ('bootstrap_done', {'records': '1', 'synchronizeLocal': 'false'}),
      ], from: mark);
      await s.confirmInitialChoice(option: '合并两端', from: mark);
      expect(s.logs.count('client_renewed', from: mark), 1);
      expect(s.server.isSubscribed(collection(1)), isTrue);
      expect(s.server.isSubscribed(collection(2)), isTrue);
      expect(s.server.sent.map((m) => m.naturalKey), [collection(2)]);
    });

    _scenario('进入后台不取消在途 Push，响应正常保存，回前台后继续', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      final gate = Completer<void>();
      s.server.pushGate = gate;
      final mark = s.logs.mark;
      await s.act(() => a.service.subscribe(collection(1)));
      await s.until('push_sent', from: mark);
      await s.act(() => a.service.setForeground(false));
      await s.until('paused', where: {'inFlight': 'true'}, from: mark);
      s.server.pushGate = null;
      gate.complete();
      await s.until('push_result', where: {'status': 'applied'}, from: mark);
      await s.until('cycle_done', from: mark);
      final resumed = s.logs.mark;
      await s.act(() => a.service.setForeground(true));
      s.logs.expectInOrder([
        ('resumed', {}),
        ('cycle_start', {'reasons': 'resume'}),
        ('cycle_done', {}),
      ], from: resumed);
      expect(s.logs.count('cycle_failed', from: mark), 0);
      expect(s.server.sent, hasLength(1));
      expect(await s.act(a.service.pendingCount), 0);
    });

    _scenario('切换账号清理旧账号投影，新账号重新首次选择', (s) async {
      final other = MemoryServer()..version = 1;
      final a = await s.device('A', accounts: {'user-b': other});
      await s.show();
      await s.firstSync(a);
      final id = await s.subscribe(a, collection(1));
      await s.act(() => a.addStudiedAudio(id, 'audio-a'));
      a.userId = 'user-b';
      final mark = s.logs.mark;
      await s.firstSync(a);
      s.logs.expectInOrder([
        ('owned_subscriptions_cleared', {'count': '1'}),
        ('session_start', {'firstSyncCompleted': 'false'}),
        ('first_sync_completed', {}),
      ], from: mark);
      expect(await s.collectionOf(a, collection(1)), isNull);
      expect(await s.learning(a, 'audio-a'), isFalse);
      expect(other.sent, isEmpty);
      expect(s.server.isSubscribed(collection(1)), isTrue);
    });

    _scenario('大量订阅：Bootstrap 一次投影 60 个，逐页取消后一次刷新全部移除', (s) async {
      for (var index = 1; index <= 60; index++) {
        s.server.applyRemote(collection(index), subscribe: true);
      }
      final a = await s.device('A');
      await s.show();
      final mark = s.logs.mark;
      await s.firstSync(a, option: '以云端为准');
      // 首次选择在同一事务中投影，事务提交后才记录选择已保存。
      s.logs.expectInOrder([
        ('bootstrap_done', {'records': '60'}),
        ('subscriptions_projected', {'added': '60'}),
        ('initial_choice_saved', {'strategy': 'cloud', 'uploads': '0'}),
      ], from: mark);
      expect(
        await s.act(() => a.collections.subscriptions('user-a')),
        hasLength(60),
      );

      for (var index = 1; index <= 60; index++) {
        s.server.applyRemote(collection(index), subscribe: false);
      }
      final removal = s.logs.mark;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      expect(s.logs.count('pull_page', from: removal), 60);
      expect(
        s.logs.count(
          'subscriptions_projected',
          where: {'removed': '1'},
          from: removal,
        ),
        60,
      );
      expect(s.logs.count('local_refresh', from: removal), 1);
      expect(await s.act(() => a.collections.subscriptions('user-a')), isEmpty);
      expect(s.server.sent, isEmpty);
    });

    _scenario('未知实体停止同步并提示更新，不保存 Cursor', (s) async {
      s.server.applyRemote(collection(1), subscribe: true);
      s.server.unknownEntity = true;
      final a = await s.device('A');
      await s.show();
      final mark = s.logs.mark;
      await s.act(a.start);
      final failed = await s.until('cycle_failed', from: mark);
      expect(failed.fields['phase'], 'error');
      expect(failed.fields['errorType'], 'FormatException');
      await s.expectPhase(a, SyncPhase.error);
      expect(find.byType(AlertDialog), findsNothing);
      final client = await s.act(
        () => a.repository.getOrCreateClient('user-a'),
      );
      expect(client.bootstrapCompleted, isFalse);
      expect(client.pullCursor, 0);
    });

    _scenario('429 冷却期间各触发都推迟，401 暂停并提示登录，恢复登录后继续', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      s.server.failure = const SyncApiException(
        statusCode: 429,
        code: 'RATE_LIMITED',
        message: '模拟限流',
        retryAfter: Duration(seconds: 60),
      );
      final limited = s.logs.mark;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      final rateLimited = await s.until('cycle_failed', from: limited);
      expect(rateLimited.fields['status'], '429');
      expect(rateLimited.fields['retryMs'], '60000');
      final calls = s.server.calls.length;
      await s.act(() async {
        await a.service.requestSync(reason: 'network');
        await a.service.requestSync(reason: 'manual');
      });
      expect(s.server.calls.length, calls);
      expect(
        s.logs.count(
          'sync_deferred',
          where: {'reason': 'network'},
          from: limited,
        ),
        1,
      );
      await s.expectPhase(a, SyncPhase.offline);

      // 新会话直接遇到鉴权失效。
      s.server.failure = const SyncApiException(
        statusCode: 401,
        code: 'UNAUTHORIZED',
        message: '模拟会话失效',
      );
      await s.replaceService(a);
      final unauthorized = s.logs.mark;
      await s.act(a.start);
      await s.until(
        'cycle_failed',
        where: {'phase': 'authenticationRequired'},
        from: unauthorized,
      );
      await s.expectPhase(a, SyncPhase.authenticationRequired);
      s.server.failure = null;
      final recovered = s.logs.mark;
      await s.act(a.start);
      await s.until('cycle_done', from: recovered);
      await s.expectSynced(a);
    });
  });
}
