/// 导入素材时自动提取内嵌字幕的集成测试。
///
/// 真实 FFmpeg、真实数据库（内存 SQLite）、真实导入面板与磁盘文件，只替换系统文件
/// 选择器和下载队列。素材由 FFmpeg 现场生成，覆盖：
/// - m4a 多条字幕时选英语轨，视频 mkv 的样式字幕只保留文字；
/// - 同名外部字幕优先；没有字幕轨时正常导入；
/// - 链接导入。
///
/// 另可用真实素材核对：把素材复制为 dev App 容器 tmp 目录下的
/// `embedded_subtitle_fixture.m4a`，并放一份独立提取的
/// `embedded_subtitle_fixture.srt` 作为期望结果；文件不存在时跳过。
///
/// 运行：flutter test integration_test/embedded_subtitle_import_test.dart -d macos --flavor dev
library;

import 'dart:io';
import 'dart:ui' as ui;

import 'package:dio/dio.dart' show CancelToken;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/audio_import/audio_import_provider.dart';
import 'package:echo_loop/features/audio_import/audio_import_service.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/background_file_download_service.dart';
import 'package:echo_loop/services/subtitle_parser.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/widgets/add_audio_dialog.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;

import '../test/helpers/mock_providers.dart';

const _captureKey = ValueKey('embedded-subtitle-capture');

const _englishSrt =
    '1\n00:00:00,500 --> 00:00:01,500\nHello world\n\n'
    '2\n00:00:02,000 --> 00:00:03,000\nGood morning\n';
const _chineseSrt = '1\n00:00:00,500 --> 00:00:01,500\n你好\n';

const _styledAss = '''
[Script Info]
ScriptType: v4.00+

[V4+ Styles]
Format: Name, Fontname, Fontsize, PrimaryColour, SecondaryColour, OutlineColour, BackColour, Bold, Italic, Underline, StrikeOut, ScaleX, ScaleY, Spacing, Angle, BorderStyle, Outline, Shadow, Alignment, MarginL, MarginR, MarginV, Encoding
Style: Default,Arial,20,&H00FFFFFF,&H000000FF,&H00000000,&H00000000,0,0,0,0,100,100,0,0,1,1,0,2,10,10,10,1

[Events]
Format: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text
Dialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,{\\an8\\b1}Styled{\\b0} line
''';

/// 固定返回预设文件的系统文件选择器。
class _FixedFilePicker extends FilePicker {
  _FixedFilePicker(this.paths);

  final List<String> paths;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    @Deprecated(
      'allowCompression is deprecated and has no effect. Use compressionQuality instead.',
    )
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async => FilePickerResult([
    for (final path in paths)
      PlatformFile(
        name: p.basename(path),
        path: path,
        size: File(path).lengthSync(),
      ),
  ]);
}

