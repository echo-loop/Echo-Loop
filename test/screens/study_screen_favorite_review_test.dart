import 'dart:async';
import 'dart:convert';

import 'package:echo_loop/database/enums.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/learning_progress.dart';
import 'package:echo_loop/providers/favorite_review_settings_provider.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_session/bookmark_review_provider.dart';
import 'package:echo_loop/providers/learning_session/favorite_review_due_count_provider.dart';
import 'package:echo_loop/providers/learning_session/favorite_vocabulary_review_provider.dart';
import 'package:echo_loop/screens/study_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/study_screen_fixture.dart';

class _FakeBookmarkReview extends BookmarkReview {
  _FakeBookmarkReview(this._initialized);

  final Future<void> _initialized;
  int initializeCalls = 0;

  @override
  BookmarkReviewState build() => const BookmarkReviewState();

  @override
  Future<void> initialize({String? audioItemId}) {
    initializeCalls++;
    return _initialized;
  }
}

class _FakeVocabularyReview extends FavoriteVocabularyReview {
  int initializeCalls = 0;

  @override
  FavoriteVocabularyReviewState build() =>
      const FavoriteVocabularyReviewState();

  @override
  Future<void> initialize() async => initializeCalls++;
}

const _sentenceCard = ValueKey('study-favorite-sentence-review');
const _vocabularyCard = ValueKey('study-favorite-vocabulary-review');

