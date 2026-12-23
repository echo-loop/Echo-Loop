/// 收藏复习「自动模式」的 macOS 交互测试。
///
/// 走真实复习页面、FSRS 调度、内存数据库和真实音频播放，验证：
/// - 默认手动模式：翻面和评分都只由用户触发，没有倒计时；
/// - 自动模式：播放结束后「查看答案」与「听懂了」上显示倒计时，到点自动翻面、自动评分；
/// - 再听一遍会终止倒计时，播完后重新倒计时；手动点按立即生效且仍在自动模式；
/// - 查词、复习设置等操作进入用户接管，当前卡面必须手动选择；正反面相互独立，翻面或下一张卡恢复自动；
/// - 收藏词汇复习同样生效；设置写入同步文档。
///
/// 数据库与应用目录都是临时的，偏好用内存 mock，不读写本机数据。
///
/// 运行：flutter test integration_test/favorite_review_auto_advance_test.dart -d macos --flavor dev
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/memory_scheduler/config/memory_profiles.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_namespaces.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_scheduler_commands.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_subject_ref.dart';
import 'package:echo_loop/features/memory_scheduler/providers/memory_scheduler_providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/rating_prompt/data/rating_prompt_task_completion_store.dart';
import 'package:echo_loop/features/rating_prompt/rating_prompt_providers.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/user_region/user_region_bootstrapper.dart';
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/audio_engine/audio_engine_provider.dart';
import 'package:echo_loop/providers/learning_session/bookmark_review_provider.dart';
import 'package:echo_loop/providers/learning_session/favorite_vocabulary_review_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/providers/sentence_ai_provider.dart';
import 'package:echo_loop/screens/bookmark_review_screen.dart';
import 'package:echo_loop/screens/favorite_vocabulary_review_screen.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/media_session_router.dart';
import 'package:echo_loop/services/sentence_ai_api_client.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/utils/time_format.dart';
import 'package:echo_loop/widgets/bookmark_review/bookmark_review_settings_sheet.dart';
import 'package:echo_loop/features/user_preferences/data/local_user_preferences_store.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/mock_providers.dart';

const _audioId = 'auto-advance-audio';

class _NoopSentenceAiApiClient extends SentenceAiApiClient {
  _NoopSentenceAiApiClient() : super.withDio(Dio());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory appDir;
  late db.AppDatabase database;

  final revealCountdown = find.byKey(const Key('review-reveal-countdown'));
  final ratingCountdown = find.byKey(const Key('flashcard-rating-countdown'));

