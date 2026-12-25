import 'package:echo_loop/services/window_fullscreen_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const windowManagerChannel = MethodChannel('window_manager');
  const channel = MethodChannel('test/window_fullscreen');

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('macOS setFullscreen 通过平台通道传递目标状态', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          return true;
        });

    final service = WindowFullscreenService(channel: channel);
    final ok = await service.setFullscreen(true);

    expect(ok, isTrue);
    expect(calls.single.method, 'setFullscreen');
    expect(calls.single.arguments, {'fullscreen': true});
    await service.dispose();
  });

  testWidgets('Windows 全屏走窗口插件，按 Esc 退出并发布状态', (tester) async {
    final calls = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      windowManagerChannel,
      (call) async {
        calls.add(call);
        return true;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowManagerChannel,
        null,
      ),
    );
    final controller = WindowManagerFullscreenController();
    final states = <bool>[];
    final subscription = controller.changes.listen(states.add);
    addTearDown(controller.dispose);
    addTearDown(subscription.cancel);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(states, isEmpty);

    expect(await controller.setFullscreen(true), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();

    expect(states, [true, false]);
    expect(
      calls
          .where((call) => call.method == 'setFullScreen')
          .map((call) => (call.arguments as Map)['isFullScreen']),
      [true, false],
    );
  });

  testWidgets('进入全屏尚未完成时退出，窗口最终恢复普通状态', (tester) async {
    final targets = <bool>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      windowManagerChannel,
      (call) async {
        if (call.method == 'setFullScreen') {
          targets.add((call.arguments as Map)['isFullScreen'] as bool);
        }
        return true;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowManagerChannel,
        null,
      ),
    );
    final controller = WindowManagerFullscreenController();
    addTearDown(controller.dispose);

    final entering = controller.setFullscreen(true);
    final exiting = controller.setFullscreen(false);
    await entering;
    await exiting;

    expect(targets, [true, false]);
  });

  testWidgets('窗口插件切换失败时返回失败，不发布全屏状态', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      windowManagerChannel,
      (call) async => throw PlatformException(code: 'failed'),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        windowManagerChannel,
        null,
      ),
    );
    final controller = WindowManagerFullscreenController();
    final states = <bool>[];
    final subscription = controller.changes.listen(states.add);
    addTearDown(controller.dispose);
    addTearDown(subscription.cancel);

    expect(await controller.setFullscreen(true), isFalse);
    expect(states, isEmpty);
  });

  test('原生窗口完成切换后向页面发布真实全屏状态', () async {
    final service = WindowFullscreenService(channel: channel);
    final changed = service.changes.first;

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('fullscreenChanged', true),
          ),
          (_) {},
        );

    expect(await changed, isTrue);
    await service.dispose();
  });
}
