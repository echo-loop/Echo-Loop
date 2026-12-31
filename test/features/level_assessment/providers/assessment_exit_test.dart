import 'dart:async';
import 'dart:io';

import 'package:echo_loop/analytics/analytics_providers.dart';
import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/guided_lesson/providers/guided_lesson_providers.dart';
import 'package:echo_loop/features/level_assessment/data/assessment_question_repository.dart';
import 'package:echo_loop/features/level_assessment/data/recent_question_store.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_engine.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_state.dart';
import 'package:echo_loop/features/level_assessment/providers/assessment_controller.dart';
import 'package:echo_loop/features/level_assessment/providers/assessment_providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/providers/pause_other_playback_provider.dart';
import 'package:echo_loop/providers/short_audio_player_provider.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../guided_lesson/helpers.dart';
import '../helpers.dart';

/// 中途退出的边界：任何时机退出，只有得出过可查看的结果才保存。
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
    temp = Directory.systemTemp.createTempSync('assessment_exit_');
    when(() => player.playFile(any()))
        .thenAnswer((_) async => AudioPlaybackResult.completed);
    when(() => player.stop()).thenAnswer((_) async {});
  });
  // 只删除本次创建的目录；仓库异步清理的子目录可能已经不在。
  tearDown(() async {
    await pumpEventQueue();
    if (temp.existsSync()) temp.deleteSync(recursive: true);
  });

  ProviderContainer createContainer() {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        analyticsServiceProvider.overrideWithValue(RecordingAnalytics()),
        shortAudioPlayerProvider.overrideWithValue(player),
        pauseOtherPlaybackProvider.overrideWithValue(() async {}),
        guidedLessonApiProvider.overrideWithValue(FakeLessonApi()),
        assessmentQuestionRepositoryFactoryProvider.overrideWithValue(
          (locale) => AssessmentQuestionRepository(
            api: api,
            recent: RecentQuestionStore(preferences),
            downloader: FakeDownloader(),
            resolveTempDirectory: () async => temp,
            locale: locale,
            isChinaUser: false,
            // 仓库结束时会删除这个目录，每次测评必须单独建一个子目录。
            createSessionDirectory: (root) => root.createTemp('session_'),
          ),
        ),
      ],
    );
    container.listen(assessmentControllerProvider, (_, _) {});
    return container;
  }

  AssessmentController controllerOf(ProviderContainer container) =>
      container.read(assessmentControllerProvider.notifier);

  Future<void> start(ProviderContainer container, EnglishLevel? rating) =>
      controllerOf(
        container,
      ).start(selfRating: rating, locale: 'zh', source: AssessmentSource.user);

  Future<void> answer(ProviderContainer container, bool isCorrect) async {
    final controller = controllerOf(container);
    await controller.play();
    controller.selectOption(isCorrect ? 0 : AnsweringState.unsureOption);
    await controller.submit();
  }

  test('穷举每种自评与退出前的作答：没有得出结果就不保存任何水平', () async {
    var checked = 0;
    for (final rating in [null, ...EnglishLevel.values]) {
      for (var count = 0; count < AssessmentEngine.maxQuestions; count++) {
        for (var bits = 0; bits < 1 << count; bits++) {
          await preferences.clear();
          final container = createContainer();
          await start(container, rating);
          // 独立的算法实例给出期望值。
          final expected = AssessmentEngine(selfRating: rating);
          var isConfirmed = false;
          for (var i = 0; i < count; i++) {
            final state =
                container.read(assessmentControllerProvider) as AnsweringState;
            final isCorrect = bits & (1 << i) != 0;
            expected.recordAnswer(state.question!.level, isCorrect: isCorrect);
            isConfirmed = isConfirmed || expected.isLevelConfirmed;
            await answer(container, isCorrect);
          }

          final outcome = controllerOf(container).exit();

          final saved = container.read(englishLevelProvider);
          final reason = '自评=$rating 题数=$count 作答=$bits';
          if (isConfirmed) {
            expect(outcome, AssessmentExit.resultSaved, reason: reason);
            expect(saved?.low, expected.level, reason: reason);
            expect(saved?.high, expected.upperLevel, reason: reason);
            expect(saved?.source, EnglishLevelSource.assessment);
          } else {
            expect(outcome, AssessmentExit.notFinished, reason: reason);
            expect(saved, isNull, reason: reason);
          }
          container.dispose();
          checked++;
        }
      }
    }
    expect(checked, 7 * 1023);
  }, timeout: const Timeout(Duration(minutes: 5)));

  test('题目加载中、加载失败、播放中退出都不保存，原有水平不变', () async {
    final container = createContainer();
    addTearDown(container.dispose);
    container.read(englishLevelProvider.notifier).setManually(EnglishLevel.b1);
    final before = container.read(englishLevelProvider);

    final gate = api.gate = Completer<void>();
    final starting = start(container, EnglishLevel.c1Plus);
    expect(controllerOf(container).exit(), AssessmentExit.levelKept);
    gate.complete();
    await starting;
    api.gate = null;

    final playing = Completer<AudioPlaybackResult>();
    when(() => player.playFile(any())).thenAnswer((_) => playing.future);
    final playback = controllerOf(container).play();
    expect(controllerOf(container).exit(), AssessmentExit.levelKept);
    playing.complete(AudioPlaybackResult.completed);
    await playback;
    expect(container.read(englishLevelProvider), same(before));

    final offline = createContainer();
    addTearDown(offline.dispose);
    api.isOffline = true;
    await start(offline, EnglishLevel.c1Plus);
    expect(controllerOf(offline).exit(), AssessmentExit.levelKept);
    expect(offline.read(englishLevelProvider)?.low, EnglishLevel.b1);
  });

  test('连点提交只记一次作答，不会因此提前得出结果', () async {
    final container = createContainer();
    addTearDown(container.dispose);
    await start(container, EnglishLevel.c1Plus);
    final controller = controllerOf(container);
    await controller.play();
    controller.selectOption(0);

    await Future.wait([controller.submit(), controller.submit()]);

    expect(controller.exit(), AssessmentExit.notFinished);
    expect(container.read(englishLevelProvider), isNull);
  });
}
