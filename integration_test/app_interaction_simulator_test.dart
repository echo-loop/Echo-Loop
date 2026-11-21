/// 通用交互模拟器入口与用户同步定向场景。
///
/// 复用同一模拟器核验真实界面、数据库和业务日志，并保留最小 smoke 场景。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/app_interaction_simulator.dart';
import 'helpers/test_main_setup.dart';
import '../test/features/user_sync/support/user_sync_ui_scenario.dart';

void main() {
  setupIntegrationTestBinding();
  registerCommonSetUpAll();
  userSyncUiScenario();
  userSyncUiScenario(hasCloudHistory: true);

  testWidgets('通用交互模拟器可执行点击并采集日志', (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final simulator = AppInteractionSimulator(tester);
    await simulator.launch(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FilledButton(
              key: const ValueKey('simulator-action'),
              onPressed: () {},
              child: const Text('Simulator action'),
            ),
          ),
        ),
      ),
    );

    await simulator.tap(
      find.byKey(const ValueKey('simulator-action')),
      action: 'tap_visible_target',
    );

    expect(
      simulator.logsSinceLaunch.any(
        (entry) =>
            entry.tag == 'IntegrationSimulator' &&
            entry.message == 'event=tap_visible_target',
      ),
      isTrue,
    );
  });
}