void main() {
  late SharedPreferences prefs;
  const emptyProgress = LearningProgressState(isLoading: false);

  setUp(() async {
    // 默认视为已弹出过自动推进询问，避免询问挡住入口导航；询问本身单独验证。
    SharedPreferences.setMockInitialValues({
      'favorite_review_settings_v1': jsonEncode({'hasShownAutoAdvancePrompt': true}),
    });
    prefs = await SharedPreferences.getInstance();
  });

  testWidgets('待复习依次显示收藏句子、收藏词汇、音视频材料', (tester) async {
    final now = DateTime(2026, 2, 25, 12);
    await tester.pumpWidget(
      createStudyScreenTestWidget(
        prefs: prefs,
        audioItems: [
          AudioItem(
            id: 'audio-1',
            name: 'Review Audio',
            audioPath: 'audios/review.mp3',
            addedDate: now,
          ),
        ],
        progressState: LearningProgressState(
          progressMap: {
            'audio-1': LearningProgress(
              audioItemId: 'audio-1',
              currentStage: LearningStage.review1,
              currentSubStage: SubStageType.blindListen,
              lastStageCompletedAt: now.subtract(const Duration(hours: 24)),
              updatedAt: now,
            ),
          },
          isLoading: false,
        ),
        fixedNow: now,
        recentCompletions: const [],
        sentenceDueLoader: () async => 5,
        vocabularyDueLoader: () async => 3,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ready to Review (3)'), findsOneWidget);
    // 只显示数量，不带单位；读屏仍能读到完整含义。
    for (final (card, title, count) in [
      (_sentenceCard, 'Saved Sentences', '5'),
      (_vocabularyCard, 'Saved Words', '3'),
    ]) {
      Finder inCard(Finder matching) =>
          find.descendant(of: find.byKey(card), matching: matching);
      expect(inCard(find.text(title)), findsOneWidget);
      expect(
        tester.widget<Text>(inCard(find.text(count))).semanticsLabel,
        '$count due for review',
      );
    }
    final sentenceY = tester.getTopLeft(find.byKey(_sentenceCard)).dy;
    final vocabularyY = tester.getTopLeft(find.byKey(_vocabularyCard)).dy;
    final audioY = tester.getTopLeft(find.text('Review Audio')).dy;
    expect(sentenceY, lessThan(vocabularyY));
    expect(vocabularyY, lessThan(audioY));
  });

  testWidgets('没有音视频任务时只显示有到期内容的收藏入口', (tester) async {
    final review = _FakeVocabularyReview();
    await tester.pumpWidget(
      createStudyScreenTestWidget(
        prefs: prefs,
        progressState: emptyProgress,
        recentCompletions: const [],
        vocabularyDueLoader: () async => 2,
        vocabularyReview: review,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('No study tasks yet'), findsNothing);
    expect(find.byKey(_sentenceCard), findsNothing);
    await tester.tap(find.byKey(_vocabularyCard));
    await tester.pumpAndSettle();
    expect(review.initializeCalls, 1);
    expect(find.text('Vocabulary Review Page'), findsOneWidget);
  });

  testWidgets('首次点击收藏句子复习先询问自动推进，选择后再进入复习', (tester) async {
    await prefs.remove('favorite_review_settings_v1');
    final review = _FakeBookmarkReview(Future<void>.value());
    await tester.pumpWidget(
      createStudyScreenTestWidget(
        prefs: prefs,
        progressState: emptyProgress,
        recentCompletions: const [],
        sentenceDueLoader: () async => 1,
        bookmarkReview: review,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_sentenceCard));
    await tester.pumpAndSettle();
    expect(find.text('Auto-advance favorite reviews?'), findsOneWidget);
    expect(review.initializeCalls, 0);

    await tester.tap(find.text('Not Now'));
    await tester.pumpAndSettle();
    expect(review.initializeCalls, 1);
    expect(find.text('Sentence Review Page'), findsOneWidget);
  });

  testWidgets('重复点击只打开一次句子复习', (tester) async {
    final initialized = Completer<void>();
    final review = _FakeBookmarkReview(initialized.future);
    await tester.pumpWidget(
      createStudyScreenTestWidget(
        prefs: prefs,
        progressState: emptyProgress,
        recentCompletions: const [],
        sentenceDueLoader: () async => 1,
        bookmarkReview: review,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_sentenceCard));
    await tester.pump();
    await tester.tap(find.byKey(_sentenceCard));
    initialized.complete();
    await tester.pumpAndSettle();

    expect(review.initializeCalls, 1);
    expect(find.text('Sentence Review Page'), findsOneWidget);
  });

  testWidgets('数量加载完成前不闪现空状态，刷新归零后入口消失', (tester) async {
    final firstLoad = Completer<int>();
    var load = () => firstLoad.future;
    await tester.pumpWidget(
      createStudyScreenTestWidget(
        prefs: prefs,
        progressState: emptyProgress,
        recentCompletions: const [],
        sentenceDueLoader: () => load(),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('No study tasks yet'), findsNothing);

    firstLoad.complete(1);
    await tester.pumpAndSettle();
    expect(find.byKey(_sentenceCard), findsOneWidget);

    load = () async => 0;
    ProviderScope.containerOf(tester.element(find.byType(StudyScreen)))
        .invalidate(favoriteSentenceDueCountProvider);
    await tester.pumpAndSettle();
    expect(find.byKey(_sentenceCard), findsNothing);
    expect(find.text('No study tasks yet'), findsOneWidget);
  });

  testWidgets('句子与词汇各自达到设置数量才显示，修改设置立即生效', (tester) async {
    await tester.pumpWidget(
      createStudyScreenTestWidget(
        prefs: prefs,
        progressState: emptyProgress,
        recentCompletions: const [],
        sentenceDueLoader: () async => 6,
        vocabularyDueLoader: () async => 4,
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(StudyScreen)),
    );
    Future<void> setMinDueCount(int count) async {
      await container
          .read(favoriteReviewSettingsProvider.notifier)
          .update(
            container
                .read(favoriteReviewSettingsProvider)
                .copyWith(studyPageMinDueCount: count),
          );
      await tester.pumpAndSettle();
    }

    await setMinDueCount(20);
    expect(find.byKey(_sentenceCard), findsNothing);
    expect(find.byKey(_vocabularyCard), findsNothing);

    // 合计 10 个也不显示：两类互不累加。
    await setMinDueCount(10);
    expect(find.byKey(_sentenceCard), findsNothing);
    expect(find.byKey(_vocabularyCard), findsNothing);

    await setMinDueCount(5);
    expect(find.byKey(_sentenceCard), findsOneWidget);
    expect(find.byKey(_vocabularyCard), findsNothing);

    await setMinDueCount(1);
    expect(find.byKey(_sentenceCard), findsOneWidget);
    expect(find.byKey(_vocabularyCard), findsOneWidget);
  });
}
