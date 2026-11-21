import 'dart:async';

import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../integration_test/helpers/app_interaction_simulator.dart';
import 'memory_sync_server.dart';
import 'sync_device.dart';
import 'sync_log_recorder.dart';

/// 一个多设备场景：共享模拟服务端，每台设备有独立数据库、同步服务和界面。
///
/// 界面回调（例如首次选择弹窗）在测试 Zone 中执行，数据库和同步服务在真实
/// 事件循环中执行；所有等待都交替推进真实时间与界面帧，同时兼容 widget 测试的
/// 假时间绑定和原生集成测试的实时绑定。
class _Scenario {
  _Scenario(this.tester) : simulator = AppInteractionSimulator(tester);

  final WidgetTester tester;
  final AppInteractionSimulator simulator;
  final server = MemoryServer();
  final logs = SyncLogRecorder();
  final devices = <SyncDevice>[];
  static const _timeout = Duration(seconds: 15);

  Future<SyncDevice> device(
    String name, {
    String userId = 'user-a',
    bool enabled = true,
    Map<String, MemoryServer> accounts = const {},
  }) async {
    final device = SyncDevice(
      name,
      server: server,
      userId: userId,
      accounts: accounts,
    );
    await act(() => device.open(enabled: enabled));
    devices.add(device);
    return device;
  }

