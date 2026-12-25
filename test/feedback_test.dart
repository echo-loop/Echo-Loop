import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:dio/dio.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/feedback_provider.dart';
import 'package:echo_loop/screens/feedback_screen.dart';
import 'package:echo_loop/services/feedback.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Picker extends FilePicker {
  _Picker(this.file);
  final PlatformFile file;
  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([file]);
}

class _Paths extends PathProviderPlatform {
  _Paths(this.root);
  final String root;
  @override
  Future<String?> getTemporaryPath() async => root;
}

class _UploadAdapter implements HttpClientAdapter {
  final bytes = BytesBuilder();
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    expect(options.method, 'PUT');
    expect(options.headers['Authorization'], isNull);
    expect(options.headers['If-None-Match'], '*');
    expect(options.contentType, 'application/zip');
    await requestStream!.forEach(bytes.add);
    expect(
      options.headers['Content-Length'].toString(),
      bytes.length.toString(),
    );
    return ResponseBody.fromString('', 200);
  }

  @override
  void close({bool force = false}) {}
}

class _UrlLauncher extends UrlLauncherPlatform with MockPlatformInterfaceMixin {
  _UrlLauncher({required this.opens});
  final bool opens;
  final launched = <String>[];
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    return opens;
  }
}

void main() {
  test('后台打包后流式上传，校验进度、凭证隔离、回执与清理', () async {
    final dir = await Directory.systemTemp.createTemp();
    final previous = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _Paths(dir.path);
    appDataDirectoryOverride = dir;
    addTearDown(() async {
      PathProviderPlatform.instance = previous;
      appDataDirectoryOverride = null;
      await dir.delete(recursive: true);
    });
    final storage = _UploadAdapter();
    final api = Dio();
    addTearDown(api.close);
    var confirmed = false;
    api.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          final confirm = storage.bytes.isNotEmpty;
          if (confirm) {
            expect(options.data, {
              'id': 'report',
              'size': storage.bytes.length,
            });
            confirmed = true;
          }
          handler.resolve(
            Response(
              requestOptions: options,
              statusCode: 200,
              data: confirm
                  ? <String, dynamic>{'ok': true}
                  : <String, dynamic>{
                      'id': 'report',
                      'uploadUrl': 'https://example.org/upload',
                    },
            ),
          );
        },
      ),
    );
    // 模拟页面进度回调持有只能在主 isolate 使用的对象。
    final port = ReceivePort();
    addTearDown(port.close);
    final progress = <double>[];
    final result = await uploadFeedback(api, '测试', [], (double value) {
      port.sendPort.send(value);
      progress.add(value);
    }, storageAdapter: storage);
    expect(progress.last, 1.0);
    expect(
      ZipDecoder().decodeBytes(storage.bytes.toBytes()).findFile('report.txt'),
      isNotNull,
    );
    await confirmFeedback(api, result);
    expect(confirmed, isTrue);
    expect(dir.listSync(), isEmpty);
  });
  test('诊断包保留描述、轮转日志和同名附件，不带临时诊断文件', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final attachments = <FeedbackAttachment>[];
    for (final name in [
      'app.log',
      'app-old.log',
      'asr_crash.marker',
      'a/786d9ca5.png',
      'b/69723d17.png',
    ]) {
      final file = await File('${dir.path}/$name').create(recursive: true);
      await file.writeAsString(name);
      if (name.endsWith('.png')) {
        attachments.add((path: file.path, name: '图片.png'));
      }
    }
    final path = '${dir.path}/out.zip';
    await packFeedback(path, '闪退', attachments, dir.path, 'fallback');
    final zip = ZipDecoder().decodeBytes(
      await File(path).readAsBytes(),
      verify: true,
    );
    expect(
      {for (final file in zip) file.name: utf8.decode(file.content)},
      {
        'report.txt': '闪退',
        'logs/app.log': 'app.log',
        'logs/app-old.log': 'app-old.log',
        'attachments/1-图片.png': 'a/786d9ca5.png',
        'attachments/2-图片.png': 'b/69723d17.png',
      },
    );
    await packFeedback(path, '问题', [], '${dir.path}/missing', 'fallback');
    expect(
      utf8.decode(
        ZipDecoder()
            .decodeBytes(await File(path).readAsBytes())
            .findFile('logs/app.log')!
            .content,
      ),
      'fallback',
    );
  });
  test('打包失败重试时保留附件显示名和缓存路径', () async {
    final dir = await Directory.systemTemp.createTemp();
    final previous = PathProviderPlatform.instance;
    final file = await File('${dir.path}/786d9ca5.mp4').create();
    // 用普通文件模拟不可写的临时目录，确保在网络请求前失败。
    PathProviderPlatform.instance = _Paths(file.path);
    appDataDirectoryOverride = dir;
    addTearDown(() async {
      PathProviderPlatform.instance = previous;
      appDataDirectoryOverride = null;
      await dir.delete(recursive: true);
    });
    final container = ProviderContainer(
      overrides: [
        supabaseSessionProvider.overrideWith((_) => Stream.value(null)),
        supabaseTokenCoordinatorProvider.overrideWithValue(null),
      ],
    );
    addTearDown(container.dispose);
    final notifier = container.read(feedbackProvider.notifier);
    final attachment = (name: '录屏.mp4', path: file.path);
    final draft = [attachment];
    expect(await notifier.submit('播放失败', draft, Future.value('test')), isFalse);
    draft.clear();
    expect(notifier.files, [attachment]);
    expect(
      await notifier.submit('播放失败', notifier.files, Future.value('test')),
      isFalse,
    );
    expect(notifier.files, [attachment]);
    expect(container.read(feedbackProvider).phase, FeedbackPhase.failed);
  });

  Future<void> openReport(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseSessionProvider.overrideWith((_) => Stream.value(null)),
          isAuthenticatedProvider.overrideWithValue(true),
        ],
        child: const MaterialApp(
          locale: Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: FeedbackScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('附件显示选择器文件名，隐藏缓存名并支持移除', (tester) async {
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/786d9ca5.mp4')..writeAsStringSync('video');
    FilePicker.platform = _Picker(
      PlatformFile(name: '录屏.mp4', path: file.path, size: 5),
    );
    await openReport(tester);
    await tester.runAsync(() => tester.tap(find.text('添加附件')));
    // 等待真实文件大小查询完成后再检查列表。
    for (var i = 0; i < 100 && find.text('录屏.mp4').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(find.text('录屏.mp4'), findsOneWidget);
    expect(find.text('786d9ca5.mp4'), findsNothing);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.text('录屏.mp4'), findsNothing);
  });

  testWidgets('空白描述不可提交，输入问题后可提交', (tester) async {
    await openReport(tester);
    await tester.enterText(find.byType(TextField), '  ');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), '无法播放');
    await tester.pump();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  for (final opens in [true, false]) {
    testWidgets(opens ? '点击邮箱打开邮件应用' : '没有邮件应用时复制邮箱并提示', (tester) async {
      final previous = UrlLauncherPlatform.instance;
      final launcher = _UrlLauncher(opens: opens);
      UrlLauncherPlatform.instance = launcher;
      addTearDown(() => UrlLauncherPlatform.instance = previous);
      final copied = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') copied.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await openReport(tester);
      await tester.tap(find.text('support@echo-loop.top'));
      // toast 在后续帧才插入 Overlay，逐帧推进到显示。
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(launcher.launched, ['mailto:support@echo-loop.top']);
      expect(
        copied,
        opens
            ? isEmpty
            : [
                {'text': 'support@echo-loop.top'},
              ],
      );
      expect(find.text('已复制到剪贴板'), opens ? findsNothing : findsOneWidget);
      // 等待 toast 自动消失，避免遗留定时器。
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
    });
  }
}
