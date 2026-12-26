import 'dart:async';

import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../integration_test/helpers/app_interaction_simulator.dart';
import 'sync_device.dart';
import 'sync_log_recorder.dart';

/// 多设备同步场景驱动：每台设备有独立数据库、同步服务和界面，服务端由调用方提供。
///
/// 界面回调（例如首次选择弹窗）在测试 Zone 中执行，数据库、同步服务和网络请求在真实
/// 事件循环中执行；所有等待都交替推进真实时间与界面帧，同时兼容 widget 测试的
/// 假时间绑定和原生集成测试的实时绑定。
class SyncScenario {
  SyncScenario(this.tester, {this.timeout = const Duration(seconds: 15)})
    : simulator = AppInteractionSimulator(tester);

  final WidgetTester tester;
  final AppInteractionSimulator simulator;

  /// 单次等待的上限；连接真实后端时需放宽。
  final Duration timeout;
  final logs = SyncLogRecorder();
  final devices = <SyncDevice>[];

  Future<SyncDevice> addDevice(
    String name, {
    required SyncRemoteDataSource Function(String userId) remoteFor,
    required String userId,
    bool enabled = true,
    String Function()? createClientId,
  }) async {
    final device = SyncDevice(
      name,
      remoteFor: remoteFor,
      userId: userId,
      createClientId: createClientId,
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
    final deadline = DateTime.now().add(timeout);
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
    final deadline = DateTime.now().add(timeout);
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

  /// 等待结构化日志累计出现 [count] 次。
  Future<void> untilCount(
    String event,
    int count, {
    Map<String, String> where = const {},
    int from = 0,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (logs.count(event, where: where, from: from) < count) {
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure(
          '等待同步日志 $count 次超时: $event $where\n事件:\n${logs.describe(from: from)}',
        );
      }
      await step();
    }
  }

  /// 等待界面目标出现。
  Future<void> waitUi(Finder target) async {
    final deadline = DateTime.now().add(timeout);
    while (target.evaluate().isEmpty) {
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure('等待界面超时: $target\n同步日志:\n${logs.describe()}');
      }
      await step();
    }
  }

  /// 等待界面目标消失。
  Future<void> waitGone(Finder target) async {
    final deadline = DateTime.now().add(timeout);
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

  /// 同步状态不再以界面文案呈现，断言以服务状态为准。
  Future<void> expectPhase(SyncDevice device, SyncPhase phase) =>
      waitState(device, (state) => state.phase == phase, '阶段 $phase');

  /// 等待设备完成同步：空闲、无待传，且不在首次选择或初始化中。
  Future<void> expectSynced(SyncDevice device) => waitState(
    device,
    (state) =>
        state.phase == SyncPhase.idle &&
        state.pendingCount == 0 &&
        !state.awaitingChoice &&
        !state.isInitializing,
    '同步完成',
  );

  Future<void> waitState(
    SyncDevice device,
    bool Function(UserSyncState state) matches,
    String description,
  ) async {
    final deadline = DateTime.now().add(timeout);
    while (!matches(device.service.state)) {
      if (DateTime.now().isAfter(deadline)) {
        throw TestFailure(
          '等待$description超时，当前: ${device.service.state.phase}\n同步日志:\n${logs.describe()}',
        );
      }
      await step();
    }
  }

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

  /// 启动会话并完成首次同步。本机没有可同步的数据时不询问同步方式；
  /// [asksChoice] 表示两端都有数据，经真实首次选择弹窗以默认方式（合并两端）确认。
  Future<void> firstSync(SyncDevice device, {bool asksChoice = false}) async {
    final mark = logs.mark;
    await act(device.start);
    if (asksChoice) {
      await confirmInitialChoice(from: mark);
      return;
    }
    await until('first_sync_completed', from: mark);
    expect(find.byType(AlertDialog), findsNothing);
    expect(logs.count('initial_choice_shown', from: mark), 0);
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
