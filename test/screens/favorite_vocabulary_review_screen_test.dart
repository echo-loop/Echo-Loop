import 'dart:async';

import 'package:echo_loop/services/dictionary/ai_dictionary_source.dart';
import 'package:echo_loop/models/dictionary/dictionary_entry.dart';

import 'package:echo_loop/features/rating_prompt/data/rating_prompt_task_completion_store.dart';
import 'package:echo_loop/features/rating_prompt/rating_prompt_providers.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/media_readiness/media_readiness.dart';
import 'package:echo_loop/features/media_readiness/media_readiness_provider.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_rating.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_model_adapter.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_scheduler_results.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_schedule.dart';
import 'package:echo_loop/features/scheduled_flashcard/domain/review_session_summary.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/user_region/user_region_bootstrapper.dart';
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/dict_entry.dart';
import 'package:echo_loop/models/dictionary/dictionary_lookup_result.dart';
import 'package:echo_loop/models/flashcard_item.dart';
import 'package:echo_loop/models/favorite_review_settings.dart';
import 'package:echo_loop/providers/dictionary/dictionary_registry.dart';
import 'package:echo_loop/providers/dictionary/lookup_controller.dart';
import 'package:echo_loop/providers/favorite_review_settings_provider.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/providers/learning_session/favorite_vocabulary_review_provider.dart';
import 'package:echo_loop/providers/pronunciation/pronunciation_providers.dart';
import 'package:echo_loop/screens/favorite_vocabulary_review_screen.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:echo_loop/widgets/dictionary/local_dict_result_view.dart';
import 'package:echo_loop/widgets/dictionary/subtitle_text_scale.dart';
import 'package:echo_loop/widgets/review/review_completion_summary.dart';
import 'package:echo_loop/widgets/practice/selectable_sentence_text.dart';
import 'package:echo_loop/services/dictionary/dictionary_source.dart';
import 'package:echo_loop/services/dictionary/local_dictionary_source.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/utils/time_format.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_providers.dart';
import '../helpers/toast_helpers.dart';

SavedWord _word(
  String text, {
  required String memorySubjectId,
  String? sentenceText,
}) => SavedWord(
  id: memorySubjectId.hashCode,
  word: text,
  memorySubjectId: memorySubjectId,
  practiceCount: 0,
  totalStudyMs: 0,
  viewedBack: false,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
  sentenceText: sentenceText,
  syncStatus: 0,
);

MemoryRatingPreview _preview(MemoryRating rating, DateTime dueAt) =>
    MemoryRatingPreview(
      scheduleId: 'test-schedule',
      revision: 0,
      rating: rating,
      reviewedAt: DateTime.now().toUtc(),
      dueAt: dueAt,
      interval: dueAt.difference(DateTime.now().toUtc()),
      phase: MemorySchedulePhase.review,
      transition: MemoryModelTransition(
        state: MemoryModelState(version: 1, values: const <String, Object?>{}),
        phase: MemorySchedulePhase.review,
        dueAt: dueAt,
        lastReviewedAt: DateTime.now().toUtc(),
      ),
    );

class _TestFavoriteReviewSettings extends FavoriteReviewSettingsNotifier {
  _TestFavoriteReviewSettings(
    this.showNextReviewTime, {
    this.autoShowAiLookup = false,
    this.showVocabularyOnFront = false,
    this.showWordDefinitionOnFront = false,
  });

  /// 最近一次创建的实例，供测试切换设置。
  static _TestFavoriteReviewSettings? lastCreated;

  final bool showNextReviewTime;
  final bool autoShowAiLookup;
  final bool showVocabularyOnFront;
  final bool showWordDefinitionOnFront;

  @override
  FavoriteReviewSettings build() {
    lastCreated = this;
    return FavoriteReviewSettings(
      showNextReviewTime: showNextReviewTime,
      autoShowAiLookup: autoShowAiLookup,
      showVocabularyOnFront: showVocabularyOnFront,
      showWordDefinitionOnFront: showWordDefinitionOnFront,
    );
  }

  void setAutoShowAiLookup(bool value) {
    state = state.copyWith(autoShowAiLookup: value);
  }
}

/// 正面释义的三种结果：基础词典命中、基础未命中但 AI 有缓存、两者都没有。
enum _WordDefinitionFixture { basicHit, aiCacheHit, miss }

DictionaryEntry _aiEntry(
  String headword,
  String partOfSpeech,
  List<String> translation,
) => DictionaryEntry(
  headword: headword,
  pronunciation: const Pronunciation(uk: '', us: ''),
  meanings: [
    WordMeaning(
      partOfSpeech: partOfSpeech,
      translation: translation,
      definition: 'english gloss',
      usageNote: '',
      examples: const [],
      synonyms: const [],
      antonyms: const [],
    ),
  ],
  commonExpressions: const [],
  wordFamily: const [],
  forms: const [],
  etymology: '',
  learnerTips: const [],
);

