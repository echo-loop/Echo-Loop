/// 逐句精听「练习模式」在真实播放链路上的集成测试。
///
/// 合成三句音频，经真实 LearningSession、IntensiveListenPlayer 与 media_kit 播放，
/// 通过界面操作验证：
/// - 盲听保持自动切句；
/// - 切到听写后播完停在当前句，检查后由用户进入下一句；
/// - 底部菜单与设置面板共用同一份模式和挖空比例，并写入可同步的偏好；
/// - 讲解页切换模式回到练习界面，最后一句点「完成」进入完成流程。
///
/// 运行：flutter test integration_test/intensive_dictation_test.dart -d <设备> --flavor dev
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/enums.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/dictation/domain/dictation_attempt.dart';
import 'package:echo_loop/features/dictation/domain/sentence_practice_mode.dart';
import 'package:echo_loop/features/dictation/providers/dictation_session_provider.dart';
import 'package:echo_loop/features/dictation/widgets/dictation_practice_view.dart';
import 'package:echo_loop/features/dictation/widgets/sentence_practice_mode_button.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_preferences/data/local_user_preferences_store.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/intensive_listen_settings.dart';
import 'package:echo_loop/models/media_load_result.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/models/stage_settings_overrides.dart';
import 'package:echo_loop/providers/intensive_listen_prefs_provider.dart';
import 'package:echo_loop/providers/learning_session/intensive_listen_player_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/screens/intensive_listen_player_screen.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/media_kit_player_backend.dart';
import 'package:echo_loop/services/media_session_router.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/widgets/practice/practice_normal_mode_view.dart';
import 'package:echo_loop/widgets/practice/sentence_explanation_view.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/mock_providers.dart';

const _fileName = 'dictation-lesson.m4a';
const _mediaSeconds = 9;

const _sentences = [
  (0, 2000, 'Good morning, everyone.'),
  (
    3000,
    5000,
    "Today we're going to talk about the history of public libraries "
        'in small towns.',
  ),
  (
    6000,
    8000,
    'Many people still visit them every week, not only to borrow books '
        'but also to meet their neighbors and learn something new.',
  ),
];

