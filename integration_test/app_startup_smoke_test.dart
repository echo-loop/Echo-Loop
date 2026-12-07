/// 在真实 App 壳中验证启动流程能创建学习页路由。
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers/app_interaction_simulator.dart';
import 'helpers/test_main_setup.dart';
import 'helpers/test_notifiers.dart';

void main() {
  setupIntegrationTestBinding();
  registerCommonSetUpAll();

  testWidgets('EchoLoop 启动后创建学习页路由', (tester) async {
    tester.view.physicalSize = const Size(500, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final simulator = AppInteractionSimulator(tester);
    await simulator.launch(createTestAppWithAudio());

    expect(
      simulator.logsSinceLaunch.any(
        (entry) =>
            entry.tag == 'Navigation' &&
            entry.message == 'router_created currentUri=/study',
      ),
      isTrue,
    );
  });
}
