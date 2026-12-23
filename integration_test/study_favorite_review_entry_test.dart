/// 学习首页收藏复习入口的 macOS 交互测试。
///
/// 走真实首页外壳、学习页、复习页、FSRS 调度与内存数据库，验证：
/// - 收藏句子在前、收藏词汇在后，单词与意群合并计数；
/// - 退出后上次收尾尚未完成就立即重新打开，仍能看到卡片；
/// - 全部评分后返回首页，对应入口消失；到期数低于设定条数时不显示入口。
///
/// 数据库、偏好与应用目录都是临时的，不读写本机复习数据。
///
/// 运行：flutter test integration_test/study_favorite_review_entry_test.dart -d macos --flavor dev
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/memory_scheduler/config/memory_profiles.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_namespaces.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_scheduler_commands.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_subject_ref.dart';
import 'package:echo_loop/features/memory_scheduler/providers/memory_scheduler_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/media_playback_state.dart';
import 'package:echo_loop/providers/bookmark_review_settings_provider.dart';
import 'package:echo_loop/providers/favorite_review_settings_provider.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/media_playback/media_playback_provider.dart';
import 'package:echo_loop/screens/bookmark_review_screen.dart';
import 'package:echo_loop/screens/favorite_vocabulary_review_screen.dart';
import 'package:echo_loop/screens/study_screen.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/study_time_service.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/utils/time_format.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/mock_providers.dart';
import '../test/helpers/test_app.dart';

const _sentenceCard = ValueKey('study-favorite-sentence-review');
const _vocabularyCard = ValueKey('study-favorite-vocabulary-review');

class _IdleMediaPlayback extends MediaPlayback {
  @override
  MediaPlaybackState build() => const MediaPlaybackState();

  @override
  Future<void> finishStudyPage({int? generation}) async {}
}

/// 真实统计写入；[gate] 非空时 flush 要等它放行，模拟数据库被同步占用。
class _GatedStudyTimeService extends StudyTimeService {
  _GatedStudyTimeService(db.AppDatabase database)
    : super(database.dailyStudyRecordDao, database.dailyStageStudyRecordDao);

  Completer<void>? gate;

