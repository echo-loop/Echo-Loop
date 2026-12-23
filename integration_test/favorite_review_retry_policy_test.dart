/// 收藏复习「听不懂」重试卡出队规则的 macOS 交互测试。
///
/// 走真实复习页面、FSRS 调度与内存数据库，验证：
/// - 默认设置（提前学习 20 分钟、到期插队开启）：新卡「听不懂」1 分钟后到期，
///   到期后插队到剩余普通卡之前；
/// - 在复习设置面板把提前学习改为 2 分钟、关闭插队后，回到旧顺序：
///   到期重试卡排在普通卡之后，普通卡用尽后在 2 分钟窗口内提前出现；
/// - 收藏词汇复习同样按共用设置装配出队规则。
///
/// 插队依赖真实到期时间，用例会真实等待约 1 分钟。数据库与应用目录都是临时的，
/// 不读写本机复习数据。
///
/// 运行：flutter test integration_test/favorite_review_retry_policy_test.dart -d macos --flavor dev
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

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
import 'package:echo_loop/providers/favorite_review_settings_provider.dart';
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
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/mock_providers.dart';

const _audioId = 'retry-policy-audio';

/// 新卡「听不懂」的学习步长是 1 分钟；多等几秒避开边界。
const _retryDueWait = Duration(seconds: 63);

class _NoopSentenceAiApiClient extends SentenceAiApiClient {
  _NoopSentenceAiApiClient() : super.withDio(Dio());
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory appDir;
  late db.AppDatabase database;

  /// 引擎每次选卡的日志：`next source=<来源> card=<namespace:subjectId>`。
  List<String> nextLogs() => [
    for (final entry in AppLogger.instance.entries)
      if (entry.tag == 'ScheduledFlashcardEngine' &&
          entry.message.startsWith('next '))
        entry.message,
  ];

  /// 最近一次选卡的来源与卡片，形如 `dueRetry:saved_sentence:s-a`。
  String lastNext() {
    final message = nextLogs().last;
    final source = RegExp(r'source=(\S+)').firstMatch(message)!.group(1);
    final card = RegExp(r'card=(\S+)').firstMatch(message)!.group(1);
    return '$source:$card';
  }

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
    appDir = await Directory.systemTemp.createTemp('retry-policy-test-');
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