/// 基础词典控制器：按场景返回命中或未收录。
/// 记录每次查询的「词|源」与被查询的词，用于验证预热源与词组不查询。
class _FakeBasicLookup extends DictionaryLookupController {
  _FakeBasicLookup(this.fixture);

  final _WordDefinitionFixture fixture;
  static final List<String> builtWords = [];
  static final List<String> requests = [];

  @override
  DictionaryLookupState build(String word, {String? preferredSourceId}) {
    builtWords.add(word);
    requests.add('$word|${preferredSourceId ?? ''}');
    final SourceLookupState state = fixture == _WordDefinitionFixture.basicHit
        ? LookupLoaded(
            LocalDictResult(
              DictEntry(word: word, phonetic: '', translation: 'n. 苹果\nn. 苹果树'),
            ),
          )
        : const LookupNotFound();
    return DictionaryLookupState(
      selectedSourceId: LocalDictionarySource.sourceId,
      bySource: {LocalDictionarySource.sourceId: state},
    );
  }
}

/// AI 查词源：只读缓存按词返回预置条目；统计 lookupStream（网络请求）被调用的次数。
class _FakeAiDictionarySource extends AiDictionarySource {
  _FakeAiDictionarySource(this._cachedEntries)
    : super(
        cacheDao: () => throw UnimplementedError(),
        apiClient: () => throw UnimplementedError(),
      );

  static int networkLookups = 0;

  final Map<String, AiDictionaryEntry> _cachedEntries;

  @override
  Future<AiDictionaryEntry?> readCachedEntry(
    String word, {
    String? targetLanguage,
  }) async => _cachedEntries[word];

  @override
  Stream<DictionaryLookupResult?> lookupStream(
    DictionaryLookupRequest request, {
    CancelToken? cancelToken,
  }) {
    networkLookups++;
    return const Stream.empty();
  }
}

/// 记录后台发音预热与取消，替代真实 TTS 协调器与 CDN 查询。
class _PrewarmRecorder {
  /// 单词发音预热的（词，所有者）记录，用于区分页面窗口与当前卡的预热。
  final List<({String word, Object owner})> wordPrewarms = [];

  /// 例句 CDN 预热的文本与所有者。
  final List<({List<String> texts, Object owner})> sentencePrewarms = [];

  /// 被取消预热的所有者。
  final List<Object> cancelledOwners = [];
}

class _RecordingTextPlaybackController extends TextPlaybackController {
  _RecordingTextPlaybackController(this.recorder);

  final _PrewarmRecorder recorder;

  @override
  TextPlaybackState build() => const TextPlaybackState();

  @override
  Future<void> prewarmWord(String word, {required Object owner}) async {
    recorder.wordPrewarms.add((word: word, owner: owner));
  }

  @override
  Future<void> prewarmText(String text, {required Object owner}) async {
    recorder.wordPrewarms.add((word: text, owner: owner));
  }

  @override
  Future<void> prewarmTexts(
    Iterable<String> texts, {
    required Object owner,
  }) async {
    recorder.sentencePrewarms.add((texts: texts.toList(), owner: owner));
  }

  @override
  void cancelTextPrewarm({required Object owner}) {
    recorder.cancelledOwners.add(owner);
  }

  @override
  Future<AudioPlaybackResult> speakWithResult(
    String text, {
    String? key,
    bool promptIfModelMissing = true,
  }) async => AudioPlaybackResult.completed;
}

class _TestFavoriteVocabularyReview extends FavoriteVocabularyReview {
  _TestFavoriteVocabularyReview({
    this.withSource = false,
    this.vocabulary = 'apple',
    this.upcomingWords = const [],
    this.disposeSessionWaiter,
  });

  final bool withSource;
  final String vocabulary;
  final List<String> upcomingWords;
  final Future<void> Function()? disposeSessionWaiter;

  @override
  FavoriteVocabularyReviewState build() {
    lastCreated = this;
    final now = DateTime.now().toUtc();
    return FavoriteVocabularyReviewState(
      currentCard: FlashcardWordItem(
        savedWord: _word(
          vocabulary,
          memorySubjectId: 'w-1',
          sentenceText: withSource ? 'I ate an apple this morning.' : null,
        ),
      ),
      upcomingCards: [
        for (final word in upcomingWords)
          FlashcardWordItem(savedWord: _word(word, memorySubjectId: 'w-$word')),
      ],
      initialTotal: 1,
      remainingCount: 1,
      preview: MemoryRatingPreviewSet(
        scheduleId: 'test-schedule',
        revision: 1,
        reviewedAt: now,
        again: _preview(
          MemoryRating.again,
          now.add(const Duration(minutes: 9)),
        ),
        hard: _preview(MemoryRating.hard, now.add(const Duration(hours: 1))),
        good: _preview(MemoryRating.good, now.add(const Duration(hours: 3))),
        easy: _preview(MemoryRating.easy, now.add(const Duration(days: 16))),
      ),
    );
  }

