import 'package:echo_loop/providers/push_provider.dart';
import 'package:echo_loop/services/google_play_services_availability.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('top.echo-loop/google_services');
  // 介于 SDK 默认最低版本与登录要求之间的旧版 Play services。
  const installedVersion = 200000000;
  const sdkDefaultMinVersion = 12451000;
  final calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final minVersion =
              (call.arguments as Map)['minVersion'] as int? ??
              sdkDefaultMinVersion;
          final isAvailable = installedVersion >= minVersion;
          return {
            'available': isAvailable,
            'status': isAvailable
                ? 'SUCCESS'
                : 'SERVICE_VERSION_UPDATE_REQUIRED',
            'installedVersion': installedVersion,
            'minVersion': minVersion,
          };
        });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('按调用方要求的最低版本判断，未指定时用 SDK 默认值', () async {
    expect(await isGooglePlayServicesAvailable(), isTrue);
    expect(await isGooglePlayServicesAvailable(minVersion: 230815045), isFalse);
    expect(calls.map((call) => call.method).toSet(), {
      'isGooglePlayServicesAvailable',
    });
  });

  test('推送不受登录版本要求影响，旧版 Play services 仍可注册 FCM', () async {
    expect(await checkFcmAvailable(), isTrue);
    expect(calls.single.arguments, {'minVersion': null});
  });

  test('Android 检测异常时按不可用处理', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'unavailable');
        });

    expect(await isGooglePlayServicesAvailable(), isFalse);
    expect(await checkFcmAvailable(), isFalse);
  });

  test('iOS 不检测 Play services，且不影响推送', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;

    expect(await isGooglePlayServicesAvailable(), isFalse);
    expect(await checkFcmAvailable(), isTrue);
    expect(calls, isEmpty);
  });
}
