/// 听力测评集成测试：真实界面、网络请求、下载、临时文件和音频播放。
///
/// 题目由本机回环地址上的模拟服务提供，不访问真实后端；设置只写入内存，
/// 不改动本机数据。
///
/// 运行：flutter test integration_test/level_assessment_test.dart -d macos --flavor dev
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/guided_lesson/data/guided_lesson_api.dart';
import 'package:echo_loop/features/guided_lesson/data/guided_lesson_store.dart';
import 'package:echo_loop/features/guided_lesson/providers/guided_lesson_providers.dart';
import 'package:echo_loop/features/level_assessment/data/assessment_question_api.dart';
import 'package:echo_loop/features/level_assessment/data/assessment_question_repository.dart';
import 'package:echo_loop/features/level_assessment/data/recent_question_store.dart';
import 'package:echo_loop/features/level_assessment/providers/assessment_providers.dart';
import 'package:echo_loop/features/level_assessment/screens/level_assessment_screen.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/providers/pause_other_playback_provider.dart';
import 'package:echo_loop/services/reliable_http_downloader.dart';
import 'package:echo_loop/widgets/common/playback_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:echo_loop/router/app_router.dart' show AppRoutes;
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/test_app.dart';

/// 音频素材的实际时长。
const _audioDuration = Duration(seconds: 2);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  late _FakeServer server;
  late Directory temp;
  late SharedPreferences preferences;

  setUpAll(() async {
    if (Platform.isMacOS || Platform.isWindows) {
      // 窗口被遮挡时系统会停止出帧。
      await windowManager.ensureInitialized();
      await windowManager.show();
      await windowManager.focus();
      await windowManager.setAlwaysOnTop(true);
    }
  });
  tearDownAll(() async {
    if (Platform.isMacOS || Platform.isWindows) {
      await windowManager.setAlwaysOnTop(false);
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    temp = await Directory.systemTemp.createTemp('level_assessment_it_');
    server = await _FakeServer.start();
  });
  tearDown(() async {
    await server.close();
    if (temp.existsSync()) await temp.delete(recursive: true);
  });

  /// 有界推进帧，直到条件成立。
  Future<void> waitFor(
    WidgetTester tester,
    bool Function() condition,
    String reason,
  ) async {
    final watch = Stopwatch()..start();
    while (!condition()) {
      if (watch.elapsed > const Duration(seconds: 20)) fail('等待超时：$reason');
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> waitForText(WidgetTester tester, String text) =>
      waitFor(tester, () => find.text(text).evaluate().isNotEmpty, text);

  /// 等待弹窗和画面切换动画结束。
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await waitForText(tester, text);
    await settle(tester);
    await tester.ensureVisible(find.text(text).last);
    await tester.tap(find.text(text).last);
    await tester.pump();
  }

  Future<ProviderContainer> open(WidgetTester tester) async {
    final dio = Dio(BaseOptions(baseUrl: server.origin));
    addTearDown(() => dio.close(force: true));
    final router = GoRouter(
      initialLocation: AppRoutes.study,
      routes: [
        GoRoute(
          path: AppRoutes.study,
          builder: (context, _) => Material(
            child: TextButton(
              onPressed: () => context.push(AppRoutes.levelAssessment),
              child: const Text('打开'),
            ),
          ),
        ),
        GoRoute(
          path: AppRoutes.levelAssessment,
          builder: (_, _) => const LevelAssessmentScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      createTestScreen(
        const SizedBox(),
        router: router,
        locale: const Locale('zh'),
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          pauseOtherPlaybackProvider.overrideWithValue(() async {}),
          guidedLessonApiProvider.overrideWithValue(GuidedLessonApi(dio)),
          assessmentQuestionRepositoryFactoryProvider.overrideWithValue(
            (locale) => AssessmentQuestionRepository(
              api: AssessmentQuestionApi(dio),
              recent: RecentQuestionStore(preferences),
              downloader: DioReliableHttpDownloader(dio: dio),
              resolveTempDirectory: () async => temp,
              locale: locale,
              isChinaUser: true,
            ),
          ),
        ],
      ),
    );
    await tapText(tester, '打开');
    await waitForText(tester, '开始前，先自评一下');
    return ProviderScope.containerOf(
      tester.element(find.byType(LevelAssessmentScreen)),
    );
  }

  Future<void> start(WidgetTester tester, String rating) async {
    await tapText(tester, rating);
    await tapText(tester, '下一步');
    await tapText(tester, '开始测评');
    await waitForText(tester, '还可以听 2 遍');
    await settle(tester);
  }

  /// 当前题干中的等级。
  String shownLevel(WidgetTester tester) =>
      tester.widget<Text>(find.textContaining('题目 ')).data!.substring(3, 5);

  /// 听完并作答，返回这道题的等级。
  Future<String> answer(WidgetTester tester, String option) async {
    await waitForText(tester, '还可以听 2 遍');
    await settle(tester);
    await tester.tap(find.byTooltip('播放音频'));
    await tapText(tester, option);
    final level = shownLevel(tester);
    await tapText(tester, '下一题');
    return level;
  }

  String resultLevel(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('level_summary_label')))
      .data!;

  const b1 = '能听懂熟悉话题的主要内容';
  const b2 = '能听懂较复杂的对话和长篇表达';

  testWidgets('从自评到出结果：真实下载并播放，结果保存，退出后清理音频', (tester) async {
    final container = await open(tester);
    await tapText(tester, b1);
    await waitFor(tester, () => server.audioRequests > 0, '选定自评后就开始下载第一题');
    await start(tester, b1);

    // 第一题：检查真实播放的进度与题目显示时机。
    await tester.tap(find.byTooltip('播放音频'));
    final watch = Stopwatch()..start();
    var maxProgress = 0.0;
    await waitFor(tester, () {
      final hasQuestion = find.text('选项一').evaluate().isNotEmpty;
      if (!hasQuestion) {
        final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator).first,
        );
        if (bar.value! > maxProgress) maxProgress = bar.value!;
      }
      return hasQuestion;
    }, '播放完成后显示题目');
    expect(watch.elapsed, greaterThan(_audioDuration * 0.75));
    expect(maxProgress, greaterThan(0.5), reason: '进度随真实播放位置前进');
    await tapText(tester, '选项一');
    final levels = [shownLevel(tester)];
    await tapText(tester, '下一题');

    // B1 对之后：B2 对、C1 对、C1 错、B2 错、B1 对。
    for (final option in ['选项一', '选项一', '没听懂', '没听懂', '选项一']) {
      levels.add(await answer(tester, option));
    }
    await tapText(tester, '查看结果');
    await waitForText(tester, '你的听力水平');
    expect(levels, ['B1', 'B2', 'C1', 'C1', 'B2', 'B1']);
    expect(resultLevel(tester), 'B1～B2');
    final level = container.read(englishLevelProvider)!;
    expect((level.low, level.high), (EnglishLevel.b1, EnglishLevel.b2));
    expect(level.source, EnglishLevelSource.assessment);

    final root = Directory('${temp.path}/level_assessment');
    expect(root.listSync(), isNotEmpty);
    await tapText(tester, '完成');
    await waitFor(tester, () => root.listSync().isEmpty, '退出后删除音频');
  });

  testWidgets('国内线路失败时改用另一条，断网后重试可以继续', (tester) async {
    server.failsChinaAudio = true;
    await open(tester);
    await start(tester, b2);
    // 停止服务前，等当前题和提前加载的题都下载完。
    await waitFor(tester, () => server.audioRequests >= 3, '提前加载下一题');
    await settle(tester);
    server.isDown = true;
    await answer(tester, '选项一');
    await answer(tester, '没听懂');
    await waitFor(
      tester,
      () => find.textContaining('题目加载失败').evaluate().isNotEmpty,
      '显示加载失败',
    );
    server.isDown = false;
    await tapText(tester, '重试');
    await answer(tester, '选项一');
    await tapText(tester, '查看结果');
    await waitForText(tester, '你的听力水平');
    expect(resultLevel(tester), 'B2～C1+');
  });

  testWidgets('错题有讲解时引导精听：播放真实音频片段，走完后回到结果页', (tester) async {
    server.hasLessons = true;
    await open(tester);
    await start(tester, b2);
    for (final option in ['选项一', '没听懂', '选项一']) {
      await answer(tester, option);
    }
    await tapText(tester, '查看结果');
    await waitForText(tester, '精听刚才没听懂的句子');
    expect(find.text('完成'), findsNothing);
    await tapText(tester, '精听刚才没听懂的句子');

    // 高亮期间点击由遮罩层接收，因此按目标所在位置点击。
    Future<void> tapGuided(String hint, Finder target) async {
      await waitFor(
        tester,
        () => find.textContaining(hint).evaluate().isNotEmpty,
        hint,
      );
      await settle(tester);
      await tester.tap(target, warnIfMissed: false);
      await tester.pump();
    }

    await tapGuided('盲听一遍', find.byType(PlaybackCenterButton));
    final watch = Stopwatch()..start();
    await waitFor(
      tester,
      () => find.textContaining('把长句拆开听').evaluate().isNotEmpty,
      '听完整句后引导点意群',
    );
    expect(
      watch.elapsed,
      greaterThan(const Duration(milliseconds: 1100)),
      reason: '整句 1.5 秒，播完才进入下一步',
    );
    await tapGuided('把长句拆开听', find.byKey(const ValueKey('senseGroup')));
    await tapGuided('一段一段听清', find.text('First part,'));
    await tapGuided('最后听懂整句话', find.byKey(const ValueKey('analysis')));
    await tapText(tester, '我听懂了');
    await tapText(tester, '开启听说之旅');
    // 直接回到学习首页，不再停在结果页。
    await waitForText(tester, '打开');
    await settle(tester);
    expect(find.byType(LevelAssessmentScreen), findsNothing);
    expect(preferences.getBool(GuidedLessonStore.completedKey), isTrue);
  });

  testWidgets('播放中切到后台会停止播放并退还次数，回来后可以重听', (tester) async {
    await open(tester);
    await start(tester, b1);
    await tester.tap(find.byTooltip('播放音频'));
    await waitForText(tester, '正在播放…');
    await tester.pump(const Duration(milliseconds: 500));
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await waitForText(tester, '还可以听 2 遍');
    expect(find.text('选项一'), findsNothing);
    await tester.tap(find.byTooltip('播放音频'));
    await waitForText(tester, '选项一');
  });
}

