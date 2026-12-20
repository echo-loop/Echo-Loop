import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/screens/bug_report_screen.dart';
import 'package:echo_loop/services/bug_report.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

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
    final progress = <double>[];
    final result = await uploadBugReport(
      api,
      '测试',
      [],
      progress.add,
      storageAdapter: storage,
    );
    expect(progress.last, 1.0);
    expect(
      ZipDecoder().decodeBytes(storage.bytes.toBytes()).findFile('report.txt'),
      isNotNull,
    );
    await confirmBugReport(api, result);
    expect(confirmed, isTrue);
    expect(dir.listSync(), isEmpty);
  });
  test('诊断包保留描述、轮转日志和同名附件，不带临时诊断文件', () async {
    final dir = await Directory.systemTemp.createTemp();
    addTearDown(() => dir.delete(recursive: true));
    final paths = <String>[];
    for (final name in [
      'app.log',
      'app-old.log',
      'asr_crash.marker',
      'a/图片.png',
      'b/图片.png',
    ]) {
      final file = await File('${dir.path}/$name').create(recursive: true);
      await file.writeAsString(name);
      if (name.endsWith('.png')) paths.add(file.path);
    }
    final path = '${dir.path}/out.zip';
    await packBugReport(path, '闪退', paths, dir.path, 'fallback');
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
        'attachments/1-图片.png': 'a/图片.png',
        'attachments/2-图片.png': 'b/图片.png',
      },
    );
    await packBugReport(path, '问题', [], '${dir.path}/missing', 'fallback');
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
  testWidgets('空白描述不可提交，输入问题后可提交', (tester) async {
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
          home: BugReportScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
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
}
