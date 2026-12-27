import 'dart:async';
import 'dart:io';

import 'package:echo_loop/analytics/analytics_providers.dart';
import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/level_assessment/data/assessment_question_repository.dart';
import 'package:echo_loop/features/level_assessment/data/recent_question_store.dart';
import 'package:echo_loop/features/level_assessment/providers/assessment_providers.dart';
import 'package:echo_loop/features/level_assessment/screens/level_assessment_screen.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/providers/pause_other_playback_provider.dart';
import 'package:echo_loop/providers/short_audio_player_provider.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/test_app.dart';
import '../helpers.dart';

void main() {
  late SharedPreferences preferences;
  late FakeQuestionApi api;
  late RecordingAnalytics analytics;
  late MockClipPlayer player;
  late StreamController<Duration> positions;
  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    api = FakeQuestionApi();
    analytics = RecordingAnalytics();
    player = MockClipPlayer();
    temp = Directory.systemTemp.createTempSync('assessment_screen_');
    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.completed);
    when(() => player.stop()).thenAnswer((_) async {});
    positions = StreamController.broadcast();
    when(() => player.positionStream).thenAnswer((_) => positions.stream);
  });
  tearDown(() async {
    await positions.close();
    temp.deleteSync(recursive: true);
  });

  Future<ProviderContainer> open(
    WidgetTester tester, {
    Locale locale = const Locale('zh'),
    Size size = const Size(390, 1400),
    double textScale = 1,
  }) async {
    tester.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      createTestApp(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const LevelAssessmentScreen(),
              ),
            ),
            child: const Text('打开'),
          ),
        ),
        locale: locale,
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          shortAudioPlayerProvider.overrideWithValue(player),
          analyticsServiceProvider.overrideWithValue(analytics),
          pauseOtherPlaybackProvider.overrideWithValue(() async {}),
          assessmentQuestionRepositoryFactoryProvider.overrideWithValue(
            (locale) => _InMemoryRepository(api, preferences, temp, locale),
          ),
        ],
      ),
    );
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(LevelAssessmentScreen)),
    );
  }

  /// 在题型说明中确认开始。
  Future<void> confirmIntro(WidgetTester tester) async {
    expect(find.text('测评怎么做'), findsOneWidget);
    await tester.tap(find.text('开始测评'));
    await tester.pumpAndSettle();
  }

  Future<void> start(WidgetTester tester, String rating) async {
    await tester.tap(find.text(rating));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await confirmIntro(tester);
  }

  Future<void> answer(WidgetTester tester, String option) async {
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(option));
    await tester.pump();
    await tester.tap(find.text('下一题'));
    await tester.pumpAndSettle();
  }

  bool isEnabled(WidgetTester tester, String label) => tester
      .widget<FilledButton>(find.widgetWithText(FilledButton, label))
      .enabled;

  const b1 = '能听懂熟悉话题的主要内容';
  const unsure = '我不确定自己的水平';

  const b2 = '能听懂较复杂的对话和长篇表达';
  const offer = '已经可以看结果了';
  const resultTitle = '你的听力水平';

  String resultLevel(WidgetTester tester) => tester
      .widget<Text>(find.byKey(const ValueKey('level_summary_label')))
      .data!;

  Future<void> keepGoing(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(TextButton, '继续测试'));
    await tester.pumpAndSettle();
  }

  Future<void> viewOfferedResult(WidgetTester tester) async {
    await tester.tap(find.widgetWithText(FilledButton, '查看结果'));
    await tester.pumpAndSettle();
    expect(find.text(resultTitle), findsOneWidget);
  }

  testWidgets('首次确认后只询问一次；一直答对得到 C1+，满 10 题自动结束', (tester) async {
    final container = await open(tester);
    await start(tester, b1);
    var answered = 0;
    while (find.text(offer).evaluate().isEmpty) {
      await answer(tester, '选项一');
      expect(++answered, lessThanOrEqualTo(4));
    }
    expect(answered, 4, reason: 'B1、B2、C1、C1');
    expect(container.read(englishLevelProvider), isNull, reason: '确认前不保存');

    await keepGoing(tester);
    expect(find.text(offer), findsNothing);
    await tester.tap(find.text('查看结果'));
    await tester.pumpAndSettle();
    expect(resultLevel(tester), 'C1+', reason: '最高档不显示范围');
    final level = container.read(englishLevelProvider)!;
    expect(level.source, EnglishLevelSource.assessment);
    expect(level.low, EnglishLevel.c1Plus);
    expect(level.high, EnglishLevel.c1Plus);
    expect(level.assessedAt, isNotNull);

    await tester.tap(find.text('再测几题'));
    await tester.pumpAndSettle();
    while (find.text(resultTitle).evaluate().isEmpty) {
      expect(find.text(offer), findsNothing);
      await answer(tester, '选项一');
      answered++;
    }
    expect(answered, 10);
    expect(find.text('再测几题'), findsNothing);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelAssessmentScreen), findsNothing);
  });

  testWidgets('上一级还不能排除时显示范围，多次答错后只显示一级', (tester) async {
    final container = await open(tester);
    await start(tester, b2);
    for (final option in ['选项一', '没听懂', '选项一']) {
      expect(find.text(offer), findsNothing);
      await answer(tester, option);
    }
    await viewOfferedResult(tester);
    expect(resultLevel(tester), 'B2～C1+', reason: 'C1 只答过一题');
    expect(find.text('再测几题会更准。'), findsOneWidget);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.b2);
    expect(container.read(englishLevelProvider)?.high, EnglishLevel.c1Plus);

    await tester.tap(find.text('再测几题'));
    await tester.pumpAndSettle();
    // C1 错、B2 错（2/3，留在 B2）、B2 对、C1 错、B2 对、C1 错、B2 对。
    for (final option in ['没听懂', '没听懂', '选项一', '没听懂', '选项一', '没听懂', '选项一']) {
      expect(find.text(resultTitle), findsNothing);
      await answer(tester, option);
    }
    expect(find.text(resultTitle), findsOneWidget);
    expect(resultLevel(tester), 'B2');
    expect(find.text('再测几题会更准。'), findsNothing);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.b2);
    expect(container.read(englishLevelProvider)?.high, EnglishLevel.b2);
  });

  testWidgets('确认后继续答错，按最新作答下调水平', (tester) async {
    final container = await open(tester);
    await start(tester, b2);
    for (final option in ['选项一', '没听懂', '选项一']) {
      await answer(tester, option);
    }
    await keepGoing(tester);
    // C1 错，B2 连错两道，B2 降到 2/4。
    for (var i = 0; i < 3; i++) {
      await answer(tester, '没听懂');
    }
    await tester.tap(find.text('查看结果'));
    await tester.pumpAndSettle();
    expect(resultLevel(tester), 'B1～B2');
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.b1);
    expect(container.read(englishLevelProvider)?.high, EnglishLevel.b2);
  });

  testWidgets('B1 达标、B2 对一半时显示并保存 B1～B2，附两级说明', (tester) async {
    final container = await open(tester);
    await start(tester, b1);
    // B1、B2、C1 对，C1、B2 错，B1 对。
    for (final option in ['选项一', '选项一', '选项一', '没听懂', '没听懂', '选项一']) {
      expect(find.text(offer), findsNothing);
      await answer(tester, option);
    }
    await viewOfferedResult(tester);
    expect(resultLevel(tester), 'B1～B2');
    expect(find.text(b1), findsOneWidget);
    expect(find.text(b2), findsOneWidget);
    final level = container.read(englishLevelProvider)!;
    expect((level.low, level.high), (EnglishLevel.b1, EnglishLevel.b2));
  });

  testWidgets('A1 连错两道得到 Pre-A1，仍可继续测试', (tester) async {
    final container = await open(tester);
    await start(tester, '只能听懂简单的单词和短句');
    await answer(tester, '没听懂');
    expect(find.text(offer), findsNothing);
    await answer(tester, '没听懂');
    await viewOfferedResult(tester);
    expect(resultLevel(tester), 'Pre-A1');
    expect(find.text('再测几题'), findsOneWidget);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.preA1);
  });

  testWidgets('完整听完一遍后才显示题干和选项，最多听两遍，不显示等级', (tester) async {
    await open(tester);
    await start(tester, b1);
    expect(find.text('题目 B1-0'), findsNothing);
    expect(find.text('选项一'), findsNothing);
    expect(find.text('下一题'), findsNothing);
    expect(find.text('听完一遍后显示题目'), findsOneWidget);

    var playback = Completer<AudioPlaybackResult>();
    when(() => player.playFile(any())).thenAnswer((_) => playback.future);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    expect(find.text('正在播放…'), findsOneWidget);
    expect(find.text('题目 B1-0'), findsNothing, reason: '第一遍播放中不显示');
    expect(find.text('选项一'), findsNothing);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    verify(() => player.playFile(any())).called(1);
    playback.complete(AudioPlaybackResult.completed);
    await tester.pumpAndSettle();
    expect(find.text('还可以听 1 遍'), findsOneWidget);
    expect(find.text('听完一遍后显示题目'), findsNothing);
    expect(find.textContaining('B1'), findsOneWidget, reason: '仅测试题干含编号');
    expect(find.text('选项一'), findsOneWidget);
    expect(isEnabled(tester, '下一题'), isFalse);

    playback = Completer<AudioPlaybackResult>();
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    await tester.tap(find.text('没听懂'));
    await tester.pump();
    expect(isEnabled(tester, '下一题'), isTrue, reason: '第二遍播放中可以作答');
    playback.complete(AudioPlaybackResult.completed);
    await tester.pumpAndSettle();
    expect(find.text('已听完，不能再播放'), findsOneWidget);
    expect(isEnabled(tester, '下一题'), isTrue);
    await tester.tap(find.byTooltip('播放音频'));
    verify(() => player.playFile(any())).called(1);
  });

  testWidgets('显示音频时长和播放进度，再次播放时从头开始', (tester) async {
    double progress() => tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value!;
    await open(tester);
    await start(tester, b1);
    expect(find.text('00:12'), findsOneWidget, reason: '播放前就能看到时长');
    expect(progress(), 0);

    var playback = Completer<AudioPlaybackResult>();
    when(() => player.playFile(any())).thenAnswer((_) => playback.future);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    positions.add(const Duration(seconds: 3));
    await tester.pump();
    await tester.pump();
    expect(find.text('00:03'), findsOneWidget);
    expect(progress(), 0.25);
    positions.add(const Duration(seconds: 13));
    await tester.pump();
    await tester.pump();
    expect(progress(), 1, reason: '位置略超过时长时不越界');

    playback.complete(AudioPlaybackResult.completed);
    await tester.pumpAndSettle();
    expect(progress(), 0);
    playback = Completer<AudioPlaybackResult>();
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    expect(progress(), 0);
    playback.complete(AudioPlaybackResult.completed);
    await tester.pumpAndSettle();
  });

  testWidgets('选定自评后提前加载第一题，不重复加载，开始后直接使用', (tester) async {
    List<String> requested() => [
      for (final request in api.requests) request.level.apiValue,
    ];
    await open(tester);
    expect(requested(), isEmpty);
    for (final (rating, expected) in [
      (b1, ['B1']),
      (b2, ['B1', 'B2']),
      (b1, ['B1', 'B2']),
    ]) {
      await tester.tap(find.text(rating));
      await tester.pumpAndSettle();
      expect(requested(), expected);
    }
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await confirmIntro(tester);
    expect(find.byTooltip('播放音频'), findsOneWidget);
    expect(requested(), ['B1', 'B2', 'A2'], reason: '只补充答错时的下一题');
  });

  testWidgets('提前加载失败不提示，开始时重新获取', (tester) async {
    api.isOffline = true;
    await open(tester);
    await tester.tap(find.text(b1));
    await tester.pumpAndSettle();
    expect(find.textContaining('题目加载失败'), findsNothing);
    api.isOffline = false;
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await confirmIntro(tester);
    expect(find.byTooltip('播放音频'), findsOneWidget);
  });

  testWidgets('第一遍被中断时退还次数，仍不显示题目', (tester) async {
    await open(tester);
    await start(tester, b1);
    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.cancelled);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pumpAndSettle();
    expect(find.text('还可以听 2 遍'), findsOneWidget);
    expect(find.text('选项一'), findsNothing);
  });

  testWidgets('题型说明中选择返回后留在自评页，可以重新开始', (tester) async {
    await open(tester);
    await tester.tap(find.text(b1));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    expect(find.text('题目示例'), findsOneWidget);
    // 示例与正式题目一样，每行一个选项。
    final optionTops = [
      for (final option in ['走路', '坐公交', '开车', '没听懂'])
        tester.getTopLeft(find.text(option)).dy,
    ];
    expect(optionTops.toSet(), hasLength(4));
    await tester.tap(find.text('返回'));
    await tester.pumpAndSettle();
    expect(find.text('开始前，先自评一下'), findsOneWidget);
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await confirmIntro(tester);
    expect(find.byTooltip('播放音频'), findsOneWidget);
  });

  testWidgets('播放失败退还次数，仍须先听到音频', (tester) async {
    await open(tester);
    await start(tester, b1);
    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.failed);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    expect(find.textContaining('播放失败'), findsOneWidget);
    expect(find.text('选项一'), findsNothing);
    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.completed);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    expect(find.text('还可以听 1 遍'), findsOneWidget);
  });

  testWidgets('题目加载失败可以重试', (tester) async {
    api.isOffline = true;
    await open(tester);
    await start(tester, b1);
    expect(find.textContaining('题目加载失败'), findsOneWidget);
    api.isOffline = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放音频'), findsOneWidget);
  });

  testWidgets('选择几乎听不懂时可直接采用，也可以改为测试', (tester) async {
    final container = await open(tester);
    await tester.tap(find.text('几乎听不懂英语'));
    await tester.pump();
    await tester.tap(find.text('就用这个水平'));
    await tester.pumpAndSettle();
    final level = container.read(englishLevelProvider)!;
    expect(level.low, EnglishLevel.preA1);
    expect(level.source, EnglishLevelSource.selfAssessment);
    expect(level.assessedAt, isNull);
    await tester.tap(find.text('还是想测一下'));
    await tester.pumpAndSettle();
    await confirmIntro(tester);
    expect(find.byTooltip('播放音频'), findsOneWidget);
  });

  Future<void> exit(WidgetTester tester) async {
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(find.text('退出测评？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '退出'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(LevelAssessmentScreen), findsNothing);
  }

  Future<void> drainToast(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  }

  testWidgets('未完成退出时暂用自评，但不覆盖已有的手动设置', (tester) async {
    final container = await open(tester);
    await start(tester, b1);
    await exit(tester);
    expect(find.text('测评未完成，暂用你的自评水平'), findsOneWidget);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.b1);
    await drainToast(tester);

    container
        .read(englishLevelProvider.notifier)
        .setManually(EnglishLevel.c1Plus);
    await tester.tap(find.text('打开'));
    await tester.pumpAndSettle();
    await start(tester, b1);
    await exit(tester);
    expect(find.text('测评未完成，英语水平保持不变'), findsOneWidget);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.c1Plus);
    await drainToast(tester);
  });

  testWidgets('自评不确定且未完成时不设置水平；取消退出可继续', (tester) async {
    final container = await open(tester);
    await start(tester, unsure);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续测试'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放音频'), findsOneWidget);
    await exit(tester);
    expect(find.text('测评未完成，尚未得出英语水平'), findsOneWidget);
    expect(container.read(englishLevelProvider), isNull);
    await drainToast(tester);
  });

  testWidgets('水平确认后退出，保存根据目前作答得出的结果', (tester) async {
    final container = await open(tester);
    await start(tester, '只能听懂简单的单词和短句');
    while (find.text(offer).evaluate().isEmpty) {
      await answer(tester, '没听懂');
    }
    await tester.tap(find.widgetWithText(TextButton, '继续测试'));
    await tester.pumpAndSettle();
    await exit(tester);
    expect(find.text('测评结果已保存'), findsOneWidget);
    expect(
      container.read(englishLevelProvider)?.source,
      EnglishLevelSource.assessment,
    );
    await drainToast(tester);
  });

  /// 播放保持进行，直到停止播放时按真实播放器的行为返回“已取消”。
  void holdPlayback() {
    var playback = Completer<AudioPlaybackResult>();
    when(() => player.playFile(any())).thenAnswer((_) {
      playback = Completer<AudioPlaybackResult>();
      return playback.future;
    });
    when(() => player.stop()).thenAnswer((_) async {
      if (!playback.isCompleted) {
        playback.complete(AudioPlaybackResult.cancelled);
      }
    });
  }

  void goToBackground(WidgetTester tester) {
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    addTearDown(() {
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    });
  }

  testWidgets('第一遍播放中切到后台，停止播放并退还次数', (tester) async {
    await open(tester);
    await start(tester, b1);
    holdPlayback();
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    goToBackground(tester);
    await tester.pump();
    await tester.pump();
    verify(() => player.stop()).called(1);
    expect(find.text('还可以听 2 遍'), findsOneWidget);
    expect(find.text('选项一'), findsNothing);
  });

  testWidgets('第二遍播放中切到后台，保留已选答案并退还次数', (tester) async {
    await open(tester);
    await start(tester, b1);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pumpAndSettle();
    holdPlayback();
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    await tester.tap(find.text('选项二'));
    await tester.pump();
    goToBackground(tester);
    await tester.pump();
    await tester.pump();
    expect(find.text('还可以听 1 遍'), findsOneWidget);
    expect(isEnabled(tester, '下一题'), isTrue);
  });

  testWidgets('第二遍播放中直接进入下一题，停止播放且不影响新题', (tester) async {
    await open(tester);
    await start(tester, b1);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pumpAndSettle();
    holdPlayback();
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    await tester.tap(find.text('选项一'));
    await tester.pump();
    await tester.tap(find.text('下一题'));
    await tester.pumpAndSettle();
    verify(() => player.stop()).called(1);
    expect(find.text('还可以听 2 遍'), findsOneWidget);
    expect(find.text('听完一遍后显示题目'), findsOneWidget);
  });

  testWidgets('连点“下一步”只弹一次说明，连点“下一题”只计一次作答', (tester) async {
    await open(tester);
    await tester.tap(find.text(b2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('下一步'));
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await confirmIntro(tester);
    expect(find.text('测评怎么做'), findsNothing);

    await tester.tap(find.byTooltip('播放音频'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('选项一'));
    await tester.pump();
    await tester.tap(find.text('下一题'));
    await tester.tap(find.text('下一题'));
    await tester.pumpAndSettle();
    // 若重复计分，B2 会变成 2 题达标，答错 C1 后就会提前询问看结果。
    await answer(tester, '没听懂');
    expect(find.text(offer), findsNothing);
    await answer(tester, '选项一');
    expect(find.text(offer), findsOneWidget);
  });

  testWidgets('中途断网可以重试，之前的作答仍然有效', (tester) async {
    await open(tester);
    await start(tester, b2);
    api.isOffline = true;
    await answer(tester, '选项一');
    // 第二题已提前加载，断网后仍可作答。
    await answer(tester, '没听懂');
    expect(find.textContaining('题目加载失败'), findsOneWidget);
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    expect(find.textContaining('题目加载失败'), findsOneWidget);
    api.isOffline = false;
    await tester.tap(find.text('重试'));
    await tester.pumpAndSettle();
    await answer(tester, '选项一');
    await viewOfferedResult(tester);
    expect(resultLevel(tester), 'B2～C1+');
  });

  testWidgets('加载失败后重试，很快加载成功时画面切换不出错', (tester) async {
    await open(tester);
    api.isOffline = true;
    await start(tester, b1);
    expect(find.textContaining('题目加载失败'), findsOneWidget);

    // “加载中”只显示一帧，此时失败提示仍在淡出。
    api
      ..isOffline = false
      ..gate = Completer<void>();
    await tester.tap(find.text('重试'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    api.gate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(find.text('听完一遍后显示题目'), findsOneWidget);
  });

  testWidgets('题目加载途中退出，之后返回的结果不再处理', (tester) async {
    final container = await open(tester);
    final gate = api.gate = Completer<void>();
    await tester.tap(find.text(b1));
    await tester.pump();
    await tester.tap(find.text('下一步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开始测评'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.widgetWithText(FilledButton, '退出'));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.byType(LevelAssessmentScreen), findsNothing);
    gate.complete();
    await drainToast(tester);
    expect(tester.takeException(), isNull);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.b1);
  });

  testWidgets('看过结果后继续但没有再作答就退出，不重复保存', (tester) async {
    final container = await open(tester);
    await start(tester, b2);
    for (final option in ['选项一', '没听懂', '选项一']) {
      await answer(tester, option);
    }
    await viewOfferedResult(tester);
    final saved = container.read(englishLevelProvider);
    await tester.tap(find.text('再测几题'));
    await tester.pumpAndSettle();
    await exit(tester);
    expect(find.text('测评结果已保存'), findsOneWidget);
    expect(container.read(englishLevelProvider), same(saved));
    await drainToast(tester);
  });

  testWidgets('播放中查看结果会停止播放', (tester) async {
    await open(tester);
    await start(tester, b2);
    for (final option in ['选项一', '没听懂', '选项一']) {
      await answer(tester, option);
    }
    await keepGoing(tester);
    holdPlayback();
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    await tester.tap(find.text('查看结果'));
    await tester.pumpAndSettle();
    verify(() => player.stop()).called(1);
    expect(find.text(resultTitle), findsOneWidget);
  });

  testWidgets('系统要求减少动画时，播放中没有持续动画', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await open(tester);
    await start(tester, b1);
    holdPlayback();
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pumpAndSettle();
    expect(find.text('正在播放…'), findsOneWidget);
  });

  testWidgets('只上报一次开始和一次结束，结束时包含全部作答与最终水平', (tester) async {
    await open(tester);
    await start(tester, b2);
    await answer(tester, '选项一');
    await answer(tester, '没听懂');
    await answer(tester, '选项一');
    await viewOfferedResult(tester);
    await tester.tap(find.text('再测几题'));
    await tester.pumpAndSettle();
    await answer(tester, '没听懂');
    await tester.tap(find.text('查看结果'));
    await tester.pumpAndSettle();
    expect(resultLevel(tester), 'B2');
    final (startName, startParams) = analytics.events.single;
    expect(startName, 'level_assessment_started');
    expect(startParams, {'source': 'user', 'self_rating': 'b2'});

    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(analytics.events, hasLength(2));
    final (name, params) = analytics.events.last;
    expect(name, 'level_assessment_finished');
    final answers = params.remove('answers')! as List<Map<String, Object>>;
    expect(params, {
      'source': 'user',
      'self_rating': 'b2',
      'result': 'completed',
      'level_low': 'b2',
      'level_high': 'b2',
      'answered_count': 4,
    });
    expect(
      answers.map((answer) => (answer['question_level'], answer['is_correct'])),
      [('B2', true), ('C1', false), ('B2', true), ('C1', false)],
    );
    expect(answers[1], {
      'question_id': isA<String>(),
      'question_level': 'C1',
      'selected_option': 'unsure',
      'is_correct': false,
      'play_count': 1,
      'elapsed_seconds': isA<int>(),
    });
  });

  testWidgets('未得出水平就退出时，结束事件标为放弃', (tester) async {
    await open(tester);
    await start(tester, unsure);
    await answer(tester, '选项一');
    await exit(tester);
    await drainToast(tester);
    expect(analytics.events, hasLength(2));
    final params = analytics.events.last.$2;
    expect(params['result'], 'abandoned');
    expect(params['answered_count'], 1);
    expect(params.containsKey('level_low'), isFalse);
  });

  testWidgets('没有开始答题就离开时，不上报', (tester) async {
    await open(tester);
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();
    expect(analytics.events, isEmpty);
  });

  testWidgets('小屏、两倍字号下各步骤不溢出', (tester) async {
    await open(tester, size: const Size(320, 568), textScale: 2);
    await tester.tap(find.text('几乎听不懂英语'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('还是想测一下'));
    await tester.pumpAndSettle();
    await confirmIntro(tester);
    expect(find.byTooltip('播放音频'), findsOneWidget);
    while (find.text(offer).evaluate().isEmpty) {
      await tester.tap(find.byTooltip('播放音频'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('没听懂'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('没听懂'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('没听懂'));
      await tester.pump();
      await tester.tap(find.text('下一题'));
      await tester.pumpAndSettle();
    }
    await viewOfferedResult(tester);
    expect(tester.takeException(), isNull);
  });
}

/// 不访问文件系统的取题仓库，避免 widget 测试的模拟时钟等待真实 IO。
class _InMemoryRepository extends AssessmentQuestionRepository {
  _InMemoryRepository(
    FakeQuestionApi api,
    SharedPreferences preferences,
    Directory temp,
    String locale,
  ) : super(
        api: api,
        recent: RecentQuestionStore(preferences),
        downloader: FakeDownloader(),
        resolveTempDirectory: () async => temp,
        locale: locale,
        isChinaUser: false,
        createSessionDirectory: (_) async => temp,
      );
}