  @override
  Future<void> flush() async {
    await gate?.future;
    await super.flush();
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  late Directory appDir;
  late db.AppDatabase database;
  late _GatedStudyTimeService studyTime;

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
    // 默认视为已弹出过自动推进询问，避免询问挡住入口导航。
    SharedPreferences.setMockInitialValues({
      'favorite_review_settings_v1': jsonEncode({'hasShownAutoAdvancePrompt': true}),
    });
    appDir = await Directory.systemTemp.createTemp('study-favorite-review-');
    appDataDirectoryOverride = appDir;
    database = db.AppDatabase(
      NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
    );
    studyTime = _GatedStudyTimeService(database);
    AppLogger.instance.clear();
  });

  tearDown(() async {
    await studyTime.dispose();
    await database.close();
    appDataDirectoryOverride = null;
    await appDir.delete(recursive: true);
  });

  /// 两句收藏、一个单词和一个意群，全部已到期。
  Future<void> seedFavorites() async {
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(database)],
    );
    addTearDown(container.dispose);
    final scheduler = container.read(memorySchedulerProvider);
    final now = DateTime.now();
    Future<void> schedule(String namespace, String subjectId) =>
        scheduler.ensureSchedule(
          EnsureMemoryScheduleCommand(
            subject: MemorySubjectRef(
              namespace: namespace,
              subjectId: subjectId,
            ),
            profile: kFsrsDefaultProfileRef,
            occurredAt: now.subtract(const Duration(minutes: 1)),
          ),
        );

    await database
        .into(database.audioItems)
        .insert(
          db.AudioItemsCompanion.insert(
            id: 'entry-audio',
            name: 'Entry Lesson',
            audioPath: const Value('review.m4a'),
            addedDate: now,
            updatedAt: now,
          ),
        );
    for (final index in [0, 1]) {
      await database
          .into(database.bookmarks)
          .insert(
            db.BookmarksCompanion.insert(
              memorySubjectId: Value('s-$index'),
              audioItemId: 'entry-audio',
              sentenceText: 'Sentence number $index.',
              startTime: index * 2.0,
              endTime: index * 2.0 + 1,
              createdAt: now,
              updatedAt: now,
            ),
          );
      await schedule(kSavedSentenceNamespace, 's-$index');
    }
    await database
        .into(database.savedWords)
        .insert(
          db.SavedWordsCompanion.insert(
            word: 'alpha',
            memorySubjectId: const Value('w-alpha'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await schedule(kSavedWordOrPhraseNamespace, 'w-alpha');
    await database
        .into(database.savedSenseGroups)
        .insert(
          db.SavedSenseGroupsCompanion.insert(
            phraseText: 'in the end',
            displayText: 'in the end',
            memorySubjectId: const Value('g-end'),
            createdAt: now,
            updatedAt: now,
          ),
        );
    await schedule(kSavedSenseGroupNamespace, 'g-end');
  }

  Future<void> settle(
    WidgetTester tester, [
    Duration duration = const Duration(milliseconds: 600),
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
    Finder finder,
    String reason,
  ) async {
    for (var i = 0; i < 50 && finder.evaluate().isEmpty; i++) {
      await settle(tester, const Duration(milliseconds: 100));
    }
    expect(finder, findsWidgets, reason: reason);
  }

  /// 启动真实 App；启动任务按路由测试的惯例降级，首页与复习页均走正式路由。
  Future<ProviderContainer> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await settle(tester);
    await pumpFullApp(
      tester,
      overrides: [
        ...fullAppRouteTestStartupOverrides(),
        appDatabaseProvider.overrideWithValue(database),
        learningProgressProvider.overrideWith(
          () => TestLearningProgressNotifier(
            const LearningProgressState(isLoading: false),
          ),
        ),
        mediaPlaybackProvider.overrideWith(_IdleMediaPlayback.new),
        ...studyTimeOverrides(studyTimeService: studyTime),
        dictionaryServiceOverride(),
      ],
    );
    await waitFor(tester, find.byKey(_sentenceCard), '首页应显示收藏句子入口');
    final container = ProviderScope.containerOf(
      tester.element(find.byType(StudyScreen)),
    );
    // 关闭自动播放与 AI 自动查询，避免测试访问音频设备和网络。
    await tester.runAsync(() async {
      await container
          .read(favoriteReviewSettingsProvider.notifier)
          .update(
            container
                .read(favoriteReviewSettingsProvider)
                .copyWith(
                  autoPlayFront: false,
                  autoPlayBack: false,
                  autoShowAiLookup: false,
                ),
          );
      await container
          .read(bookmarkReviewSettingsProvider.notifier)
          .update(
            container
                .read(bookmarkReviewSettingsProvider)
                .copyWith(autoShowAiExplanation: false),
          );
    });
    return container;
  }

  /// 收尾被卡住时退出并立即重新打开，放行后必须看到卡片。
  Future<void> reopenDuringCleanup(
    WidgetTester tester, {
    required Key entry,
    required Key close,
    required Key front,
    required Type screen,
  }) async {
    await tester.tap(find.byKey(entry));
    await waitFor(tester, find.byKey(front), '首次打开应显示卡片');
    final gate = studyTime.gate = Completer<void>();
    await tester.tap(find.byKey(close));
    await settle(tester, const Duration(seconds: 1));
    expect(find.byType(screen), findsNothing);

    await tester.tap(find.byKey(entry));
    await settle(tester);
    studyTime.gate = null;
    gate.complete();
    await waitFor(tester, find.byType(screen), '收尾完成后应打开复习页');
    await settle(tester);
    expect(find.byKey(front), findsOneWidget, reason: '重新打开必须有卡片');
    expect(
      AppLogger.instance.entries.where(
        (entry) => entry.message.contains('load.discarded'),
      ),
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  }

  testWidgets('首页入口：排序、退出后立即重进、评完消失、低于条数隐藏', (tester) async {
    await tester.runAsync(seedFavorites);
    final container = await pumpHome(tester);

    await waitFor(tester, find.byKey(_vocabularyCard), '首页应显示收藏词汇入口');
    expect(
      tester.getTopLeft(find.byKey(_sentenceCard)).dy,
      lessThan(tester.getTopLeft(find.byKey(_vocabularyCard)).dy),
    );
    // 一个单词加一个意群合并为 2。
    final l10n = AppLocalizations.of(tester.element(find.byType(StudyScreen)))!;
    expect(
      find.descendant(
        of: find.byKey(_vocabularyCard),
        matching: find.text(l10n.favoriteVocabularyReviewDueCount(2)),
      ),
      findsOneWidget,
    );

    await reopenDuringCleanup(
      tester,
      entry: _sentenceCard,
      close: const Key('bookmark-review-close'),
      front: const Key('bookmark-review-reveal-zone'),
      screen: BookmarkReviewScreen,
    );
    await tester.tap(find.byKey(const Key('bookmark-review-close')));
    await settle(tester, const Duration(seconds: 1));

    const vocabularyFront = Key('favorite-vocabulary-review-reveal-zone');
    const vocabularyClose = Key('favorite-vocabulary-review-close');
    await reopenDuringCleanup(
      tester,
      entry: _vocabularyCard,
      close: vocabularyClose,
      front: vocabularyFront,
      screen: FavoriteVocabularyReviewScreen,
    );

    // 重新打开的会话可以正常评完，返回后词汇入口消失、句子入口保留。
    for (var i = 0; i < 2; i++) {
      await waitFor(tester, find.byKey(vocabularyFront), '应显示第 ${i + 1} 张');
      await tester.tap(find.byKey(vocabularyFront));
      final good = find.byKey(const Key('flashcard-rating-good'));
      await waitFor(tester, good, '翻面后应显示评分按钮');
      await settle(tester);
      await tester.tap(good);
      await settle(tester, const Duration(seconds: 1));
    }
    await tester.tap(find.byKey(vocabularyClose));
    await settle(tester, const Duration(seconds: 1));
    expect(find.byKey(_vocabularyCard), findsNothing);
    expect(find.byKey(_sentenceCard), findsOneWidget);

    // 到期 2 句，低于设定的 5 条时隐藏。
    final settings = container.read(favoriteReviewSettingsProvider);
    await tester.runAsync(
      () => container
          .read(favoriteReviewSettingsProvider.notifier)
          .update(settings.copyWith(studyPageMinDueCount: 5)),
    );
    await settle(tester);
    expect(find.byKey(_sentenceCard), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await settle(tester);
  });
}