final _slot = stageSlotKey(
  StageSettingsSlots.intensiveListen,
  LearningStage.firstLearn,
);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    // 桌面端窗口不可见时不产生帧，等待会一直卡住。
    if (!Platform.isMacOS) return;
    await windowManager.ensureInitialized();
    await windowManager.show();
    await windowManager.focus();
    // 被其他窗口完全遮挡时同样不产生帧。
    await windowManager.setAlwaysOnTop(true);
  });

  tearDownAll(() async {
    if (Platform.isMacOS) await windowManager.hide();
  });

  testWidgets('练习模式完整流程', (tester) async {
    final mediaDir = await Directory.systemTemp.createTemp('dictation-media-');
    await _generateAudio(mediaDir);
    await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
    );
    appDataDirectoryOverride = mediaDir;
    AppLogger.instance.clear();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        sharedPreferencesProvider.overrideWithValue(prefs),
        mediaSessionRouterProvider.overrideWithValue(
          MediaSessionRouter(defaultHandler: BaseAudioHandler()),
        ),
        mediaBackendFactoryProvider.overrideWithValue(
          () => MediaKitPlayerBackend(),
        ),
        // 「听不太懂」会自动收藏，需要登录态。
        isAuthenticatedProvider.overrideWithValue(true),
        analyticsOverride(),
        usageOverride(),
        ...studyTimeOverrides(),
        ...learningSettingsOverrides(
          unclearAutoSaveReminderShown: true,
          showPlaybackSpeedButton: true,
        ),
      ]),
    );
    IntensiveListenState player() =>
        container.read(intensiveListenPlayerProvider);

    try {
      await _enterIntensiveListen(tester, container, database);

      // 盲听：播完自动切到下一句。
      expect(find.byType(PracticeNormalModeView), findsWidgets);
      await _waitUntil(
        tester,
        () => player().currentSentenceIndex == 1,
        reason: '盲听应自动切到第二句',
      );

      // 播放中切到整句听写：不打断播放，播完停在当前句。
      await _selectMode(tester, '整句听写');
      expect(
        player().settings.practiceMode,
        SentencePracticeMode.fullDictation,
      );
      await _waitUntil(tester, () => !player().isPlaying, reason: '第二句应播放结束');
      await _settle(tester, const Duration(seconds: 3));
      expect(player().currentSentenceIndex, 1, reason: '听写不应自动切句');
      expect(player().isPauseBetweenSentences, isFalse);

      final input = _activeText(find.byType(TextField));
      await tester.tap(input);
      await _settle(tester, const Duration(milliseconds: 1500));
      await tester.enterText(
        input,
        'today we are going to talk about history of public library '
        'in small towns',
      );
      await _settle(tester, const Duration(milliseconds: 1500));
      expect(tester.takeException(), isNull);
      await _tapKey(tester, 'dictation-check-button');
      await _settle(tester, const Duration(milliseconds: 1500));
      expect(_activeText(find.text('正确答案')), findsOneWidget);
      expect(_activeText(find.textContaining('个词正确')), findsOneWidget);

      // 下一句：自动播放新句，仍为听写。
      await _tapKey(tester, 'dictation-next-button');
      await _waitUntil(
        tester,
        () => player().currentSentenceIndex == 2 && player().isPlaying,
        reason: '下一句应自动播放',
      );

      // 设置面板切到填空听写并调整比例。
      await tester.tap(find.byIcon(Icons.tune));
      await _settle(tester, const Duration(milliseconds: 800));
      await tester.tap(find.byKey(const ValueKey('practice-mode-typedCloze')));
      await _settle(tester, const Duration(milliseconds: 1200));
      final slider = tester.widget<Slider>(
        find.byKey(const ValueKey('dictation-blank-ratio-slider')),
      );
      expect(slider.value, 40);
      slider.onChanged!(80);
      await _settle(tester, const Duration(milliseconds: 1000));
      await tester.tap(find.byKey(const Key('settings-sheet-close')));
      await _settle(tester, const Duration(milliseconds: 1000));
      expect(
        tester
            .widget<SentencePracticeModeButton>(
              find.byType(SentencePracticeModeButton),
            )
            .mode,
        SentencePracticeMode.typedCloze,
      );

      final cloze = _attempt(container, player()) as TypedClozeAttempt;
      expect(cloze.exercise.blanks, hasLength(kMaxBlanksPerSentence));
      for (final (index, blank) in cloze.exercise.blanks.indexed) {
        final field = _activeText(
          find.byKey(ValueKey('dictation-blank-$index')),
        );
        await tester.ensureVisible(field);
        await tester.tap(field);
        await _settle(tester, const Duration(milliseconds: 150));
        // 空格应像 Tab 一样移到下一个空，不写入内容。
        await tester.enterText(field, '${index == 1 ? 'oops' : blank.text} ');
        await _settle(tester, const Duration(milliseconds: 150));
      }
      await _settle(tester, const Duration(milliseconds: 1200));
      expect(tester.takeException(), isNull);
      await _tapKey(tester, 'dictation-check-button');
      await _settle(tester, const Duration(milliseconds: 1500));
      expect(_activeText(find.text('9/10 个词正确')), findsOneWidget);

      // 选词听写。
      await _selectMode(tester, '选词听写');
      await _settle(tester, const Duration(milliseconds: 1000));
      final wordBank = _attempt(container, player()) as WordBankClozeAttempt;
      final used = <int>{};
      for (final blank in wordBank.exercise.blanks) {
        final option = [for (var i = 0; i < wordBank.options.length; i++) i]
            .firstWhere(
              (i) => !used.contains(i) && wordBank.options[i] == blank.text,
            );
        used.add(option);
        final button = _activeText(
          find.byKey(ValueKey('dictation-option-$option')),
        );
        await tester.ensureVisible(button);
        await tester.tap(button);
        await _settle(tester, const Duration(milliseconds: 250));
      }
      await _settle(tester, const Duration(milliseconds: 800));
      await _tapKey(tester, 'dictation-check-button');
      await _settle(tester, const Duration(milliseconds: 1200));
      expect(_activeText(find.text('全部正确')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // 讲解页切换模式：回到当前句的练习界面。
      await _tapKey(tester, 'dictation-unclear-button');
      await _settle(tester, const Duration(milliseconds: 1200));
      // 首次使用先说明会自动收藏，确认后进入讲解。
      await tester.tap(find.text('知道了'));
      await _settle(tester, const Duration(milliseconds: 1200));
      expect(find.byType(SentenceExplanationView), findsOneWidget);
      await _selectMode(tester, '整句听写');
      await _settle(tester, const Duration(milliseconds: 1000));
      expect(find.byType(SentenceExplanationView), findsNothing);
      expect(_activeText(find.byType(DictationPracticeView)), findsOneWidget);
      expect(player().currentSentenceIndex, 2);

      // 模式与比例已写入会随账号同步的偏好文档。
      final saved = intensiveListenPrefsFromPrefsSync(prefs).maybe(_slot);
      expect(saved?.practiceMode, SentencePracticeMode.fullDictation);
      expect(saved?.blankRatioPercent, 80);
      expect(
        LocalUserPreferencesStore(prefs).capture().toJson().toString(),
        allOf(contains('practiceMode'), contains('blankRatioPercent')),
      );

      // 最后一句：显示答案后点「完成」进入完成流程。
      expect(_activeText(find.text('显示答案')), findsOneWidget);
      await _tapKey(tester, 'dictation-check-button');
      await _settle(tester, const Duration(milliseconds: 800));
      expect(_activeText(find.text('完成')), findsOneWidget);
      await _tapKey(tester, 'dictation-next-button');
      await _waitUntil(
        tester,
        () =>
            player().stepFinished || find.byType(Dialog).evaluate().isNotEmpty,
        reason: '最后一句应进入完成流程',
      );
      await _settle(tester, const Duration(milliseconds: 1200));

      final messages = [
        for (final entry in AppLogger.instance.entries) entry.message,
      ];
      expect(
        messages.where((m) => m.contains('event=practice-mode-changed')),
        hasLength(4),
      );
    } finally {
      await tester.pumpWidget(const SizedBox.shrink());
      await container.read(learningSessionProvider.notifier).exitLearningMode();
      container.dispose();
      await database.close();
      appDataDirectoryOverride = null;
      await mediaDir.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 5)));
}

