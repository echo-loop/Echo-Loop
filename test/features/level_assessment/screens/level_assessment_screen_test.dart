import 'dart:async';
import 'dart:io';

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
  late MockClipPlayer player;
  late Directory temp;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    api = FakeQuestionApi();
    player = MockClipPlayer();
    temp = Directory.systemTemp.createTempSync('assessment_screen_');
    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.completed);
    when(() => player.stop()).thenAnswer((_) async {});
  });
  tearDown(() => temp.deleteSync(recursive: true));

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

  Future<void> start(WidgetTester tester, String rating) async {
    await tester.tap(find.text(rating));
    await tester.pump();
    await tester.tap(find.text('开始测评'));
    await tester.pumpAndSettle();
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

  const b1 = '能听懂清晰、语速正常的日常话题';
  const unsure = '我不确定自己的水平';

  testWidgets('答题到足够可信后只询问一次，查看结果时自动保存', (tester) async {
    final container = await open(tester);
    await start(tester, b1);
    var answered = 0;
    while (find.text('已经可以看结果了').evaluate().isEmpty &&
        find.text('你的听力水平').evaluate().isEmpty) {
      await answer(tester, '选项一');
      expect(++answered, lessThanOrEqualTo(12));
    }
    expect(find.text('已经可以看结果了'), findsOneWidget);
    expect(container.read(englishLevelProvider), isNull, reason: '确认前不保存');

    await tester.tap(find.widgetWithText(TextButton, '继续测试'));
    await tester.pumpAndSettle();
    expect(find.text('已经可以看结果了'), findsNothing);
    await tester.tap(find.text('查看结果'));
    await tester.pumpAndSettle();
    expect(find.text('你的听力水平'), findsOneWidget);
    final level = container.read(englishLevelProvider)!;
    expect(level.source, EnglishLevelSource.assessment);
    expect(level.high, EnglishLevel.c1Plus);
    expect(level.assessedAt, isNotNull);

    // 继续答题后不再自动结束或再次询问，直到用户查看结果或满 12 题。
    await tester.tap(find.text('再测几题'));
    await tester.pumpAndSettle();
    while (find.text('你的听力水平').evaluate().isEmpty) {
      expect(find.text('已经可以看结果了'), findsNothing);
      await answer(tester, '选项一');
      answered++;
    }
    expect(answered, 12);
    expect(find.text('再测几题'), findsNothing);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();
    expect(find.byType(LevelAssessmentScreen), findsNothing);
  });

  testWidgets('先听音频才能作答，最多听两遍，不显示等级', (tester) async {
    await open(tester);
    await start(tester, b1);
    expect(find.textContaining('B1'), findsOneWidget, reason: '仅测试题干含编号');
    await tester.tap(find.text('选项一'));
    await tester.pump();
    expect(isEnabled(tester, '下一题'), isFalse);

    final playback = Completer<AudioPlaybackResult>();
    when(() => player.playFile(any())).thenAnswer((_) => playback.future);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    expect(find.text('正在播放…'), findsOneWidget);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    verify(() => player.playFile(any())).called(1);
    playback.complete(AudioPlaybackResult.completed);
    await tester.pump();
    expect(find.text('还可以听 1 遍'), findsOneWidget);

    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.completed);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    expect(find.text('已听完，不能再播放'), findsOneWidget);
    await tester.tap(find.byTooltip('播放音频'));
    verify(() => player.playFile(any())).called(1);
    await tester.tap(find.text('不确定'));
    await tester.pump();
    expect(isEnabled(tester, '下一题'), isTrue);
  });

  testWidgets('播放失败退还次数，仍须先听到音频', (tester) async {
    await open(tester);
    await start(tester, b1);
    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.failed);
    await tester.tap(find.byTooltip('播放音频'));
    await tester.pump();
    expect(find.textContaining('播放失败'), findsOneWidget);
    await tester.tap(find.text('选项一'));
    await tester.pump();
    expect(isEnabled(tester, '下一题'), isFalse);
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

  testWidgets('已足够可信后退出，保存根据目前作答得出的结果', (tester) async {
    final container = await open(tester);
    await start(tester, '只能听懂简单的单词和短句');
    while (find.text('已经可以看结果了').evaluate().isEmpty) {
      await answer(tester, '不确定');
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

  testWidgets('小屏、两倍字号下各步骤不溢出', (tester) async {
    await open(tester, size: const Size(320, 568), textScale: 2);
    await tester.tap(find.text('几乎听不懂英语'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('还是想测一下'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('播放音频'), findsOneWidget);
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