Map<String, Object> _lesson(String questionId) => {
  'questionId': questionId,
  'sentence': {
    'text': 'First part, second part.',
    'startMs': 200,
    'endMs': 1700,
  },
  'translation': '整句翻译',
  'senseGroups': [
    for (final (text, startMs, endMs) in [
      ('First part,', 200, 900),
      ('second part.', 900, 1700),
    ])
      {
        'text': text,
        'startMs': startMs,
        'endMs': endMs,
        'meaning': '意思',
        'note': '用法',
        'example': {'sentence': 'Example.', 'translation': '例句翻译'},
      },
  ],
  'vocabulary': <Object>[],
  'listening': <Object>[],
  'grammar': [
    {'point': '语法点', 'note': '说明'},
  ],
};

/// 提供题目接口和音频的本机服务，正确选项都是第一个。
class _FakeServer {
  _FakeServer._(this._server, this._audio) {
    _server.listen(_handle);
  }

  static Future<_FakeServer> start() async {
    final audio = await rootBundle.load('assets/audio/silence_2s.m4a');
    return _FakeServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      audio.buffer.asUint8List(audio.offsetInBytes, audio.lengthInBytes),
    );
  }

  final HttpServer _server;
  final Uint8List _audio;

  bool isDown = false;
  bool failsChinaAudio = false;
  bool hasLessons = false;

  /// 成功返回的音频次数。
  int audioRequests = 0;
  int _nextId = 0;

  String get origin => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final response = request.response;
    final path = request.uri.path;
    if (isDown) {
      response.statusCode = HttpStatus.serviceUnavailable;
    } else if (path == '/api/v1/level-assessment/questions/next') {
      final level = request.uri.queryParameters['level'];
      final id = '$level-${_nextId++}';
      response.headers.contentType = ContentType.json;
      response.write(
        jsonEncode({
          'question': {
            'id': id,
            'level': level,
            'audioUrl': '$origin/global/$id.m4a',
            'audioUrlChina': '$origin/china/$id.m4a',
            'durationMs': _audioDuration.inMilliseconds,
            'text': '题目 $id',
            'options': ['选项一', '选项二', '选项三'],
            'correctOption': 0,
          },
        }),
      );
    } else if (path.endsWith('/lesson')) {
      response.headers.contentType = ContentType.json;
      if (!hasLessons) response.statusCode = HttpStatus.notFound;
      response.write(
        jsonEncode(
          hasLessons
              ? {'lesson': _lesson(request.uri.pathSegments[4])}
              : {'code': 'lesson_not_available'},
        ),
      );
    } else if (path.startsWith('/china/') && failsChinaAudio) {
      response.statusCode = HttpStatus.notFound;
    } else {
      audioRequests++;
      response.headers.contentType = ContentType('audio', 'mp4');
      response.contentLength = _audio.length;
      response.add(_audio);
    }
    await response.close();
  }
}