  /// 最近一次创建的实例，供测试切换当前卡片。
  static _TestFavoriteVocabularyReview? lastCreated;

  /// 模拟来源句因素材未下载而没有播放。
  void notifySourceAwaitingDownload(String audioItemId) {
    state = state.copyWith(
      sourceDownloadNotice: SourceDownloadNotice(audioItemId),
    );
  }

  /// 切换到另一张单词卡，模拟复习中进入下一张。
  void showCard(String word) {
    state = state.copyWith(
      currentCard: FlashcardWordItem(
        savedWord: _word(word, memorySubjectId: 'w-next'),
      ),
    );
  }

  @override
  Future<void> startCurrentCard() async {}

  @override
  Future<void> replayCurrent() async {
    state = state.copyWith(
      wordPlaybackState: FavoriteVocabularyReviewPlaybackState.playing,
      sourcePlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
    );
  }

  @override
  Future<void> interruptPlayback() async {
    state = state.copyWith(
      wordPlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
      sourcePlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
    );
  }

  @override
  Future<void> toggleSourcePlayback() async {
    state = state.copyWith(
      wordPlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
      sourcePlaybackState:
          state.sourcePlaybackState ==
              FavoriteVocabularyReviewPlaybackState.playing
          ? FavoriteVocabularyReviewPlaybackState.idle
          : FavoriteVocabularyReviewPlaybackState.playing,
    );
  }

  @override
  Future<void> revealBack() async {
    state = state.copyWith(face: FavoriteVocabularyReviewFace.back);
  }

  @override
  Future<void> removeCurrentVocabulary() async {
    state = state.copyWith(
      clearCurrentCard: true,
      completionSummary: const ReviewSessionSummary(),
    );
  }

  @override
  Future<void> disposeSession() async {
    // 页面 dispose 的收尾可能晚于容器释放，此时 notifier 已销毁，不再写 state。
    if (ref.mounted) state = const FavoriteVocabularyReviewState();
    final waiter = disposeSessionWaiter;
    if (waiter != null) await waiter();
  }
}

class _TestLocalDictionarySource extends LocalDictionarySource {
  _TestLocalDictionarySource() : super(MockDictionaryService());

  @override
  Future<DictionaryLookupResult?> lookup(
    DictionaryLookupRequest request, {
    CancelToken? cancelToken,
  }) async => LocalDictResult(
    DictEntry(word: request.word, phonetic: 'x', translation: '释义'),
  );
}

late SharedPreferences _sharedPreferences;

/// 记录任务完成写入，用于断言“正常完成复习才记为任务完成”。
class _RecordingCompletionStore extends RatingPromptTaskCompletionStore {
  _RecordingCompletionStore(super.preferences);

  final List<DateTime> records = [];

  @override
  Future<bool> recordCompletion(DateTime time) {
    records.add(time);
    return super.recordCompletion(time);
  }
}

_RecordingCompletionStore? _lastCompletionStore;

Finder get _favoriteVocabularyReviewPopScope =>
    find.byWidgetPredicate((widget) => widget is PopScope);

Widget _app({
  bool showNextReviewTime = false,
  bool autoShowAiLookup = false,
  bool showVocabularyOnFront = false,
  bool showWordDefinitionOnFront = false,
  _WordDefinitionFixture? wordDefinition,
  bool withSource = false,
  String vocabulary = 'apple',
  List<String> upcomingWords = const [],
  _PrewarmRecorder? prewarmRecorder,
  GoRouter? router,
  Future<void> Function()? disposeSessionWaiter,
  MediaReadiness? sourceReadiness,
}) {
  final child = router == null
      ? MaterialApp(
          locale: const Locale('zh'),
          theme: AppTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: const FavoriteVocabularyReviewScreen(),
        )
      : MaterialApp.router(
          locale: const Locale('zh'),
          theme: AppTheme.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        );
  return ProviderScope(
    overrides: dedupeOverrides([
      favoriteVocabularyReviewProvider.overrideWith(
        () => _TestFavoriteVocabularyReview(
          withSource: withSource,
          vocabulary: vocabulary,
          upcomingWords: upcomingWords,
          disposeSessionWaiter: disposeSessionWaiter,
        ),
      ),
      if (sourceReadiness != null)
        mediaReadinessProvider('audio-1').overrideWithValue(sourceReadiness),
      if (prewarmRecorder != null) ...[
        textPlaybackProvider.overrideWith(
          () => _RecordingTextPlaybackController(prewarmRecorder),
        ),
      ],
      favoriteReviewSettingsProvider.overrideWith(
        () => _TestFavoriteReviewSettings(
          showNextReviewTime,
          autoShowAiLookup: autoShowAiLookup,
          showVocabularyOnFront: showVocabularyOnFront,
          showWordDefinitionOnFront: showWordDefinitionOnFront,
        ),
      ),
      sharedPreferencesProvider.overrideWithValue(_sharedPreferences),
      isAuthenticatedProvider.overrideWithValue(true),
      ratingPromptTaskCompletionStoreProvider.overrideWithValue(
        _lastCompletionStore = _RecordingCompletionStore(_sharedPreferences),
      ),
      userRegionBootstrapProvider.overrideWith(
        (ref) async => const UserRegionBootstrapResult(
          isChinaUser: false,
          source: UserRegionDecisionSource.systemFallback,
          remoteConfig: RemoteConfig.defaults,
        ),
      ),
      localDictionarySourceProvider.overrideWithValue(
        _TestLocalDictionarySource(),
      ),
      if (wordDefinition != null) ...[
        dictionaryLookupControllerProvider.overrideWith2(
          (_) => _FakeBasicLookup(wordDefinition),
        ),
        aiDictionarySourceProvider.overrideWithValue(
          _FakeAiDictionarySource(
            wordDefinition == _WordDefinitionFixture.aiCacheHit
                ? {
                    'apple': _aiEntry('apple', 'n.', ['苹果', '苹果树']),
                    'pear': _aiEntry('pear', 'n.', ['梨']),
                  }
                : const <String, AiDictionaryEntry>{},
          ),
        ),
        dictionaryLookupContextProvider.overrideWith(
          (ref) => const DictionaryLookupContext(targetLanguage: 'zh-CN'),
        ),
      ],
    ]),
    child: child,
  );
}