/// 用普通 HTTP 请求代替系统后台下载队列，避免写入本机下载任务记录。
class _HttpDownloader extends BackgroundFileDownloadService {
  @override
  Future<void> download({
    required Uri uri,
    required String savePath,
    String? displayName,
    String? resourceKey,
    Map<String, String> headers = const <String, String>{},
    CancelToken? cancelToken,
    BackgroundFileDownloadProgress? onProgress,
  }) async {
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(uri)).close();
      await response.pipe(File(savePath).openWrite());
    } finally {
      client.close();
    }
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Directory sources;
  late db.AppDatabase database;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('embedded-subtitle-test-');
    sources = await Directory(p.join(root.path, 'sources')).create();
    appDataDirectoryOverride = await Directory(p.join(root.path, 'app'))
        .create();
    database = db.AppDatabase(
      NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
    );
    AppLogger.instance.clear();
  });

  tearDown(() async {
    await database.close();
    appDataDirectoryOverride = null;
    await root.delete(recursive: true);
  });

  /// 生成 6 秒素材；[subtitles] 为（文件扩展名、内容、语言），按顺序封装为字幕轨。
  Future<String> generateMedia(
    String name,
    List<(String, String, String)> subtitles,
  ) async {
    final isVideo = !name.endsWith('.m4a');
    final subtitlePaths = <String>[];
    for (final (index, (ext, content, _)) in subtitles.indexed) {
      final file = File(p.join(root.path, 'track$index.$ext'));
      await file.writeAsString(content);
      subtitlePaths.add(file.path);
    }
    final output = p.join(sources.path, name);
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      ...['-f', 'lavfi', '-i', 'sine=frequency=440:duration=6'],
      if (isVideo) ...[
        ...['-f', 'lavfi', '-i', 'testsrc2=size=320x240:rate=25:duration=6'],
      ],
      for (final path in subtitlePaths) ...['-i', path],
      ...['-map', '0:a'],
      if (isVideo) ...['-map', '1:v', '-c:v', 'mpeg4'],
      for (var i = 0; i < subtitles.length; i++) ...[
        '-map',
        '${i + (isVideo ? 2 : 1)}:s',
        '-metadata:s:s:$i',
        'language=${subtitles[i].$3}',
      ],
      ...['-c:a', 'aac'],
      if (subtitles.isNotEmpty) ...['-c:s', isVideo ? 'copy' : 'mov_text'],
      // m4a 的默认封装器不接受字幕轨，用 mp4 封装。
      if (!isVideo) ...['-f', 'mp4'],
      output,
    ]);
    expect(
      ReturnCode.isSuccess(await session.getReturnCode()),
      isTrue,
      reason: await session.getOutput(),
    );
    return output;
  }

  List<String> embeddedLogs() => [
    for (final entry in AppLogger.instance.entries)
      if (entry.tag == 'EmbeddedSubtitle') entry.message,
  ];

  Future<List<Sentence>> savedSentences(String itemId) async {
    final srt = await database.audioItemDao.getTranscriptSrt(itemId);
    return srt == null ? const [] : SubtitleParser.parseSubtitleString(srt);
  }

  void expectNoTempFiles() {
    final dir = Directory(p.join(root.path, 'app', 'tmp', 'embedded_subtitle'));
    expect(dir.existsSync() ? dir.listSync() : const [], isEmpty);
  }

  Future<void> pumpDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: dedupeOverrides([
          appDatabaseProvider.overrideWithValue(database),
          analyticsOverride(),
        ]),
        child: RepaintBoundary(
          key: _captureKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.light(),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(body: AddAudioDialog()),
          ),
        ),
      ),
    );
  }

  /// 走完整导入面板：选择文件 → 点「导入」→ 等待完成，返回入库的素材。
  Future<AudioItem> importThroughDialog(
    WidgetTester tester,
    List<String> paths, {
    required bool expectSubtitle,
  }) async {
    FilePicker.platform = _FixedFilePicker(paths);
    await pumpDialog(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(AddAudioDialog)),
    );
    final keepAlive = container.listen(audioLibraryProvider, (_, _) {});
    addTearDown(keepAlive.close);
    final l10n = AppLocalizations.of(
      tester.element(find.byType(AddAudioDialog)),
    )!;

    Future<void> waitFor(Finder finder) async {
      for (var i = 0; i < 300 && finder.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(finder, findsOneWidget);
    }

    await tester.tap(find.byKey(const ValueKey('select-audio-file-button')));
    final hasPairedSubtitle = paths.length > 1;
    final importButton = find.text(
      l10n.importAudioAndSubtitleCount(1, hasPairedSubtitle ? 1 : 0),
    );
    await waitFor(importButton);
    await tester.tap(importButton);
    await waitFor(find.text(l10n.done));
    expect(
      find.textContaining(
        l10n.audioImportedWithSubtitleCount(expectSubtitle ? 1 : 0),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    final item = container.read(audioLibraryProvider).audioItems.single;
    final row = await database.audioItemDao.getById(item.id);
    expect(item.hasTranscript, expectSubtitle);
    expect(
      row?.transcriptSource,
      expectSubtitle ? TranscriptSource.local.index : isNull,
    );
    expectNoTempFiles();
    return item;
  }

  testWidgets('m4a 有多条内嵌字幕：选英语轨入库，日志完整', (tester) async {
    final path = await generateMedia('multi.m4a', [
      ('srt', _chineseSrt, 'chi'),
      ('srt', _englishSrt, 'eng'),
    ]);

    final item = await importThroughDialog(tester, [
      path,
    ], expectSubtitle: true);

    final sentences = await savedSentences(item.id);
    expect(
      [
        for (final s in sentences)
          (s.text, s.startTime.inMilliseconds, s.endTime.inMilliseconds),
      ],
      [('Hello world', 500, 1500), ('Good morning', 2000, 3000)],
    );
    expect(item.sentenceCount, 2);
    final logs = embeddedLogs();
    expect(logs, hasLength(4), reason: logs.join('\n'));
    expect(logs[0], startsWith('条目=${item.id} 开始 文件='));
    expect(logs[1], allOf(contains('字幕轨=2 选中=2'), contains('2:mov_text/eng')));
    expect(logs[2], contains('提取完成'));
    expect(logs[3], startsWith('条目=${item.id} 结束 结果=已入库'));
  });

  testWidgets('mkv 视频的 ASS 样式字幕：只保留文字', (tester) async {
    final path = await generateMedia('styled.mkv', [
      ('ass', _styledAss, 'eng'),
    ]);

    final item = await importThroughDialog(tester, [
      path,
    ], expectSubtitle: true);

    expect(item.isVideo, isTrue);
    final sentence = (await savedSentences(item.id)).single;
    expect(sentence.text, 'Styled line');
    expect(sentence.startTime, const Duration(seconds: 1));
  });

  testWidgets('同时选了同名字幕文件：用字幕文件，不提取内嵌字幕', (tester) async {
    final path = await generateMedia('paired.m4a', [
      ('srt', _englishSrt, 'eng'),
    ]);
    final external = File(p.join(sources.path, 'paired.srt'));
    await external.writeAsString(
      '1\n00:00:01,000 --> 00:00:02,000\nExternal subtitle\n',
    );

    final item = await importThroughDialog(tester, [
      path,
      external.path,
    ], expectSubtitle: true);

    expect((await savedSentences(item.id)).single.text, 'External subtitle');
    expect(embeddedLogs(), ['条目=${item.id} 跳过 原因=已有字幕']);
  });

  testWidgets('没有字幕轨：正常导入为无字幕素材', (tester) async {
    final path = await generateMedia('plain.m4a', const []);

    final item = await importThroughDialog(tester, [
      path,
    ], expectSubtitle: false);

    expect(item.totalDuration, 6);
    expect(await savedSentences(item.id), isEmpty);
    expect(embeddedLogs().last, contains('结束 结果=无可用字幕轨'));
  });

  testWidgets('链接导入：下载后提取内嵌字幕', (tester) async {
    final path = await generateMedia('remote.m4a', [
      ('srt', _englishSrt, 'eng'),
    ]);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.headers.contentType = ContentType('audio', 'mp4');
      if (request.method != 'HEAD') {
        await request.response.addStream(File(path).openRead());
      }
      await request.response.close();
    });
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        analyticsOverride(),
        audioImportServiceProvider.overrideWithValue(
          AudioImportService(backgroundDownloader: _HttpDownloader()),
        ),
      ]),
    );
    addTearDown(container.dispose);
    final keepAlive = container.listen(audioLibraryProvider, (_, _) {});
    addTearDown(keepAlive.close);

    final item = await container
        .read(audioImportControllerProvider.notifier)
        .importFromUrl('http://127.0.0.1:${server.port}/remote.m4a');

    expect(item?.hasTranscript, isTrue);
    expect((await savedSentences(item!.id)).map((s) => s.text), [
      'Hello world',
      'Good morning',
    ]);
    expectNoTempFiles();
    // 后台内容检测会写回素材，等它结束再释放数据库，并确认没有丢掉字幕标记。
    AudioItem latest() =>
        container.read(audioLibraryProvider).audioItems.single;
    for (var i = 0; i < 100 && latest().contentStatus == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(latest().contentStatus, isNotNull);
    expect(latest().hasTranscript, isTrue);
  });

  final realMedia = File(
    p.join(Directory.systemTemp.path, 'embedded_subtitle_fixture.m4a'),
  );
  testWidgets('真实素材：导入结果与独立提取的字幕逐句一致', (tester) async {
    final expected = await SubtitleParser.parseSubtitleStrict(
      p.setExtension(realMedia.path, '.srt'),
    );

    final item = await importThroughDialog(tester, [
      realMedia.path,
    ], expectSubtitle: true);

    final actual = await savedSentences(item.id);
    expect(actual, hasLength(expected.length));
    for (final (index, sentence) in actual.indexed) {
      expect(
        (sentence.text, sentence.startTime, sentence.endTime),
        (
          expected[index].text,
          expected[index].startTime,
          expected[index].endTime,
        ),
        reason: '第 ${index + 1} 句',
      );
    }
    expect(item.sentenceCount, expected.length);
    AppLogger.log(
      'EmbeddedSubtitleTest',
      '真实素材核对通过 句数=${actual.length} 时长=${item.totalDuration}s',
    );

    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(_captureKey),
    );
    final image = await boundary.toImage(pixelRatio: 2);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final screenshot = File(p.setExtension(realMedia.path, '.png'));
    await screenshot.writeAsBytes(data!.buffer.asUint8List());
  }, skip: !realMedia.existsSync());
}