Future<void> _enterIntensiveListen(
  WidgetTester tester,
  ProviderContainer container,
  db.AppDatabase database,
) async {
  final now = DateTime.now();
  await database
      .into(database.audioItems)
      .insert(
        db.AudioItemsCompanion.insert(
          id: _fileName,
          name: _fileName,
          audioPath: const Value(_fileName),
          addedDate: now,
          updatedAt: now,
        ),
      );
  MediaLoadResult? loadResult;
  unawaited(
    container
        .read(learningSessionProvider.notifier)
        .enterIntensiveListenMode(
          createTestAudioItem(
            id: _fileName,
            name: _fileName,
            audioPath: _fileName,
            transcriptPath: null,
            transcriptSource: TranscriptSource.local,
            totalDuration: _mediaSeconds,
          ),
          [
            for (final (i, (start, end, text)) in _sentences.indexed)
              Sentence(
                index: i,
                text: text,
                startTime: Duration(milliseconds: start),
                endTime: Duration(milliseconds: end),
              ),
          ],
          settings: const IntensiveListenSettings(
            pauseMode: PauseMode.fixed,
            fixedPauseSeconds: 1,
          ),
          settingsSlot: _slot,
        )
        .then((result) => loadResult = result),
  );
  await _waitUntil(tester, () => loadResult != null, reason: '精听应加载完成');
  expect(loadResult, MediaLoadResult.ready);

  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (_, _) =>
            const IntensiveListenPlayerScreen(audioItemId: _fileName),
      ),
    ],
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        debugShowCheckedModeBanner: false,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        routerConfig: router,
      ),
    ),
  );
  await _settle(tester, const Duration(milliseconds: 500));
}

DictationAttempt _attempt(
  ProviderContainer container,
  IntensiveListenState state,
) => container.read(dictationSessionProvider(_fileName)).attemptFor((
  sentenceIndex: state.currentSentenceIndex,
  text: _sentences[state.currentSentenceIndex].$3,
  mode: state.settings.practiceMode,
  blankRatioPercent: state.settings.blankRatioPercent,
));

/// 分页会预先构建相邻句，只取屏幕内可点击的那一个。
Finder _activeText(Finder finder) => finder.hitTestable();

Future<void> _tapKey(WidgetTester tester, String key) =>
    tester.tap(_activeText(find.byKey(ValueKey(key))));

Future<void> _selectMode(WidgetTester tester, String label) async {
  await tester.tap(find.byType(SentencePracticeModeButton));
  await _settle(tester, const Duration(milliseconds: 1000));
  await tester.tap(find.text(label));
  await _settle(tester, const Duration(milliseconds: 500));
}

/// 让原生播放事件、文件读写与 Flutter 帧同时推进一段时间。
Future<void> _settle(WidgetTester tester, Duration duration) async {
  final end = DateTime.now().add(duration);
  do {
    await tester.pump(const Duration(milliseconds: 50));
  } while (DateTime.now().isBefore(end));
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition, {
  required String reason,
}) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) fail('超时：$reason');
    await _settle(tester, const Duration(milliseconds: 100));
  }
}

Future<void> _generateAudio(Directory dir) async {
  final session = await FFmpegKit.executeWithArguments([
    '-y',
    '-f',
    'lavfi',
    '-i',
    'sine=frequency=440:duration=$_mediaSeconds',
    '-c:a',
    'aac',
    '${dir.path}/$_fileName',
  ]);
  expect(
    ReturnCode.isSuccess(await session.getReturnCode()),
    isTrue,
    reason: await session.getOutput(),
  );
}