  /// 三句收藏 a、b、c，按到期先后排序。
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
            name: 'Retry Lesson',
            audioPath: const Value('review.m4a'),
            addedDate: now,
            updatedAt: now,
          ),
        );
    final scheduler = schedulerContainer().read(memorySchedulerProvider);
    for (final (index, id, text, minutesAgo) in [
      (0, 'a', 'Sentence alpha.', 3),
      (1, 'b', 'Sentence bravo.', 2),
      (2, 'c', 'Sentence charlie.', 1),
    ]) {
      final subjectId = 's-$id';
      await database
          .into(database.bookmarks)
          .insert(
            db.BookmarksCompanion.insert(
              memorySubjectId: Value(subjectId),
              audioItemId: _audioId,
              sentenceText: text,
              startTime: 1.0 + index * 3,
              endTime: 3.0 + index * 3,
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

  /// 两个收藏单词 w1、w2，按到期先后排序。
  Future<void> seedWords() async {
    final now = DateTime.now();
    final scheduler = schedulerContainer().read(memorySchedulerProvider);
    for (final (word, minutesAgo) in [('alpha', 2), ('bravo', 1)]) {
      final subjectId = 'w-$word';
      await database
          .into(database.savedWords)
          .insert(
            db.SavedWordsCompanion.insert(
              word: word,
              memorySubjectId: Value(subjectId),
              sentenceText: Value('The word $word is here.'),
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
    // 先让窗口尺寸生效，避免首帧按真实窗口尺寸布局导致点按落在视口外。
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

  testWidgets('收藏句子：默认设置下到期的「听不懂」卡插队，改为 2 分钟并关闭插队后恢复旧顺序', (tester) async {
    await tester.runAsync(seedSentences);
    final prefs = await preparePrefs(const {});
    final container = await pumpHost(tester, prefs);

    Future<void> settle([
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

    Future<void> waitFor(Finder finder, {String? reason}) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await settle(const Duration(milliseconds: 100));
      }
      expect(finder, findsWidgets, reason: reason);
    }

    final review = container.read(bookmarkReviewProvider.notifier);
    BookmarkReviewState state() => container.read(bookmarkReviewProvider);

    /// 在当前卡片上翻面并评分，等待下一张卡就绪。
    Future<void> rate(String rating) async {
      final reveal = find.byKey(const Key('bookmark-review-reveal-zone'));
      await waitFor(reveal, reason: '应显示可翻面的正面');
      await tester.tap(reveal);
      final button = find.byKey(Key('flashcard-rating-$rating'));
      await waitFor(button, reason: '翻面后应显示评分按钮');
      await settle();
      await tester.tap(button);
      await settle(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
    }

    await tester.runAsync(review.initialize);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const BookmarkReviewScreen()),
      ),
    );
    await settle(const Duration(milliseconds: 1200));
    expect(state().initialTotal, 3);
    expect(lastNext(), 'pending:saved_sentence:s-a');
    expect(
      AppLogger.instance.entries.any(
        (entry) => entry.message.contains(
          'retryPolicy=learnAheadMinutes=20 prioritizeDueRetries=true',
        ),
      ),
      isTrue,
      reason: '默认应为提前 20 分钟、开启插队',
    );

    // 设置面板显示默认 20 分钟。
    await tester.tap(find.byKey(const Key('bookmark-review-settings')));
    await settle(const Duration(milliseconds: 600));
    final learnAhead = find.byKey(const Key('favorite-review-learn-ahead'));
    await tester.ensureVisible(learnAhead);
    expect(
      find.descendant(of: learnAhead, matching: find.text('20 分钟')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('bookmark-review-settings-close')));
    await settle(const Duration(milliseconds: 600));

    // a 听不懂 → b；等 a 到期后评 b，a 插队到 c 之前。
    await rate('again');
    expect(lastNext(), 'pending:saved_sentence:s-b');
    await tester.runAsync(() => Future<void>.delayed(_retryDueWait));
    await rate('good');
    expect(lastNext(), 'dueRetry:saved_sentence:s-a');
    await rate('good');
    expect(lastNext(), 'pending:saved_sentence:s-c');
    await rate('good');
    expect(lastNext(), startsWith('none:'));
    expect(state().completionSummary, isNotNull);

    // 设置面板改为 2 分钟；插队开关在开发者选项，这里直接写共用设置。
    await tester.runAsync(review.disposeSession);
    Navigator.of(tester.element(find.byType(BookmarkReviewScreen))).pop();
    await settle();
    await tester.runAsync(() async {
      await database.delete(database.memorySchedules).go();
      await database.delete(database.memoryReviewEvents).go();
      final scheduler = schedulerContainer().read(memorySchedulerProvider);
      final now = DateTime.now();
      for (final (id, minutesAgo) in [('a', 3), ('b', 2), ('c', 1)]) {
        await scheduler.ensureSchedule(
          EnsureMemoryScheduleCommand(
            subject: MemorySubjectRef(
              namespace: kSavedSentenceNamespace,
              subjectId: 's-$id',
            ),
            profile: kFsrsDefaultProfileRef,
            occurredAt: now.subtract(Duration(minutes: minutesAgo)),
          ),
        );
      }
    });
    final settings = container.read(favoriteReviewSettingsProvider);
    await tester.runAsync(
      () => container
          .read(favoriteReviewSettingsProvider.notifier)
          .update(settings.copyWith(shouldPrioritizeDueRetries: false)),
    );
    AppLogger.instance.clear();
    await tester.runAsync(review.initialize);
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const BookmarkReviewScreen()),
      ),
    );
    await settle(const Duration(milliseconds: 1200));
    await tester.tap(find.byKey(const Key('bookmark-review-settings')));
    await settle(const Duration(milliseconds: 600));
    await tester.ensureVisible(learnAhead);
    await tester.tap(learnAhead);
    await settle(const Duration(milliseconds: 600));
    await tester.tap(find.text('2 分钟').last);
    await settle(const Duration(milliseconds: 600));
    await tester.tap(find.byKey(const Key('bookmark-review-settings-close')));
    await settle(const Duration(milliseconds: 600));
    final saved = jsonDecode(
      prefs.getString('favorite_review_settings_v1')!,
    ) as Map<String, Object?>;
    expect(saved['learnAheadMinutes'], 2);
    expect(saved['prioritizeDueRetries'], isFalse);

    // 设置在会话开始时读取：重新进入复习后生效。
    await tester.runAsync(review.disposeSession);
    AppLogger.instance.clear();
    await tester.runAsync(review.initialize);
    await settle();
    expect(
      AppLogger.instance.entries.any(
        (entry) => entry.message.contains(
          'retryPolicy=learnAheadMinutes=2 prioritizeDueRetries=false',
        ),
      ),
      isTrue,
    );
    expect(lastNext(), 'pending:saved_sentence:s-a');

    // 旧行为：a 到期后仍排在 b、c 之后；普通卡用尽时 a 已到期，在窗口内出现。
    await rate('again');
    expect(lastNext(), 'pending:saved_sentence:s-b');
    await tester.runAsync(() => Future<void>.delayed(_retryDueWait));
    await rate('good');
    expect(lastNext(), 'pending:saved_sentence:s-c');
    await rate('good');
    expect(lastNext(), 'learnAheadRetry:saved_sentence:s-a');
    await rate('good');
    expect(lastNext(), startsWith('none:'));

    await tester.runAsync(review.disposeSession);
    await settle();
  });

  testWidgets('收藏词汇：共用设置装配出队规则，普通卡用尽后提前展示窗口内的重试卡', (tester) async {
    await tester.runAsync(seedWords);
    final prefs = await preparePrefs(const {});
    final container = await pumpHost(tester, prefs);

    Future<void> settle([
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

    Future<void> waitFor(Finder finder, {String? reason}) async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await settle(const Duration(milliseconds: 100));
      }
      expect(finder, findsWidgets, reason: reason);
    }

    Future<void> rate(String rating) async {
      final reveal = find.byKey(
        const Key('favorite-vocabulary-review-reveal-zone'),
      );
      await waitFor(reveal, reason: '应显示可翻面的正面');
      await tester.tap(reveal);
      final button = find.byKey(Key('flashcard-rating-$rating'));
      await waitFor(button, reason: '翻面后应显示评分按钮');
      await settle();
      await tester.tap(button);
      await settle(const Duration(milliseconds: 800));
      expect(tester.takeException(), isNull);
    }

    final review = container.read(favoriteVocabularyReviewProvider.notifier);
    await tester.runAsync(review.initialize);
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const FavoriteVocabularyReviewScreen(),
        ),
      ),
    );
    await settle();
    expect(
      AppLogger.instance.entries.any(
        (entry) => entry.message.contains(
          'retryPolicy=learnAheadMinutes=20 prioritizeDueRetries=true',
        ),
      ),
      isTrue,
    );
    expect(lastNext(), 'pending:saved_word_or_phrase:w-alpha');

    await rate('again');
    expect(lastNext(), 'pending:saved_word_or_phrase:w-bravo');
    // 重试卡 1 分钟后才到期：不插队，但普通卡用尽后在 20 分钟窗口内提前出现。
    await rate('good');
    expect(lastNext(), 'learnAheadRetry:saved_word_or_phrase:w-alpha');
    await rate('good');
    expect(lastNext(), startsWith('none:'));
    expect(
      container.read(favoriteVocabularyReviewProvider).completionSummary,
      isNotNull,
    );

    await tester.runAsync(review.disposeSession);
    await settle();
  });
}