  /// 验收用截图：`--dart-define=CAPTURE_SCREENSHOTS=true` 时把复习页或设置面板写到应用沙盒 tmp。
  Future<void> capture(WidgetTester tester, Type screen, String name) async {
    if (!const bool.fromEnvironment('CAPTURE_SCREENSHOTS')) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find
          .ancestor(
            of: find.byType(screen),
            matching: find.byType(RepaintBoundary),
          )
          .first,
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('${Directory.systemTemp.path}/auto_advance_$name.png');
      await file.writeAsBytes(bytes!.buffer.asUint8List());
      AppLogger.log('AutoAdvanceTest', 'screenshot ${file.path}');
    });
  }

  /// 打印自动推进日志，便于核对完整流程。
  void dumpAutoAdvanceLogs() {
    for (final entry in AppLogger.instance.entries) {
      if (entry.message.contains('autoAdvance.')) {
        debugPrint('[AutoAdvanceTrace] ${entry.tag} ${entry.message}');
      }
    }
  }

  bool hasLog(String fragment) => AppLogger.instance.entries.any(
    (entry) => entry.message.contains(fragment),
  );

  setUpAll(() async {
    initTimeago();
    if (Platform.isMacOS) {
      await windowManager.ensureInitialized();
      await windowManager.show();
      await windowManager.focus();
      await windowManager.setAlwaysOnTop(true);
    }
  });

  tearDownAll(() async {
    if (Platform.isMacOS) {
      await windowManager.setAlwaysOnTop(false);
      await windowManager.hide();
    }
  });

  setUp(() async {
    appDir = await Directory.systemTemp.createTemp('auto-advance-test-');
    appDataDirectoryOverride = appDir;
    database = db.AppDatabase(
      NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
    );
    AppLogger.instance.clear();
  });

  tearDown(() async {
    await database.close();
    appDataDirectoryOverride = null;
    await appDir.delete(recursive: true);
  });

  ProviderContainer schedulerContainer() {
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);
    return container;
  }

  /// 四句收藏，每句 1 秒的真实音频，按到期先后排序。
  Future<void> seedSentences() async {
    final session = await FFmpegKit.executeWithArguments([
      '-y',
      '-f',
      'lavfi',
      '-i',
      'sine=frequency=440:duration=12',
      '-c:a',
      'aac',
      '${appDir.path}/review.m4a',
    ]);
    expect(ReturnCode.isSuccess(await session.getReturnCode()), isTrue);
    final now = DateTime.now();
    await database
        .into(database.audioItems)
        .insert(
          db.AudioItemsCompanion.insert(
            id: _audioId,
            name: 'Auto Lesson',
            audioPath: const Value('review.m4a'),
            addedDate: now,
            updatedAt: now,
          ),
        );
    final scheduler = schedulerContainer().read(memorySchedulerProvider);
    for (final (index, id, text, minutesAgo) in [
      (0, 'a', 'Sentence alpha.', 4),
      (1, 'b', 'Sentence bravo.', 3),
      (2, 'c', 'Sentence charlie.', 2),
      (3, 'd', 'Sentence delta.', 1),
    ]) {
      final subjectId = 's-$id';
      await database
          .into(database.bookmarks)
          .insert(
            db.BookmarksCompanion.insert(
              memorySubjectId: Value(subjectId),
              audioItemId: _audioId,
              sentenceText: text,
              startTime: 1.0 + index * 2,
              endTime: 2.0 + index * 2,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await scheduler.ensureSchedule(
        EnsureMemoryScheduleCommand(
          subject: MemorySubjectRef(
            namespace: kSavedSentenceNamespace,
            subjectId: subjectId,
          ),
          profile: kFsrsDefaultProfileRef,
          occurredAt: now.subtract(Duration(minutes: minutesAgo)),
        ),
      );
    }
  }

  /// 三个没有来源句的收藏单词，避免背面播放依赖登录与网络。
  Future<void> seedWords() async {
    final now = DateTime.now();
    final scheduler = schedulerContainer().read(memorySchedulerProvider);
    for (final (word, minutesAgo) in [
      ('alpha', 3),
      ('bravo', 2),
      ('charlie', 1),
    ]) {
      final subjectId = 'w-$word';
      await database
          .into(database.savedWords)
          .insert(
            db.SavedWordsCompanion.insert(
              word: word,
              memorySubjectId: Value(subjectId),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await scheduler.ensureSchedule(
        EnsureMemoryScheduleCommand(
          subject: MemorySubjectRef(
            namespace: kSavedWordOrPhraseNamespace,
            subjectId: subjectId,
          ),
          profile: kFsrsDefaultProfileRef,
          occurredAt: now.subtract(Duration(minutes: minutesAgo)),
        ),
      );
    }
  }

  Future<SharedPreferences> preparePrefs(Map<String, Object?> favorites) async {
    SharedPreferences.setMockInitialValues({
      'favorite_review_settings_v1': jsonEncode({
        'hasShownAutoAdvancePrompt': true,
        'order': 'dueAt',
        'autoPlayFront': false,
        'autoPlayBack': false,
        ...favorites,
      }),
      // 关闭 AI 自动讲解，避免测试访问网络。
      'bookmark_review_settings_v1': jsonEncode({
        'autoShowAiExplanation': false,
      }),
    });
    return SharedPreferences.getInstance();
  }

  Future<ProviderContainer> pumpHost(
    WidgetTester tester,
    SharedPreferences prefs,
  ) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: dedupeOverrides([
          appDatabaseProvider.overrideWithValue(database),
          sharedPreferencesProvider.overrideWithValue(prefs),
          audioEngineProvider.overrideWith(TestAudioEngine.new),
          mediaSessionRouterProvider.overrideWithValue(
            MediaSessionRouter(defaultHandler: BaseAudioHandler()),
          ),
          sentenceAiNotifierProvider.overrideWithValue(
            SentenceAiNotifier(
              cacheDao: createStubbedMockCacheDao(),
              apiClient: _NoopSentenceAiApiClient(),
            ),
          ),
          ...learningSettingsOverrides(),
          ...studyTimeOverrides(),
          analyticsOverride(),
          usageOverride(),
          dictionaryServiceOverride(),
          ratingPromptTaskCompletionStoreProvider.overrideWithValue(
            RatingPromptTaskCompletionStore(prefs),
          ),
          userRegionBootstrapProvider.overrideWith(
            (ref) async => const UserRegionBootstrapResult(
              isChinaUser: false,
              source: UserRegionDecisionSource.systemFallback,
              remoteConfig: RemoteConfig.defaults,
            ),
          ),
        ]),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.light(),
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(body: SizedBox.expand()),
        ),
      ),
    );
    return ProviderScope.containerOf(tester.element(find.byType(Scaffold)));
  }

  Future<void> settle(
    WidgetTester tester, [
    Duration duration = const Duration(milliseconds: 300),
  ]) async {
    final end = DateTime.now().add(duration);
    do {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 50));
    } while (DateTime.now().isBefore(end));
  }

  Future<void> waitFor(
    WidgetTester tester,
    bool Function() condition, {
    required String reason,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final end = DateTime.now().add(timeout);
    while (!condition() && DateTime.now().isBefore(end)) {
      await settle(tester, const Duration(milliseconds: 100));
    }
    expect(condition(), isTrue, reason: reason);
  }

  testWidgets('收藏句子：手动模式流程不变；自动模式倒计时翻面与评分、再听一遍与用户接管', (tester) async {
    await tester.runAsync(seedSentences);
    final prefs = await preparePrefs(const {});
    final container = await pumpHost(tester, prefs);
    final review = container.read(bookmarkReviewProvider.notifier);
    BookmarkReviewState state() => container.read(bookmarkReviewProvider);
    final revealButton = find.byKey(const Key('bookmark-review-reveal-zone'));
    final good = find.byKey(const Key('flashcard-rating-good'));

    await tester.runAsync(review.initialize);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const BookmarkReviewScreen()),
      ),
    );
    await settle(tester, const Duration(milliseconds: 1200));
    expect(state().initialTotal, 4);

    // ── 手动模式（默认）：停留超过默认停顿也不会自动翻面或评分。
    expect(revealButton, findsOneWidget);
    expect(revealCountdown, findsNothing);
    await settle(tester, const Duration(milliseconds: 3600));
    expect(state().face, BookmarkReviewFace.front);
    await tester.tap(revealButton);
    await waitFor(
      tester,
      () => good.evaluate().isNotEmpty,
      reason: '手动翻面后显示评分按钮',
    );
    expect(ratingCountdown, findsNothing);
    await settle(tester, const Duration(milliseconds: 3600));
    expect(state().reviewedCount, 0);
    expect(state().face, BookmarkReviewFace.back);
    expect(hasLog('autoAdvance.'), isFalse, reason: '手动模式不应产生自动推进');

    // ── 在复习设置里切到自动模式、停顿改为 1 秒，并打开正反面自动播放。
    await tester.tap(find.byKey(const Key('bookmark-review-settings')));
    await settle(tester, const Duration(milliseconds: 600));
    await tester.tap(
      find.byKey(const Key('favorite-review-advance-mode-auto')),
    );
    await settle(tester);
    final delay = find.byKey(const Key('favorite-review-auto-advance-delay'));
    expect(find.descendant(of: delay, matching: find.text('3 秒')), findsOne);
    await tester.tap(delay);
    await settle(tester, const Duration(milliseconds: 600));
    await tester.tap(find.text('1 秒').last);
    await settle(tester, const Duration(milliseconds: 600));
    await capture(tester, BookmarkReviewSettingsSheet, 'settings_sheet');
    for (final title in ['自动播放正面', '自动播放背面']) {
      final tile = find.ancestor(
        of: find.text(title),
        matching: find.byType(SwitchListTile),
      );
      await tester.ensureVisible(tile);
      await tester.tap(tile);
      await settle(tester);
    }
    await tester.tap(find.byKey(const Key('bookmark-review-settings-close')));
    await settle(tester, const Duration(milliseconds: 600));
    final saved = jsonDecode(
      prefs.getString('favorite_review_settings_v1')!,
    ) as Map<String, Object?>;
    expect(saved['advanceMode'], 'auto');
    expect(saved['autoAdvanceDelaySeconds'], 1);
    // 设置项随收藏复习偏好整体进入多设备同步文档。
    final syncedReview =
        LocalUserPreferencesStore(prefs).capture().preferences['review']
            as Map<String, Object?>;
    final syncedFavorites = syncedReview['favorites'] as Map<String, Object?>;
    expect(syncedFavorites['advanceMode'], 'auto');
    expect(syncedFavorites['autoAdvanceDelaySeconds'], 1);

    // 打开设置时还是手动模式；切换后本卡没有新的播放结束，不会开始倒计时。
    expect(hasLog('autoAdvance.takeover reason=settings'), isFalse);
    await settle(tester, const Duration(milliseconds: 1600));
    expect(state().reviewedCount, 0, reason: '切换模式所在的卡仍由用户手动选择');
    expect(ratingCountdown, findsNothing);
    await tester.tap(good);
    await settle(tester, const Duration(milliseconds: 300));
    expect(state().reviewedCount, 1);

    // ── 第二张：自动播放正面，播完后「查看答案」上出现倒计时。
    await waitFor(
      tester,
      () => revealCountdown.evaluate().isNotEmpty,
      reason: '正面播放结束后显示查看答案倒计时',
    );
    expect(state().face, BookmarkReviewFace.front);
    expect(
      find.descendant(
        of: revealButton,
        matching: find.byKey(const Key('review-reveal-countdown')),
      ),
      findsOneWidget,
    );
    final firstCountdownId = state().autoAdvance.countdown!.id;
    await capture(tester, BookmarkReviewScreen, 'sentence_front');

    // 再听一遍：倒计时消失但不退出自动模式，播完后重新倒计时。
    await tester.tap(find.byKey(const Key('bookmark-review-listen-zone')));
    await settle(tester, const Duration(milliseconds: 150));
    expect(revealCountdown, findsNothing, reason: '重播时终止倒计时');
    await waitFor(
      tester,
      () => (state().autoAdvance.countdown?.id ?? 0) > firstCountdownId,
      reason: '重播结束后重新开始倒计时',
    );
    expect(revealCountdown, findsOneWidget);

    // 到点自动查看答案；背面自动播放结束后「听懂了」上出现倒计时。
    await waitFor(
      tester,
      () => state().face == BookmarkReviewFace.back,
      reason: '倒计时结束自动翻面',
    );
    await waitFor(
      tester,
      () => ratingCountdown.evaluate().isNotEmpty,
      reason: '背面播放结束后显示听懂了倒计时',
    );
    expect(
      find.descendant(
        of: find.ancestor(of: good, matching: find.byType(Stack)).first,
        matching: ratingCountdown,
      ),
      findsOneWidget,
      reason: '倒计时显示在「听懂了」按钮上',
    );
    await capture(tester, BookmarkReviewScreen, 'sentence_back');
    // 背面再听一遍：终止倒计时，播完后继续倒计时。
    final backCountdownId = state().autoAdvance.countdown!.id;
    await tester.tap(
      find.byKey(const Key('bookmark-review-sentence-playback-toggle')),
    );
    await settle(tester, const Duration(milliseconds: 150));
    expect(ratingCountdown, findsNothing);
    await waitFor(
      tester,
      () => (state().autoAdvance.countdown?.id ?? 0) > backCountdownId,
      reason: '背面重播结束后重新倒计时',
    );
    // 到点自动选择「听懂了」，进入第三张。
    await waitFor(
      tester,
      () => state().reviewedCount == 2,
      reason: '倒计时结束自动评分',
    );
    expect(hasLog('autoAdvance.elapsed'), isTrue);

    // ── 第三张：倒计时中手动点「查看答案」立即翻面，仍在自动模式。
    await waitFor(
      tester,
      () => revealCountdown.evaluate().isNotEmpty,
      reason: '第三张正面播完后倒计时',
    );
    await tester.tap(revealButton);
    await settle(tester, const Duration(milliseconds: 200));
    expect(state().face, BookmarkReviewFace.back);
    await waitFor(
      tester,
      () => ratingCountdown.evaluate().isNotEmpty,
      reason: '手动翻面后背面仍自动倒计时',
    );

    // 查词：点句子里的单词进入用户接管，倒计时消失且到点也不再自动评分。
    final word = find.textContaining('charlie', findRichText: true).last;
    await tester.tapAt(tester.getCenter(word) + const Offset(30, 0));
    await settle(tester, const Duration(milliseconds: 600));
    expect(state().autoAdvance.isUserTakeover, isTrue, reason: '查词后用户接管');
    expect(hasLog('autoAdvance.takeover reason=annotation'), isTrue);
    expect(ratingCountdown, findsNothing);
    // 关闭查词面板后，背面仍需用户手动选择。
    await tester.state<NavigatorState>(find.byType(Navigator).last).maybePop();
    await settle(tester, const Duration(milliseconds: 2400));
    expect(state().reviewedCount, 2);
    expect(state().face, BookmarkReviewFace.back);
    expect(ratingCountdown, findsNothing);
    // 用户手动选择后进入第四张，恢复自动模式。
    await tester.tap(good);
    await settle(tester, const Duration(milliseconds: 300));
    expect(state().reviewedCount, 3);
    expect(state().autoAdvance.isUserTakeover, isFalse);
    await waitFor(
      tester,
      () => revealCountdown.evaluate().isNotEmpty,
      reason: '下一张卡恢复自动倒计时',
    );

    // 第四张：全部自动完成，进入完成页。
    await waitFor(
      tester,
      () => state().completionSummary != null,
      reason: '最后一张自动完成',
      timeout: const Duration(seconds: 12),
    );
    expect(state().reviewedCount, 4);
    expect(revealCountdown, findsNothing);
    expect(ratingCountdown, findsNothing);
    expect(tester.takeException(), isNull);
    dumpAutoAdvanceLogs();

    await tester.runAsync(review.disposeSession);
    await settle(tester);
  });

  testWidgets('收藏词汇：自动模式倒计时翻面与评分，AI 查词进入用户接管', (tester) async {
    await tester.runAsync(seedWords);
    final prefs = await preparePrefs(const {
      'advanceMode': 'auto',
      'autoAdvanceDelaySeconds': 1,
    });
    final container = await pumpHost(tester, prefs);
    final review = container.read(favoriteVocabularyReviewProvider.notifier);
    FavoriteVocabularyReviewState state() =>
        container.read(favoriteVocabularyReviewProvider);

    await tester.runAsync(review.initialize);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const FavoriteVocabularyReviewScreen(),
        ),
      ),
    );
    await settle(tester, const Duration(milliseconds: 600));
    expect(state().initialTotal, 3);

    // 不自动播放时，进入卡片即开始倒计时；到点翻面，再到点评「听懂了」。
    expect(revealCountdown, findsOneWidget);
    await capture(tester, FavoriteVocabularyReviewScreen, 'vocabulary_front');
    await waitFor(
      tester,
      () => state().face == FavoriteVocabularyReviewFace.back,
      reason: '倒计时结束自动翻面',
    );
    await waitFor(
      tester,
      () => ratingCountdown.evaluate().isNotEmpty,
      reason: '背面显示听懂了倒计时',
    );
    await capture(tester, FavoriteVocabularyReviewScreen, 'vocabulary_back');
    await waitFor(
      tester,
      () => state().reviewedCount == 1,
      reason: '倒计时结束自动评分',
    );

    // 第二张：翻面后点 AI 查词，进入用户接管。
    await waitFor(
      tester,
      () => state().face == FavoriteVocabularyReviewFace.back,
      reason: '第二张自动翻面',
    );
    final aiToggle = find.byKey(
      const Key('favorite-vocabulary-review-ai-toggle'),
    );
    await tester.tap(aiToggle);
    await settle(tester, const Duration(milliseconds: 300));
    expect(state().autoAdvance.isUserTakeover, isTrue);
    expect(ratingCountdown, findsNothing);
    await settle(tester, const Duration(milliseconds: 1800));
    expect(state().reviewedCount, 1, reason: '接管后不再自动评分');
    await tester.tap(find.byKey(const Key('flashcard-rating-good')));
    await settle(tester, const Duration(milliseconds: 300));
    expect(state().reviewedCount, 2);

    // 第三张恢复自动并完成整轮复习。
    await waitFor(
      tester,
      () => state().completionSummary != null,
      reason: '最后一张自动完成',
    );
    expect(state().reviewedCount, 3);
    expect(hasLog('autoAdvance.takeover reason=ai-lookup'), isTrue);
    dumpAutoAdvanceLogs();
    expect(tester.takeException(), isNull);

    await tester.runAsync(review.disposeSession);
    await settle(tester);
  });
}