void main() {
  setUpAll(() async {
    initTimeago();
    SharedPreferences.setMockInitialValues({});
    _sharedPreferences = await SharedPreferences.getInstance();
  });

  testWidgets('front shows title, progress bar and a bottom reveal button', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(find.text('收藏词汇复习'), findsOneWidget);
    expect(
      find.byKey(const Key('favorite-vocabulary-review-progress')),
      findsOneWidget,
    );
    expect(
      find.byKey(const Key('favorite-vocabulary-review-status-bar')),
      findsOneWidget,
    );
    final progressBottom = tester
        .getBottomLeft(
          find.byKey(const Key('favorite-vocabulary-review-progress')),
        )
        .dy;
    final listen = tester.getRect(
      find.byKey(const Key('favorite-vocabulary-review-listen-zone')),
    );
    final reveal = tester.getRect(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    final statusTop = tester
        .getTopLeft(
          find.byKey(const Key('favorite-vocabulary-review-status-bar')),
        )
        .dy;
    expect(listen.top - progressBottom, closeTo(8, 0.1));
    // 翻面按钮与背面评分栏同位：在内容区下方、紧贴状态栏，宽度与内容对齐。
    expect(reveal.top, greaterThan(listen.bottom));
    expect(statusTop - reveal.bottom, closeTo(8, 0.1));
    expect(reveal.width, closeTo(listen.width, 0.1));
    expect(reveal.height, 52);
  });

  testWidgets('front hides vocabulary by default', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(
      find.byKey(const Key('favorite-vocabulary-review-front-word')),
      findsNothing,
    );
  });

  testWidgets('front shows vocabulary in the listen zone when enabled', (
    tester,
  ) async {
    await tester.pumpWidget(_app(showVocabularyOnFront: true));
    await tester.pump();
    final word = find.byKey(const Key('favorite-vocabulary-review-front-word'));
    expect(word, findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('favorite-vocabulary-review-listen-zone')),
        matching: word,
      ),
      findsOneWidget,
    );
    expect(find.text('apple'), findsOneWidget);
  });

  testWidgets('front hides word definition by default', (tester) async {
    await tester.pumpWidget(_app(wordDefinition: _WordDefinitionFixture.miss));
    await tester.pump();
    expect(
      find.byKey(const Key('favorite-vocabulary-review-front-definition')),
      findsNothing,
    );
  });

  testWidgets(
    'front shows the basic dictionary translation of a word when enabled',
    (tester) async {
      await tester.pumpWidget(
        _app(
          showWordDefinitionOnFront: true,
          wordDefinition: _WordDefinitionFixture.basicHit,
        ),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('favorite-vocabulary-review-front-definition')),
        findsOneWidget,
      );
      expect(find.text('n. 苹果\nn. 苹果树'), findsOneWidget);
      expect(
        find.byKey(const Key('favorite-vocabulary-review-front-word')),
        findsNothing,
      );
    },
  );

  testWidgets('front falls back to the AI cache and shows its first meaning', (
    tester,
  ) async {
    _FakeAiDictionarySource.networkLookups = 0;
    await tester.pumpWidget(
      _app(
        showWordDefinitionOnFront: true,
        wordDefinition: _WordDefinitionFixture.aiCacheHit,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('n. 苹果；苹果树'), findsOneWidget);
    expect(_FakeAiDictionarySource.networkLookups, 0);
  });

  testWidgets('front shows nothing and never requests AI without any cache', (
    tester,
  ) async {
    _FakeAiDictionarySource.networkLookups = 0;
    await tester.pumpWidget(
      _app(
        showWordDefinitionOnFront: true,
        wordDefinition: _WordDefinitionFixture.miss,
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(
      find.byKey(const Key('favorite-vocabulary-review-front-definition')),
      findsNothing,
    );
    expect(_FakeAiDictionarySource.networkLookups, 0);
  });

  testWidgets(
    'switching to another word never shows the previous AI cached definition',
    (tester) async {
      _FakeAiDictionarySource.networkLookups = 0;
      await tester.pumpWidget(
        _app(
          showWordDefinitionOnFront: true,
          wordDefinition: _WordDefinitionFixture.aiCacheHit,
        ),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('n. 苹果；苹果树'), findsOneWidget);

      _TestFavoriteVocabularyReview.lastCreated!.showCard('pear');
      await tester.pump();
      await tester.pump();
      expect(find.text('n. 苹果；苹果树'), findsNothing);
      expect(find.text('n. 梨'), findsOneWidget);
      expect(_FakeAiDictionarySource.networkLookups, 0);
    },
  );

  testWidgets('关闭自动 AI 查词时仍预热当前卡与后续卡的单词发音', (tester) async {
    final recorder = _PrewarmRecorder();
    await tester.pumpWidget(
      _app(upcomingWords: const ['pear', 'banana'], prewarmRecorder: recorder),
    );
    await tester.pump();
    expect(
      recorder.wordPrewarms.map((prewarm) => prewarm.word),
      containsAll(['apple', 'pear', 'banana']),
    );
  });

  testWidgets('离开复习页取消后台发音预热', (tester) async {
    final recorder = _PrewarmRecorder();
    await tester.pumpWidget(_app(prewarmRecorder: recorder));
    await tester.pump();
    final cancelCountBeforeLeaving = recorder.cancelledOwners.length;
    final prewarmCountBeforeLeaving = recorder.wordPrewarms.length;
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(
      recorder.cancelledOwners.length,
      greaterThan(cancelCountBeforeLeaving),
    );
    // 会话收尾引起的状态变化不能再发起新的预热。
    expect(recorder.wordPrewarms.length, prewarmCountBeforeLeaving);
  });

  testWidgets('正面即订阅当前卡 AI 查词，不提前查询后续卡', (tester) async {
    _FakeBasicLookup.requests.clear();
    await tester.pumpWidget(
      _app(
        autoShowAiLookup: true,
        wordDefinition: _WordDefinitionFixture.basicHit,
        upcomingWords: const ['pear', 'banana'],
        prewarmRecorder: _PrewarmRecorder(),
      ),
    );
    await tester.pump();
    expect(_FakeBasicLookup.requests, contains('apple|ai'));
    expect(_FakeBasicLookup.requests, isNot(contains('pear|ai')));
    expect(_FakeBasicLookup.requests, isNot(contains('banana|ai')));
  });

  testWidgets('翻面不取消当前卡的预热，切到下一张才结束它', (tester) async {
    final recorder = _PrewarmRecorder();
    await tester.pumpWidget(
      _app(
        autoShowAiLookup: true,
        wordDefinition: _WordDefinitionFixture.basicHit,
        upcomingWords: const ['pear'],
        prewarmRecorder: recorder,
      ),
    );
    await tester.pump();
    await tester.pump();
    final screenOwner = recorder.wordPrewarms.first.owner;
    final cardOwner = recorder.wordPrewarms
        .firstWhere((prewarm) => !identical(prewarm.owner, screenOwner))
        .owner;

    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();
    await tester.pump();
    expect(recorder.cancelledOwners, isNot(contains(cardOwner)));

    _TestFavoriteVocabularyReview.lastCreated!.showCard('pear');
    await tester.pump();
    await tester.pump();
    expect(recorder.cancelledOwners, contains(cardOwner));
    expect(recorder.cancelledOwners, isNot(contains(screenOwner)));
  });

  testWidgets('turning on auto AI lookup prewarms the current word', (
    tester,
  ) async {
    _FakeBasicLookup.requests.clear();
    await tester.pumpWidget(
      _app(wordDefinition: _WordDefinitionFixture.basicHit),
    );
    await tester.pump();
    expect(_FakeBasicLookup.requests, isNot(contains('apple|ai')));

    _TestFavoriteReviewSettings.lastCreated!.setAutoShowAiLookup(true);
    await tester.pump();
    expect(_FakeBasicLookup.requests, contains('apple|ai'));
  });

  testWidgets('front word definition ignores phrases and never looks them up', (
    tester,
  ) async {
    _FakeBasicLookup.builtWords.clear();
    await tester.pumpWidget(
      _app(
        vocabulary: 'apple pie',
        showWordDefinitionOnFront: true,
        wordDefinition: _WordDefinitionFixture.basicHit,
      ),
    );
    await tester.pump();
    expect(
      find.byKey(const Key('favorite-vocabulary-review-front-definition')),
      findsNothing,
    );
    expect(_FakeBasicLookup.builtWords, isNot(contains('apple pie')));
  });

  testWidgets('front playback icon uses brand color and fills while playing', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    final theme = Theme.of(
      tester.element(
        find.byKey(const Key('favorite-vocabulary-review-listen-zone')),
      ),
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.volume_up_rounded)).color,
      theme.colorScheme.onPrimaryContainer,
    );

    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-listen-zone')),
    );
    await tester.pump();
    expect(
      tester.widget<Icon>(find.byIcon(Icons.volume_up_rounded)).color,
      theme.colorScheme.onPrimary,
    );
  });

  testWidgets('取消最后一个收藏词汇后显示完成摘要，并记为任务完成', (tester) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    expect(_lastCompletionStore!.records, isEmpty);

    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-unsave')),
    );
    await tester.pump();

    expect(find.byType(ReviewCompletionSummary), findsOneWidget);
    expect(_lastCompletionStore!.records, hasLength(1));
  });

  testWidgets('back groups vocabulary playback separately from unsave', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    final playback = find.byKey(
      const Key('favorite-vocabulary-review-word-playback'),
    );
    final unsave = find.byKey(const Key('favorite-vocabulary-review-unsave'));
    expect(playback, findsOneWidget);
    expect(unsave, findsOneWidget);
    expect(
      tester.getSize(playback).height,
      lessThanOrEqualTo(tester.getSize(unsave).height),
    );
    expect(
      tester.getTopRight(playback).dx,
      lessThan(tester.getTopLeft(unsave).dx),
    );
    expect(
      tester.getTopRight(unsave).dx,
      closeTo(
        tester
            .getTopRight(
              find.byKey(const Key('favorite-vocabulary-review-progress')),
            )
            .dx,
        0.1,
      ),
    );
    expect(tester.getSize(playback).width, lessThan(200));
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-back-word')),
    );
    await tester.pump();
    final theme = Theme.of(tester.element(playback));
    expect(
      tester.widget<Icon>(find.byIcon(Icons.volume_up_outlined)).color,
      theme.colorScheme.primary,
    );
  });

  testWidgets('long vocabulary stays inline and wraps without overflow', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _app(vocabulary: 'a tendency towards something remarkably memorable'),
    );
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    final word = tester.widget<Text>(
      find.byKey(const Key('favorite-vocabulary-review-back-word')),
    );
    expect(word.softWrap, isTrue);
    var hasInlinePlayback = false;
    word.textSpan?.visitChildren((span) {
      if (span is WidgetSpan && span.alignment == PlaceholderAlignment.middle) {
        hasInlinePlayback = true;
      }
      return true;
    });
    expect(hasInlinePlayback, isTrue);
    expect(
      find.byKey(const Key('favorite-vocabulary-review-word-playback')),
      findsOneWidget,
    );

    final playback = find.byKey(
      const Key('favorite-vocabulary-review-word-playback'),
    );
    final theme = Theme.of(tester.element(playback));
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-back-word')),
    );
    await tester.pump();
    expect(
      tester.widget<Icon>(find.byIcon(Icons.volume_up_outlined)).color,
      theme.colorScheme.primary,
    );
  });

  testWidgets(
    'close falls back to favorites when the review route cannot pop',
    (tester) async {
      final disposeGate = Completer<void>();
      addTearDown(() {
        if (!disposeGate.isCompleted) disposeGate.complete();
      });
      final router = GoRouter(
        initialLocation: '/favorite-vocabulary-review',
        routes: [
          GoRoute(
            path: '/favorites',
            builder: (context, state) =>
                const Scaffold(body: Text('Favorites')),
          ),
          GoRoute(
            path: '/favorite-vocabulary-review',
            builder: (context, state) => const FavoriteVocabularyReviewScreen(),
            onExit: (_, __) async {
              await disposeGate.future;
              return true;
            },
          ),
        ],
      );
      await tester.pumpWidget(
        _app(router: router, disposeSessionWaiter: () => disposeGate.future),
      );
      await tester.pump();

      await tester.tap(
        find.byKey(const Key('favorite-vocabulary-review-close')),
      );
      await tester.pump();

      expect(find.byType(ReviewCompletionSummary), findsNothing);

      disposeGate.complete();
      await tester.pumpAndSettle();

      expect(router.state.uri.path, '/favorites');
      expect(find.text('Favorites'), findsOneWidget);
      expect(find.text('本次复习已没有收藏词汇。'), findsNothing);
    },
  );

  testWidgets('native route pop stays enabled while dictionary is closed', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    expect(
      tester.widget<PopScope>(_favoriteVocabularyReviewPopScope).canPop,
      isTrue,
    );
  });

  testWidgets('status bar stays at the bottom on both card faces', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    final status = find.byKey(
      const Key('favorite-vocabulary-review-status-bar'),
    );
    expect(
      tester.getTopLeft(status).dy,
      greaterThan(
        tester
            .getBottomLeft(
              find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
            )
            .dy,
      ),
    );

    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();
    expect(status, findsOneWidget);
    expect(
      tester.getTopLeft(status).dy,
      greaterThan(
        tester
            .getBottomLeft(
              find.byKey(const Key('favorite-vocabulary-review-back-word')),
            )
            .dy,
      ),
    );
  });

  testWidgets(
    'upper zone replays and lower zone reveals the word and ratings',
    (tester) async {
      await tester.pumpWidget(_app());
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('favorite-vocabulary-review-listen-zone')),
      );
      await tester.pump();
      expect(find.text('正在播放'), findsOneWidget);

      await tester.tap(
        find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
      );
      await tester.pump();
      expect(
        find.byKey(const Key('favorite-vocabulary-review-back-word')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('favorite-vocabulary-review-word-speak')),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('favorite-vocabulary-review-ai-toggle')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('flashcard-rating-again')), findsOneWidget);
      expect(find.byKey(const Key('flashcard-rating-good')), findsOneWidget);
      expect(find.byKey(const Key('flashcard-rating-easy')), findsOneWidget);
      expect(find.textContaining('后'), findsNothing);
    },
  );

  testWidgets('rating previews show relative future times when enabled', (
    tester,
  ) async {
    await tester.pumpWidget(_app(showNextReviewTime: true));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    expect(find.text('9分钟后'), findsOneWidget);
    expect(find.text('3小时后'), findsOneWidget);
    expect(find.text('16天后'), findsOneWidget);
  });

  testWidgets('自动显示 AI 查词开启时翻面自动展示 AI 结果', (tester) async {
    await tester.pumpWidget(_app(autoShowAiLookup: true));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    expect(
      find.byKey(const Key('favorite-vocabulary-review-ai-toggle')),
      findsOneWidget,
    );
    expect(find.text('AI 查词'), findsOneWidget);
    expect(find.text('查看智能释义与例句'), findsNothing);
  });

  testWidgets('自动显示 AI 查词关闭时翻面保持折叠', (tester) async {
    await tester.pumpWidget(_app(autoShowAiLookup: false));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == '显示 AI 查词' &&
            widget.properties.toggled == false,
      ),
      findsOneWidget,
    );
  });

  testWidgets('来源句、来源材料和 AI 查词入口使用分组内容层级', (tester) async {
    await tester.pumpWidget(_app(withSource: true));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    expect(find.text('来源句子'), findsNothing);
    expect(
      find.byKey(const Key('favorite-vocabulary-review-source')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('favorite-vocabulary-review-source')),
        matching: find.byIcon(Icons.chevron_right_rounded),
      ),
      findsNothing,
    );
    expect(
      find.byKey(const Key('favorite-vocabulary-review-ai-toggle')),
      findsOneWidget,
    );
    expect(find.byType(SelectableSentenceText), findsOneWidget);
    expect(
      find.byKey(const Key('favorite-vocabulary-review-source-play')),
      findsNothing,
    );
    expect(
      find.byKey(const Key('favorite-vocabulary-review-source-playback')),
      findsOneWidget,
    );
  });

  testWidgets('学习内容字号放大时，背面词典结果的主题文字同比放大', (tester) async {
    await _sharedPreferences.setInt('subtitle_font_size_percent', 150);
    addTearDown(() => _sharedPreferences.remove('subtitle_font_size_percent'));
    await tester.pumpWidget(_app());
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pumpAndSettle();

    final scopeContext = tester.element(find.byType(SubtitleTextScale).first);
    final outer = Theme.of(scopeContext).textTheme.bodyMedium?.fontSize;
    final inner = Theme.of(tester.element(find.byType(LocalDictResultView)))
        .textTheme
        .bodyMedium
        ?.fontSize;
    expect(outer, isNotNull);
    expect(inner, closeTo(outer! * 1.5, 0.01));
  });

  testWidgets('来源句播放控件位于评分栏上方并切换播放与停止图标', (tester) async {
    await tester.pumpWidget(_app(withSource: true));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    final theme = Theme.of(
      tester.element(
        find.byKey(const Key('favorite-vocabulary-review-source-playback')),
      ),
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.play_arrow_rounded)).color,
      theme.colorScheme.onSurfaceVariant,
    );
    final playback = find.byKey(
      const Key('favorite-vocabulary-review-source-playback'),
    );
    final ratings = find.byKey(
      const Key('favorite-vocabulary-review-rating-bar'),
    );
    final status = find.byKey(
      const Key('favorite-vocabulary-review-status-bar'),
    );
    expect(tester.getSize(playback).height, 44);
    expect(tester.getSize(playback).width, tester.getSize(ratings).width);
    expect(
      tester.getTopLeft(ratings).dy - tester.getBottomLeft(playback).dy,
      closeTo(8, 0.1),
    );
    expect(
      tester.getTopLeft(status).dy - tester.getBottomLeft(ratings).dy,
      closeTo(8, 0.1),
    );

    await tester.tap(
      find.byKey(
        const Key('favorite-vocabulary-review-source-playback-toggle'),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.stop_rounded)).color,
      theme.colorScheme.primary,
    );

    await tester.tap(
      find.byKey(
        const Key('favorite-vocabulary-review-source-playback-toggle'),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.play_arrow_rounded)).color,
      theme.colorScheme.onSurfaceVariant,
    );
  });

  testWidgets('来源句素材未下载时提示点击下载，再次播放会再次提示', (tester) async {
    await tester.pumpWidget(
      _app(withSource: true, sourceReadiness: const MediaNotDownloaded()),
    );
    await tester.pump();
    for (var i = 0; i < 2; i++) {
      _TestFavoriteVocabularyReview.lastCreated!.notifySourceAwaitingDownload(
        'audio-1',
      );
      await pumpUntilToast(tester, '素材未下载，点击此处下载');
      await dismissToasts(tester);
      expect(appToastFinder, findsNothing);
    }
  });

  testWidgets('词汇和来源句播放互相抢占但不联动图标状态', (tester) async {
    await tester.pumpWidget(_app(withSource: true));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-word-speak')),
    );
    await tester.pump();
    expect(find.byIcon(Icons.play_arrow_rounded), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
    final theme = Theme.of(
      tester.element(
        find.byKey(const Key('favorite-vocabulary-review-back-word')),
      ),
    );
    expect(
      tester.widget<Icon>(find.byIcon(Icons.volume_up_outlined)).color,
      theme.colorScheme.primary,
    );

    await tester.tap(
      find.byKey(
        const Key('favorite-vocabulary-review-source-playback-toggle'),
      ),
    );
    await tester.pump();
    expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
    expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
    expect(
      tester.widget<Icon>(find.byIcon(Icons.volume_up_outlined)).color,
      theme.colorScheme.onSurfaceVariant,
    );
  });

  testWidgets('背面内容与进度条及评分栏左右对齐', (tester) async {
    await tester.pumpWidget(_app(withSource: true));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    final progress = tester.getTopLeft(
      find.byKey(const Key('favorite-vocabulary-review-progress')),
    );
    final source = tester.getTopLeft(
      find.byKey(const Key('favorite-vocabulary-review-source')),
    );
    final ratingBar = tester.getTopLeft(
      find.byKey(const Key('favorite-vocabulary-review-rating-bar')),
    );

    expect(source.dx, progress.dx);
    expect(ratingBar.dx, progress.dx);
  });

  testWidgets('宽屏背面整页限宽居中，评分按钮不随窗口拉高', (tester) async {
    await tester.binding.setSurfaceSize(const Size(2000, 1200));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(_app(withSource: true));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
    );
    await tester.pump();

    final progress = tester.getRect(
      find.byKey(const Key('favorite-vocabulary-review-progress')),
    );
    final ratingBar = tester.getRect(
      find.byKey(const Key('favorite-vocabulary-review-rating-bar')),
    );
    expect(progress.center.dx, closeTo(1000, 0.5));
    expect(ratingBar.width, lessThanOrEqualTo(720));
    expect(ratingBar.left, progress.left);
    expect(
      tester.getSize(find.byKey(const Key('flashcard-rating-good'))).height,
      lessThanOrEqualTo(80),
    );
  });

  testWidgets(
    'back has a trailing unsave action that removes the current card',
    (tester) async {
      await tester.pumpWidget(_app());
      await tester.pump();
      await tester.tap(
        find.byKey(const Key('favorite-vocabulary-review-reveal-zone')),
      );
      await tester.pump();

      final action = find.byKey(const Key('favorite-vocabulary-review-unsave'));
      expect(action, findsOneWidget);
      expect(
        find.descendant(of: action, matching: find.text('取消收藏')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: action, matching: find.byIcon(Icons.bookmark)),
        findsOneWidget,
      );

      await tester.tap(action);
      await tester.pump();
      expect(find.byType(ReviewCompletionSummary), findsOneWidget);
      expect(find.text('本次复习已没有收藏词汇。'), findsNothing);
    },
  );

  testWidgets('settings opens the shared sheet with vocabulary controls', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump();

    await tester.tap(
      find.byKey(const Key('favorite-vocabulary-review-settings')),
    );
    await tester.pumpAndSettle();

    expect(find.text('显示下次复习时间'), findsOneWidget);
    expect(find.text('复习顺序'), findsOneWidget);
    expect(find.text('收藏词汇复习'), findsNWidgets(2));
    expect(find.text('自动显示 AI 讲解'), findsOneWidget);
    expect(find.text('正面显示词汇'), findsOneWidget);
    expect(find.text('收藏句子复习'), findsOneWidget);

    final toggle = find.byKey(
      const Key('favorite-review-show-vocabulary-on-front'),
    );
    final switchControl = find.descendant(
      of: toggle,
      matching: find.byType(Switch),
    );
    expect(tester.widget<Switch>(switchControl).value, isFalse);
    await tester.ensureVisible(switchControl);
    await tester.tap(switchControl);
    await tester.pump();
    expect(tester.widget<Switch>(switchControl).value, isTrue);
  });
}