  /// 推进一小段真实时间和一帧界面。
  Future<void> step() async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 10));
  }

  /// 在真实事件循环中执行服务或数据库操作，等待期间持续推进界面。
  Future<T> act<T>(Future<T> Function() body) async {
    late T result;
    Object? error;
    StackTrace? stackTrace;
    var done = false;
    // 回调也注册在根 Zone，错误由下方统一抛出，不会成为未处理异常。
    Zone.root.run(() {
      body().then(
        (value) {
          result = value;
          done = true;
        },
        onError: (Object caught, StackTrace trace) {
          error = caught;
          stackTrace = trace;
          done = true;
        },
      );
    });
    final deadline = DateTime.now().add(_timeout);
    while (!done) {
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure('操作超时\n同步日志:\n${logs.describe()}');
      }
      await step();
    }
    if (error case final caught?) {
      Error.throwWithStackTrace(caught, stackTrace!);
    }
    return result;
  }

  /// 等待结构化日志出现。
  Future<SyncLogEvent> until(
    String event, {
    Map<String, String> where = const {},
    int from = 0,
  }) async {
    final deadline = DateTime.now().add(_timeout);
    while (true) {
      final found = logs.first(event, where: where, from: from);
      if (found != null) return found;
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure(
          '等待同步日志超时: $event $where\n事件:\n${logs.describe(from: from)}',
        );
      }
      await step();
    }
  }

  /// 等待界面目标出现。
  Future<void> waitUi(Finder target) async {
    final deadline = DateTime.now().add(_timeout);
    while (target.evaluate().isEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure('等待界面超时: $target\n同步日志:\n${logs.describe()}');
      }
      await step();
    }
  }

  /// 等待界面目标消失。
  Future<void> waitGone(Finder target) async {
    final deadline = DateTime.now().add(_timeout);
    while (target.evaluate().isNotEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure('等待界面消失超时: $target');
      }
      await step();
    }
  }

  Future<void> tap(Finder target, String action) =>
      simulator.tap(target, action: action);

  Future<void> show() async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1.0;
    await simulator.launch(
      MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        home: Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                for (final device in devices) Expanded(child: device.view()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// 重建设备同步服务前先卸载界面，避免界面继续引用已释放的 ProviderContainer。
  Future<void> replaceService(SyncDevice device) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await act(device.replaceService);
    await show();
  }

  /// 读取设备上的合集；断言必须在测试 Zone 中执行，不能放进 [act]。
  Future<Collection?> collectionOf(SyncDevice device, String remoteId) =>
      act(() => device.byRemoteId(remoteId));

  Future<bool> learning(SyncDevice device, String audioId) =>
      act(() => device.hasLearning(audioId));

  Finder on(SyncDevice device, Finder finder) => find.descendant(
    of: find.byKey(ValueKey('device-${device.name}')),
    matching: finder,
  );

  Future<void> expectBanner(SyncDevice device, String text) =>
      waitUi(on(device, find.text(text)));

  /// 在首次选择弹窗中确认；[option] 为有云端历史时的策略名称。
  Future<void> confirmInitialChoice({String? option, int from = 0}) async {
    await waitUi(find.byType(AlertDialog));
    if (option != null) await tap(find.text(option), 'select_initial_option');
    await tap(
      find.widgetWithText(FilledButton, '开始同步'),
      'confirm_initial_sync',
    );
    await until('first_sync_completed', from: from);
    await waitGone(find.byType(AlertDialog));
  }

  /// 启动会话并通过真实首次选择弹窗完成首次同步。
  Future<void> firstSync(SyncDevice device, {String? option}) async {
    final mark = logs.mark;
    await act(device.start);
    await confirmInitialChoice(option: option, from: mark);
  }

  /// 本机订阅并等待服务端处理结果。
  Future<String> subscribe(SyncDevice device, String remoteId) async {
    final mark = logs.mark;
    final id = await act(() => device.service.subscribe(remoteId));
    await until('push_result', from: mark);
    return id;
  }

  Future<void> unsubscribe(SyncDevice device, String localId) async {
    final mark = logs.mark;
    await act(() => device.service.unsubscribe(localId));
    await until('push_result', from: mark);
  }

  Future<void> dispose() async {
    await tester.pumpWidget(const SizedBox.shrink());
    await act(() async {
      for (final device in devices) {
        await device.close();
      }
    });
    logs.dispose();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  }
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
      await s.expectBanner(a, '「旧合集甲」已下架，已保留在本机，不会同步到其它设备');
      expect(s.on(a, find.text('仅本机')), findsOneWidget);

      // 之后的轮询不会因云端没有该订阅而删除本机资料。
      final poll = s.logs.mark;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      expect(s.logs.count('subscriptions_projected', from: poll), 0);
      expect(await s.learning(a, 'audio-x'), isTrue);

      await s.tap(s.on(a, find.text('知道了')), 'dismiss_sync_failures');
      await s.until('failures_dismissed', from: poll);
      await s.expectBanner(a, '订阅已同步');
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
      expect(b.service.state.failures, isEmpty);
      await s.waitUi(s.on(b, find.text('订阅已同步')));
      expect(s.on(b, find.byType(ListTile)), findsNothing);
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
        ('result_recovered', {'mutationId': '1', 'serverVersion': '1'}),
        ('push_sent', {'mutationId': '2', 'baseVersion': '1'}),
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
      expect(a.service.state.failures, isEmpty);
    });

    _scenario('离线订阅立即可见并提示离线，恢复网络后同步完成', (s) async {
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      s.server.offline = true;
      final mark = s.logs.mark;
      await s.act(() => a.service.subscribe(collection(1)));
      await s.until('cycle_failed', where: {'phase': 'offline'}, from: mark);
      await s.waitUi(s.on(a, find.text('共享合集（资料待补全）')));
      await s.expectBanner(a, '同步暂不可用，本机修改已保留');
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
      await s.expectBanner(a, '订阅已同步');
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
      await s.until('failures_changed', from: conflict);
      s.logs.expectInOrder([
        ('push_sent', {'action': 'unsubscribe', 'baseVersion': '1'}),
        ('push_result', {'status': 'conflict', 'currentState': 'subscribed'}),
        ('subscriptions_projected', {'added': '1'}),
        ('failures_changed', {'count': '1', 'reasons': 'conflict'}),
      ], from: conflict);
      expect(s.server.isSubscribed(collection(1)), isTrue);
      expect(
        (await s.collectionOf(b, collection(1)))!.syncOwnerUserId,
        'user-a',
      );
      await s.expectBanner(b, '「共享合集（资料待补全）」已在其它设备修改，本机的操作未生效');
    });

    _scenario('Bootstrap 不含墓碑的新设备再次订阅已取消的合集，不冲突', (s) async {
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
      expect(s.logs.count('failures_changed', from: mark), 0);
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
      await s.expectBanner(a, '同步失败，请重试；若提示版本不兼容，请更新应用');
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
      expect(s.on(a, find.text('选择同步方式')), findsNothing);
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
      expect(a.service.state.failures, isEmpty);
    });

    _scenario('切换账号清理旧账号投影，新账号重新首次选择', (s) async {
      final other = MemoryServer();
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
      await s.expectBanner(a, '同步失败，请重试；若提示版本不兼容，请更新应用');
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
      await s.expectBanner(a, '同步暂不可用，本机修改已保留');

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
      await s.expectBanner(a, '登录已失效，请重新登录以继续同步');
      s.server.failure = null;
      final recovered = s.logs.mark;
      await s.act(a.start);
      await s.until('cycle_done', from: recovered);
      await s.expectBanner(a, '订阅已同步');
    });
  });
}
