import 'package:echo_loop/services/app_window_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const windowChannel = MethodChannel('window_manager');
  final windowCalls = <MethodCall>[];

  setUp(() {
    windowCalls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, (call) async {
          windowCalls.add(call);
          return null;
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(windowChannel, null);
  });

  test('移动端不调用桌面窗口激活插件', () async {
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      final activator = WindowManagerAppWindowActivator();

      await activator.initialize();
      await activator.activate();
    }
  });

  test('桌面端初始化时设置 400×600 最小窗口尺寸', () async {
    for (final platform in [
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    ]) {
      debugDefaultTargetPlatformOverride = platform;
      windowCalls.clear();
      final activator = WindowManagerAppWindowActivator();

      await activator.initialize();

      final minimumSizeCalls = windowCalls
          .where((call) => call.method == 'setMinimumSize')
          .toList();
      expect(minimumSizeCalls, hasLength(1), reason: platform.name);
      expect(minimumSizeCalls.single.arguments, containsPair('width', 400.0));
      expect(minimumSizeCalls.single.arguments, containsPair('height', 600.0));
    }
  });
}
