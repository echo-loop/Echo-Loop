import 'dart:async';

import 'package:echo_loop/services/device_diagnostics_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = DeviceDiagnosticsService.channel;

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Echo Loop',
      packageName: 'app.echoloop',
      version: '1.2.3',
      buildNumber: '45',
      buildSignature: '',
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  testWidgets('格式化原生设备信息与 Dart 环境信息', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          expect(call.method, 'getDeviceInfo');
          return <String, Object?>{
            'manufacturer': 'Apple',
            'model': 'iPhone16,2',
            'systemName': 'iOS',
            'systemVersion': '18.5',
            'supportedAbis': <String>['arm64-v8a', 'armeabi-v7a'],
          };
        });

    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en', 'US'),
        home: Builder(
          builder: (context) {
            capturedContext = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final line = await const DeviceDiagnosticsService().buildLogLine(
      capturedContext,
    );

    expect(line, contains('app=1.2.3+45'));
    expect(line, contains('locale=en-US'));
    expect(line, contains('manufacturer=Apple'));
    expect(line, contains('model=iPhone16,2'));
    expect(line, contains('systemVersion=18.5'));
    expect(line, contains('supportedAbis=arm64-v8a,armeabi-v7a'));
    final header = await const DeviceDiagnosticsService().buildReportHeader(
      capturedContext,
      title: 'Echo Loop 1.2.3+45 · ios',
    );
    expect(header.split('\n').first, 'Echo Loop 1.2.3+45 · ios');
    expect(
      header.split('\n'),
      containsAll(['model=iPhone16,2', 'systemVersion=18.5', 'locale=en-US']),
    );
    expect(header, contains('\ntimezone='));
    expect(header, contains('\nscreen='));
    expect(header, isNot(contains('\napp=')));
  });

  testWidgets('原生通道失败时降级输出 Dart 侧环境信息', (tester) async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          throw PlatformException(code: 'missing', message: 'not available');
        });

    late BuildContext capturedContext;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            capturedContext = context;
            return const SizedBox.shrink();
          },
        ),
      ),
    );

    final line = await const DeviceDiagnosticsService().buildLogLine(
      capturedContext,
    );

    expect(line, contains('app=1.2.3+45'));
    expect(line, contains('nativeError='));
    expect(line, contains('not available'));
    final header = await const DeviceDiagnosticsService().buildReportHeader(
      capturedContext,
      title: 'Echo Loop',
    );
    expect(header, contains('locale='));
    expect(header, contains('nativeError='));
  });

  testWidgets('设备通道超时时仍可生成含版本的报告', (tester) async {
    final pending = Completer<Object?>();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (_) => pending.future);
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final header = const DeviceDiagnosticsService().buildReportHeader(
      tester.element(find.byType(Scaffold)),
      title: 'Echo Loop 1.2.3+45 · macos',
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    expect(await header, 'Echo Loop 1.2.3+45 · macos\nnativeError=timeout');
    pending.complete();
  });
}
