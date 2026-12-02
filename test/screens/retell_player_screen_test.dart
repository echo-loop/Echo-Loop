import 'package:echo_loop/providers/practice_media_split_provider.dart';
import 'package:echo_loop/features/rating_prompt/data/rating_prompt_task_completion_store.dart';
import 'package:echo_loop/features/rating_prompt/rating_prompt_providers.dart';

// 复述播放器页面 Widget 测试
//
// 验证 SegmentedButton 位置和显示模式切换功能。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/intensive_listen_settings.dart'
    show ShadowingControlMode;
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/models/retell_settings.dart';
import 'package:echo_loop/widgets/common/shimmer_placeholder.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/providers/sentence_translation_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session, User;
import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/screens/retell_player_screen.dart';
import 'package:echo_loop/screens/sentence_detail_screen.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/providers/new_user_guide_provider.dart';
import 'package:echo_loop/providers/listening_practice/listening_practice_provider.dart';
import 'package:echo_loop/providers/audio_engine/audio_engine_provider.dart';
import 'package:echo_loop/providers/audio_engine/foreground_audio_engine_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/providers/media_engine/media_sense_group_range_playback.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/providers/learning_session/retell_player_provider.dart';
import 'package:echo_loop/providers/notification_permission_provider.dart';
import 'package:echo_loop/database/daos/bookmark_dao.dart';
import 'package:echo_loop/database/daos/sentence_ai_cache_dao.dart';
import 'package:echo_loop/database/app_database.dart' show Bookmark;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/providers/retell_recording_controller_provider.dart';
import 'package:echo_loop/providers/retell_review_evaluation_provider.dart';
import 'package:echo_loop/providers/sentence_ai_provider.dart';
import 'package:echo_loop/services/notification_permission_service.dart';
import 'package:echo_loop/services/speech_permission_service.dart';
import 'package:echo_loop/services/sentence_ai_api_client.dart';
import 'package:echo_loop/services/audio_playback_service.dart';
import 'package:echo_loop/services/audio_preview_controller.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/features/subscription/providers/subscription_availability.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/widgets/common/countdown_ring.dart';
import 'package:echo_loop/widgets/common/playback_controls.dart';
import 'package:echo_loop/widgets/common/recording_button.dart';
import 'package:echo_loop/widgets/common/masked_sentence_tile.dart';
import 'package:echo_loop/widgets/common/paragraph_sentence_list_card.dart';
import 'package:echo_loop/widgets/study/study_activity_detector.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_riverpod/misc.dart';

import '../helpers/mock_providers.dart';

class _MockCacheDao extends Mock implements SentenceAiCacheDao {}

class _MockApiClient extends Mock implements SentenceAiApiClient {}

class _MockNotificationPermissionService extends Mock
    implements NotificationPermissionService {}

/// 测试用 BookmarkDao
class _TestBookmarkDao implements BookmarkDao {
  @override
  Future<List<Bookmark>> getByAudioId(String audioItemId) async => [];

  @override
  Stream<Set<int>> watchBookmarkedIndices(String audioItemId) =>
      Stream<Set<int>>.value(<int>{});

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return Future<void>.value();
  }
}

/// 录音权限替身：固定为支持录音，不依赖宿主系统。
///
/// 默认实现的 `isSupported` 只认 iOS / macOS / Android，Linux CI 上为 false，
/// 会让页面在 initState 后直接 pop，导致弹窗相关用例找不到控件。
class _FakeSpeechPermissionService implements SpeechPermissionService {
  const _FakeSpeechPermissionService();

  @override
  bool get isSupported => true;

  @override
  Future<SpeechPracticePermissionState> getStatus() async =>
      const SpeechPracticePermissionState(
        microphone: SpeechPracticePermissionStatus.granted,
        speech: SpeechPracticePermissionStatus.granted,
      );

  @override
  Future<SpeechPracticePermissionState> request() async =>
      const SpeechPracticePermissionState(
        microphone: SpeechPracticePermissionStatus.granted,
        speech: SpeechPracticePermissionStatus.granted,
      );

  @override
  Future<void> openAppSettings() async {}
}

class _StaticRetellPlayer extends TestRetellPlayer {
  _StaticRetellPlayer(super.initialState, super.paragraphs, super.keywords);

  @override
  Future<void> startPlaying() async {}
}

class _TrackingRetellPlayer extends _StaticRetellPlayer {
  _TrackingRetellPlayer(super.initialState, super.paragraphs, super.keywords);

  int waitingCalls = 0;
  bool? lastAfterCurrentParagraph;
  bool? lastStopImmediately;

  int seekCalls = 0;
  int? lastSeekGlobalIndex;
  int bookmarkCalls = 0;
  int? lastBookmarkedSentenceIndex;

  @override
  void enterWaitingForUser({
    bool afterCurrentParagraph = false,
    bool stopImmediately = false,
  }) {
    waitingCalls += 1;
    lastAfterCurrentParagraph = afterCurrentParagraph;
    lastStopImmediately = stopImmediately;
  }

  @override
  Future<void> seekToSentence(int globalSentenceIndex) async {
    seekCalls += 1;
    lastSeekGlobalIndex = globalSentenceIndex;
    await super.seekToSentence(globalSentenceIndex);
  }

  @override
  Future<void> toggleBookmark(String audioItemId, Sentence sentence) async {
    bookmarkCalls += 1;
    lastBookmarkedSentenceIndex = sentence.index;
    await super.toggleBookmark(audioItemId, sentence);
  }

  void emit(RetellPlayerState nextState) {
    state = nextState;
  }
}

class _BlockingAudioPlaybackService extends AudioPlaybackService {
  final List<String> playedFiles = [];
  int stopCalls = 0;
  Completer<void>? playCompleter;

  @override
  Future<void> play(String filePath) {
    playedFiles.add(filePath);
    playCompleter = Completer<void>();
    return playCompleter!.future;
  }

  @override
  Future<void> stop() async {
    stopCalls += 1;
    final completer = playCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  @override
  Future<void> dispose() async {
    final completer = playCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }
}

class _RecordingResultRetellController extends TestRetellRecordingController {
  _RecordingResultRetellController(super.initialState);

  @override
  Future<void> stopAndEvaluate({required String referenceText}) async {
    final promptId = state.promptId ?? '';
    state = state.copyWith(phase: RetellRecordingPhase.processing);
    state = state.copyWith(
      phase: RetellRecordingPhase.idle,
      currentAttempt: SpeechPracticeAttempt(
        promptId: promptId,
        filePath: '/tmp/manual-stop-retell.m4a',
        finalTranscript: 'manual stop retell transcript',
        status: SpeechPracticeAttemptStatus.passed,
        score: 0.83,
      ),
      clearPromptId: true,
    );
  }
}

class _TrackingRetellRecordingController extends TestRetellRecordingController {
  _TrackingRetellRecordingController(super.initialState);

  int cancelCalls = 0;
  int startCalls = 0;

  @override
  Future<void> cancelActiveRecording() async {
    cancelCalls += 1;
    await super.cancelActiveRecording();
  }

  @override
  Future<void> startRecording({
    required String promptId,
    required String referenceText,
    Duration? referenceDuration,
  }) async {
    startCalls += 1;
    await super.startRecording(
      promptId: promptId,
      referenceText: referenceText,
      referenceDuration: referenceDuration,
    );
  }
}

/// clearRecording 先置 idle、再等待原生清理（由 [releaseClear] 放行）。
///
/// 复现真实 controller 的时序：idle 先对外可见，清理完成前会跑过若干帧。
class _SlowClearRetellRecordingController
    extends _TrackingRetellRecordingController {
  _SlowClearRetellRecordingController(super.initialState);

  final Completer<void> _clearGate = Completer<void>();

  void releaseClear() {
    if (!_clearGate.isCompleted) _clearGate.complete();
  }

  @override
  Future<void> clearRecording() async {
    await super.clearRecording();
    await _clearGate.future;
  }
}

class _SeenGuideRegistry extends GuideRegistry {
  @override
  Future<bool> isSeen(String flowId) async => true;

  @override
  Future<void> markSeen(String flowId) async {}

  @override
  Future<void> reset(String flowId) async {}
}

/// 可在页面已完成初始化后推送评估状态的测试 controller。
class _ManualRetellReviewController extends RetellReviewEvaluationController {
  @override
  RetellReviewEvaluationState build() => const RetellReviewEvaluationState();

  @override
  void syncAttempt(String? attemptKey) {}

  void emit(RetellReviewEvaluationState next) {
    state = next;
  }
}

/// 看译文模式、复述阶段（系统已自动切到提示档）的播放器状态。
const _translationRetellingState = RetellPlayerState(
  currentParagraphIndex: 0,
  totalParagraphs: 1,
  phase: RetellPhase.retelling,
  displayMode: RetellDisplayMode.keywordsOnly,
  settings: RetellSettings(
    keywordMethod: KeywordMethod.random,
    promptLanguage: RetellPromptLanguage.translation,
  ),
);

Session _session() => Session(
  accessToken: 't',
  tokenType: 'bearer',
  user: const User(
    id: 'u',
    appMetadata: {},
    userMetadata: {},
    aud: 'authenticated',
    createdAt: '2026-07-13T00:00:00.000Z',
  ),
);

/// 已登录且 AI 翻译已解锁。
Future<List<Override>> _translationAvailableOverrides() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return [
    sharedPreferencesProvider.overrideWithValue(prefs),
    isAuthenticatedProvider.overrideWithValue(true),
    supabaseSessionProvider.overrideWithValue(AsyncData<Session?>(_session())),
  ];
}

class _RecordingCompletionStore extends RatingPromptTaskCompletionStore {
  _RecordingCompletionStore(super.preferences);

  final List<DateTime> records = [];

  @override
  Future<bool> recordCompletion(DateTime time) {
    records.add(time);
    return super.recordCompletion(time);
  }
}

void main() {
  /// 创建测试段落
  List<List<Sentence>> createTestParagraphs() {
    return [createTestSentences(count: 3)];
  }

  Widget createTestWidget({
    Locale locale = const Locale('en'),
    RetellPlayerState? playerState,
    RetellRecordingState? recordingState,
    List<List<Sentence>>? paragraphs,
    Map<int, Set<int>>? keywords,
    TestRetellPlayer Function(
      RetellPlayerState initialState,
      List<List<Sentence>> paragraphs,
      Map<int, Set<int>> keywords,
    )?
    playerFactory,
    List<Override> extraOverrides = const [],
    bool startAtHome = false,
  }) {
    final testParagraphs = paragraphs ?? createTestParagraphs();
    final testKeywords = keywords ?? {};
    final initialState =
        playerState ??
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.listening,
          isPlaying: true,
          playingSentenceIndex: 0,
          settings: const RetellSettings(keywordMethod: KeywordMethod.random),
        );

    final router = GoRouter(
      initialLocation: startAtHome ? '/' : '/collections/c1/a1/retell',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () => context.push('/collections/c1/a1/retell'),
                child: const Text('Open player'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/collections/:collectionId/:audioId/retell',
          builder: (context, state) {
            final collectionId = state.pathParameters['collectionId']!;
            final audioId = state.pathParameters['audioId']!;
            return RetellPlayerScreen(
              collectionId: collectionId,
              audioItemId: audioId,
            );
          },
          routes: [
            GoRoute(
              path: 'sentence-detail',
              builder: (context, state) =>
                  const Scaffold(body: Text('Sentence Detail')),
            ),
          ],
        ),
        GoRoute(
          path: '/paywall',
          builder: (context, state) => const Scaffold(body: Text('Paywall')),
        ),
      ],
    );

    return ProviderScope(
      overrides: dedupeOverrides([
        isAuthenticatedProvider.overrideWithValue(true),
        ...learningSettingsOverrides(),
        guideRegistryProvider.overrideWithValue(_SeenGuideRegistry()),
        listeningPracticeProvider.overrideWith(
          () => TestListeningPractice(
            ListeningPracticeState(
              sentences: testParagraphs.expand((p) => p).toList(),
            ),
          ),
        ),
        audioEngineProvider.overrideWith(() => TestAudioEngine()),
        foregroundAudioEngineProvider.overrideWith(
          () => TestForegroundAudioEngine(),
        ),
        mediaEngineProvider.overrideWith(MediaEngine.new),
        learningProgressProvider.overrideWith(
          () => TestLearningProgressNotifier(),
        ),
        learningSessionProvider.overrideWith(() => TestLearningSession()),
        retellPlayerProvider.overrideWith(
          () => (playerFactory ?? TestRetellPlayer.new)(
            initialState,
            testParagraphs,
            testKeywords,
          ),
        ),
        ...studyTimeOverrides(),
        retellRecordingControllerProvider.overrideWith(
          () => TestRetellRecordingController(
            recordingState ?? const RetellRecordingState(),
          ),
        ),
        bookmarkDaoProvider.overrideWithValue(_TestBookmarkDao()),
        speechPermissionServiceProvider.overrideWithValue(
          const _FakeSpeechPermissionService(),
        ),
        sentenceAiNotifierProvider.overrideWithValue(
          SentenceAiNotifier(
            cacheDao: _MockCacheDao(),
            apiClient: _MockApiClient(),
          ),
        ),
        // 视频分栏只需默认尺寸；不全局注入 SharedPreferences，以免改变其他设置的读取来源。
        practiceMediaSplitProvider.overrideWithBuild(
          (ref, notifier) => PracticeMediaSplit.empty,
        ),
        ...extraOverrides,
      ]),
      child: MaterialApp.router(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('zh')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: AppTheme.light(),
        routerConfig: router,
      ),
    );
  }

  group('RetellPlayerScreen — SegmentedButton 位置', () {
    testWidgets('AI 复述评估额度用尽时先提示，确认升级后才进入订阅页', (tester) async {
      final reviewController = _ManualRetellReviewController();
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();

      await tester.pumpWidget(
        createTestWidget(
          extraOverrides: [
            retellReviewEvaluationProvider.overrideWith(() => reviewController),
            subscriptionAvailabilityProvider.overrideWithValue(true),
            subscriptionEntitlementOverride(pro: false),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
        ),
      );
      await tester.pumpAndSettle();

      reviewController.emit(
        const RetellReviewEvaluationState(
          attemptKey: 'retell:a1:0:/tmp/retell-review.m4a',
          phase: RetellReviewEvaluationPhase.failed,
          errorCode: 'quota_exceeded',
          quotaReason: AiQuotaRejectionReason.unsupportedForFreePlan,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text("The free plan doesn't support AI retell review"),
        findsOneWidget,
      );
      expect(find.text('Paywall'), findsNothing);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();
      expect(
        find.text("The free plan doesn't support AI retell review"),
        findsNothing,
      );

      // 用户再次主动评估时仍应可看到提示，而不是被已展示记录静默抑制。
      reviewController.emit(
        const RetellReviewEvaluationState(
          attemptKey: 'retell:a1:0:/tmp/retell-review.m4a',
          phase: RetellReviewEvaluationPhase.loading,
        ),
      );
      reviewController.emit(
        const RetellReviewEvaluationState(
          attemptKey: 'retell:a1:0:/tmp/retell-review.m4a',
          phase: RetellReviewEvaluationPhase.failed,
          errorCode: 'quota_exceeded',
          quotaReason: AiQuotaRejectionReason.unsupportedForFreePlan,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text("The free plan doesn't support AI retell review"),
        findsOneWidget,
      );

      await tester.tap(find.text('Upgrade Now'));
      await tester.pumpAndSettle();
      expect(find.text('Paywall'), findsOneWidget);
    });

    testWidgets('SegmentedButton 存在且位于句子列表之后', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      final segmentedButton = find.byType(SegmentedButton<RetellDisplayMode>);
      expect(segmentedButton, findsOneWidget);
      expect(find.byType(PlaybackControls), findsOneWidget);

      final sentenceCard = find.byType(Card).first;
      final sentenceCardBox = tester.getRect(sentenceCard);
      final segmentedBox = tester.getRect(segmentedButton);

      expect(
        segmentedBox.top,
        greaterThanOrEqualTo(sentenceCardBox.bottom - 1),
        reason: 'SegmentedButton 应位于句子列表卡片下方',
      );
    });

    testWidgets('看译文模式：隐藏/译文/原文三档，复述阶段默认显示译文，原文档附译文', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: _translationRetellingState,
          extraOverrides: [
            ...await _translationAvailableOverrides(),
            sentenceTranslationProvider.overrideWith(
              (ref, target) => Stream.value('译文 ${target.sentenceIndex}'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Partial'), findsNothing);
      expect(
        tester
            .widget<SegmentedButton<RetellDisplayMode>>(
              find.byType(SegmentedButton<RetellDisplayMode>),
            )
            .segments
            .map((segment) => segment.value),
        [
          RetellDisplayMode.hideAll,
          RetellDisplayMode.keywordsOnly,
          RetellDisplayMode.showAll,
        ],
      );
      expect(find.text('Original'), findsOneWidget);
      expect(find.text('Translation'), findsOneWidget);
      expect(find.text('译文 0'), findsOneWidget);
      expect(find.text('sentence'), findsNothing);

      // 原文档：英文正文 + 下方弱化译文。
      await tester.tap(find.text('Original'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('sentence'), findsWidgets);
      expect(find.text('译文 0'), findsOneWidget);

      await tester.tap(find.text('Hidden'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('译文 0'), findsNothing);
      expect(
        tester
            .widget<SegmentedButton<RetellDisplayMode>>(
              find.byType(SegmentedButton<RetellDisplayMode>),
            )
            .selected,
        {RetellDisplayMode.hideAll},
      );
    });

    testWidgets('看英文且可见词关闭：保留全部隐藏/全部显示两档', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            displayMode: RetellDisplayMode.keywordsOnly,
            settings: RetellSettings(keywordMethod: KeywordMethod.off),
          ),
        ),
      );
      await tester.pumpAndSettle();

      SegmentedButton<RetellDisplayMode> segmented() =>
          tester.widget<SegmentedButton<RetellDisplayMode>>(
            find.byType(SegmentedButton<RetellDisplayMode>),
          );
      expect(find.text('Partial'), findsNothing);
      // 复述阶段系统自动切到的提示档，无可见词时按全部隐藏显示。
      expect(segmented().selected, {RetellDisplayMode.hideAll});

      await tester.tap(find.text('Visible'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(segmented().selected, {RetellDisplayMode.showAll});
    });

    testWidgets('看英文全部显示：仅收藏句附译文，隐藏时不显示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            displayMode: RetellDisplayMode.showAll,
            bookmarkedSentenceIndices: {1},
          ),
          extraOverrides: [
            ...await _translationAvailableOverrides(),
            sentenceTranslationProvider.overrideWith(
              (ref, target) => Stream.value('译文 ${target.sentenceIndex}'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('译文 1'), findsOneWidget);
      expect(find.text('译文 0'), findsNothing);
      expect(find.text('译文 2'), findsNothing);

      await tester.tap(find.text('Hidden'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('译文 1'), findsNothing);
    });

    testWidgets('看英文全部显示且未登录：收藏句不附译文', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            displayMode: RetellDisplayMode.showAll,
            bookmarkedSentenceIndices: {1},
          ),
          extraOverrides: [
            isAuthenticatedProvider.overrideWithValue(false),
            supabaseSessionProvider.overrideWithValue(
              const AsyncData<Session?>(null),
            ),
            sentenceTranslationProvider.overrideWith(
              (ref, target) => Stream.value('译文 ${target.sentenceIndex}'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('译文 1'), findsNothing);
      expect(find.text('Sign In'), findsNothing);
    });

    testWidgets('看译文模式：原文切回译文时直接显示译文，不闪骨架', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: _translationRetellingState,
          extraOverrides: [
            ...await _translationAvailableOverrides(),
            sentenceTranslationProvider.overrideWith(
              (ref, target) => Stream.value('译文 ${target.sentenceIndex}'),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('译文 0'), findsOneWidget);

      await tester.tap(find.text('Original'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Translation'));
      await tester.pump();

      // 切回后同一帧即显示译文：译文流在看译文期间保持存活，不重新加载。
      expect(find.byType(ShimmerPlaceholder), findsNothing);
      expect(find.text('译文 0'), findsOneWidget);
    });

    testWidgets('看译文模式未登录：回退看英文并要求登录', (tester) async {
      late TestRetellPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: _translationRetellingState,
          playerFactory: (state, paragraphs, keywords) =>
              player = TestRetellPlayer(state, paragraphs, keywords),
          extraOverrides: [
            isAuthenticatedProvider.overrideWithValue(false),
            supabaseSessionProvider.overrideWithValue(
              const AsyncData<Session?>(null),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(
        player.state.settings.promptLanguage,
        RetellPromptLanguage.original,
      );
      expect(find.text('Sign In'), findsOneWidget);
    });

    testWidgets('看译文额度用尽：保持看译文，字幕位置提示订阅', (tester) async {
      late TestRetellPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: _translationRetellingState,
          playerFactory: (state, paragraphs, keywords) =>
              player = TestRetellPlayer(state, paragraphs, keywords),
          extraOverrides: [
            ...await _translationAvailableOverrides(),
            sentenceTranslationProvider.overrideWith(
              (ref, target) =>
                  Stream.error(const AiFeatureQuotaExceededException()),
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(
        player.state.settings.promptLanguage,
        RetellPromptLanguage.translation,
      );
      expect(
        find.text('Not enough AI credits. Tap to upgrade.'),
        findsNWidgets(3),
      );
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('页面接入学习统计活动检测器', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.byType(StudyActivityDetector), findsOneWidget);
    });

    testWidgets('切换显示模式功能正常', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      // 默认应选中 Visible Only
      expect(find.text('Partial'), findsOneWidget);
      expect(find.text('Visible'), findsOneWidget);
      expect(find.text('Hidden'), findsOneWidget);

      // 点击 Show All
      await tester.tap(find.text('Visible'));
      await tester.pumpAndSettle();

      // 验证选中状态变化（通过 SegmentedButton 的 selected 属性）
      final segmented = tester.widget<SegmentedButton<RetellDisplayMode>>(
        find.byType(SegmentedButton<RetellDisplayMode>),
      );
      expect(segmented.selected, contains(RetellDisplayMode.showAll));
    });

    testWidgets('完成后不再检查学习版通知提示', (tester) async {
      final notificationService = _MockNotificationPermissionService();
      when(() => notificationService.canShowPrompt())
          .thenAnswer((_) async => true);

      final testParagraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: testParagraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        testParagraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
          extraOverrides: [
            notificationPermissionServiceProvider.overrideWithValue(
              notificationService,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      trackingPlayer.emit(
        trackingPlayer.state.copyWith(stepFinished: true, isPlaying: false),
      );
      // 完成态包含循环动画，固定推进即可观察状态更新。
      await tester.pump(const Duration(milliseconds: 700));

      verifyNever(() => notificationService.canShowPrompt());
    });

    testWidgets('正常完成复述后记录任务完成，供评分提醒判断', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _RecordingCompletionStore(
        await SharedPreferences.getInstance(),
      );
      final testParagraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: testParagraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        testParagraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
          startAtHome: true,
          extraOverrides: [
            ratingPromptTaskCompletionStoreProvider.overrideWithValue(store),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();

      trackingPlayer.emit(
        trackingPlayer.state.copyWith(stepFinished: true, isPlaying: false),
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(store.records, isEmpty, reason: '未确认完成对话框前不记录');

      // 步骤完成对话框的主按钮（末步骤为唯一的 FilledButton）。
      await tester.tap(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(FilledButton),
            )
            .last,
      );
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        // 测试环境收尾阶段的 pop 会抛出 GoError，与本断言无关。
        tester.takeException();
      }
      expect(store.records, hasLength(1));
    });

    testWidgets('自由练习完成后记录任务完成，供评分提醒判断', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _RecordingCompletionStore(
        await SharedPreferences.getInstance(),
      );
      final testParagraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: testParagraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        testParagraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
          startAtHome: true,
          extraOverrides: [
            ratingPromptTaskCompletionStoreProvider.overrideWithValue(store),
            learningSessionProvider.overrideWith(
              () => TestLearningSession(
                const LearningSessionState(isFreePlay: true),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();

      trackingPlayer.emit(
        trackingPlayer.state.copyWith(stepFinished: true, isPlaying: false),
      );
      await tester.pump(const Duration(milliseconds: 700));
      expect(store.records, isEmpty, reason: '未确认完成对话框前不记录');

      // 步骤完成对话框的主按钮（末步骤为唯一的 FilledButton）。
      await tester.tap(find.text('Done'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        // 测试环境收尾阶段的 pop 会抛出 GoError，与本断言无关。
        tester.takeException();
      }
      expect(store.records, hasLength(1));
    });

    testWidgets('不同选中态下 SegmentedButton 总宽度保持不变', (tester) async {
      Future<double> pumpAndMeasure(RetellDisplayMode displayMode) async {
        await tester.pumpWidget(
          createTestWidget(
            playerState: RetellPlayerState(
              currentParagraphIndex: 0,
              totalParagraphs: 1,
              phase: RetellPhase.listening,
              isPlaying: true,
              playingSentenceIndex: 0,
              displayMode: displayMode,
              settings: const RetellSettings(
                keywordMethod: KeywordMethod.random,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        return tester
            .getRect(find.byType(SegmentedButton<RetellDisplayMode>))
            .width;
      }

      final keywordsOnlyWidth = await pumpAndMeasure(
        RetellDisplayMode.keywordsOnly,
      );
      final showAllWidth = await pumpAndMeasure(RetellDisplayMode.showAll);
      final hideAllWidth = await pumpAndMeasure(RetellDisplayMode.hideAll);

      expect(showAllWidth, equals(keywordsOnlyWidth));
      expect(hideAllWidth, equals(keywordsOnlyWidth));
    });

    testWidgets('录音和评估控制区位于可见性菜单下方', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            isPlaying: false,
            settings: const RetellSettings(keywordMethod: KeywordMethod.random),
          ),
          playerFactory: _StaticRetellPlayer.new,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final segmentedButton = find.byType(SegmentedButton<RetellDisplayMode>);
      final recordingButton = find.byType(RecordingButton);

      expect(segmentedButton, findsOneWidget);
      expect(recordingButton, findsOneWidget);
      expect(
        tester.getRect(recordingButton).top,
        greaterThan(tester.getRect(segmentedButton).bottom),
      );
    });

    testWidgets('播放前显示先听再复述提示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.listening,
            isPlaying: false,
            settings: const RetellSettings(keywordMethod: KeywordMethod.random),
          ),
          playerFactory: _StaticRetellPlayer.new,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Listen first, then retell'), findsOneWidget);
      expect(find.text('Listen closely...'), findsNothing);
    });

    testWidgets('WaitingForUser 态即使 isPlaying 为 true 也显示播放图标', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.listening,
            isPlaying: true,
            isWaitingForUser: true,
            settings: const RetellSettings(keywordMethod: KeywordMethod.random),
          ),
          playerFactory: _StaticRetellPlayer.new,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.play)),
        findsOneWidget,
      );
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsNothing,
      );
    });

    testWidgets('播放完成后空闲态不显示复述提示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            isPlaying: false,
            settings: const RetellSettings(
              controlMode: ShadowingControlMode.manual,
              keywordMethod: KeywordMethod.random,
            ),
          ),
          playerFactory: _StaticRetellPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Retell what you heard'), findsNothing);
      expect(find.text('Listen closely...'), findsNothing);
    });

    testWidgets('录音中显示录音状态而不显示复述提示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            isPlaying: false,
            settings: const RetellSettings(
              controlMode: ShadowingControlMode.manual,
              keywordMethod: KeywordMethod.random,
            ),
          ),
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.recording,
          ),
          playerFactory: _StaticRetellPlayer.new,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.text('Retell what you heard'), findsNothing);
      expect(find.text('Recording...'), findsOneWidget);
    });

    testWidgets('段间倒计时期间录音按钮可用，主按钮显示暂停与环形倒计时', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            isRetellCountdown: true,
            pauseDuration: const Duration(seconds: 3),
            pauseRemaining: const Duration(seconds: 2),
            settings: const RetellSettings(keywordMethod: KeywordMethod.random),
          ),
          playerFactory: _StaticRetellPlayer.new,
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(RecordingButton), findsOneWidget);
      expect(find.byType(PlaybackCountdownRing), findsOneWidget);
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );
    });

    testWidgets('录音状态下点击主播放按钮先取消录音再继续播放', (tester) async {
      final recordingController = _TrackingRetellRecordingController(
        const RetellRecordingState(
          phase: RetellRecordingPhase.recording,
          promptId: 'retell:a1:0',
        ),
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.listening,
            isPlaying: false,
            playingSentenceIndex: 0,
            settings: const RetellSettings(
              controlMode: ShadowingControlMode.manual,
              keywordMethod: KeywordMethod.random,
            ),
          ),
          playerFactory: _TrackingRetellPlayer.new,
          extraOverrides: [
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.play)),
      );
      await tester.pump();
      await tester.pump();

      expect(recordingController.cancelCalls, 1);
      expect(
        recordingController.state.phase,
        RetellRecordingPhase.idle,
        reason: '点击主播放后录音状态应结束',
      );
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );
    });

    testWidgets('复述录音中点击主播放不会在取消后自动重启录音', (tester) async {
      final recordingController = _TrackingRetellRecordingController(
        const RetellRecordingState(
          phase: RetellRecordingPhase.recording,
          promptId: 'retell:a1:0',
        ),
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            isPlaying: false,
            settings: const RetellSettings(
              controlMode: ShadowingControlMode.auto,
              keywordMethod: KeywordMethod.random,
            ),
          ),
          playerFactory: _TrackingRetellPlayer.new,
          extraOverrides: [
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.play)),
      );
      await tester.pump();
      await tester.pump();

      expect(recordingController.cancelCalls, 1);
      expect(recordingController.state.phase, RetellRecordingPhase.idle);
      expect(recordingController.startCalls, 0);
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );
    });

    // 回归：评估中点主播放重听本段，录音清理期间跑过一帧时，
    // 自动录音抢在原文播放前启动，把原音录了进去。
    testWidgets('评估中点击主播放重听本段，清理录音期间不会自动开始录音', (tester) async {
      final recordingController = _SlowClearRetellRecordingController(
        const RetellRecordingState(
          phase: RetellRecordingPhase.processing,
          promptId: 'retell:a1:0',
        ),
      );
      late _TrackingRetellPlayer player;

      await tester.pumpWidget(
        createTestWidget(
          playerState: RetellPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 1,
            phase: RetellPhase.retelling,
            isPlaying: false,
            settings: const RetellSettings(
              controlMode: ShadowingControlMode.auto,
              keywordMethod: KeywordMethod.random,
            ),
          ),
          playerFactory: (state, paragraphs, keywords) =>
              player = _TrackingRetellPlayer(state, paragraphs, keywords),
          extraOverrides: [
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.play)),
      );
      // 清理尚未完成，先跑几帧，让 idle 触发的 post-frame 回调执行。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      recordingController.releaseClear();
      await tester.pump();
      await tester.pump();

      expect(recordingController.startCalls, 0, reason: '重听原文期间不能开始录音');
      expect(player.state.phase, RetellPhase.listening);

      // 原文播完回到复述阶段，自动录音应恢复。
      player.emit(
        player.state.copyWith(phase: RetellPhase.retelling, isPlaying: false),
      );
      await tester.pump();
      await tester.pump();
      expect(recordingController.startCalls, 1);
    });

    testWidgets('首次评估完成先弹窗，选择保持关闭后才启动倒计时', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          settings: const RetellSettings(keywordMethod: KeywordMethod.random),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = TestRetellRecordingController(
        const RetellRecordingState(phase: RetellRecordingPhase.processing),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.processing,
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();

      recordingController.setState(
        const RetellRecordingState(
          phase: RetellRecordingPhase.idle,
          currentAttempt: SpeechPracticeAttempt(
            promptId: 'retell:a1:0',
            filePath: '/tmp/retell.m4a',
            status: SpeechPracticeAttemptStatus.passed,
            score: 0.8,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Auto-play your recording after retelling?'),
        findsOneWidget,
      );
      expect(player.postEvaluationPauseCalls, 0);

      await tester.tap(find.text('Not Now'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(
        prefs.getBool(LearningSettingsKeys.retellAutoPlaybackPromptShown),
        isTrue,
      );
      expect(
        prefs.getBool(
          LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion,
        ),
        isNull,
      );
      expect(player.postEvaluationPauseCalls, 1);
      expect(player.lastPostEvaluationScore, 0.8);
    });

    testWidgets('全局已开启但未提示过时，首次完成不弹窗且直接自动回听', (tester) async {
      // Bug 1：用户在设置页开了全局开关（autoPlay=true）但 promptShown 仍为 false，
      // 首段完成不应再弹「是否开启」提示，且应直接自动回放。
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final service = _BlockingAudioPlaybackService();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          settings: const RetellSettings(
            keywordMethod: KeywordMethod.random,
            autoPlayRecordingAfterCompletion: true,
          ),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = TestRetellRecordingController(
        const RetellRecordingState(phase: RetellRecordingPhase.processing),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.processing,
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingPreviewProvider.overrideWithValue(
              AudioPreviewController(service: service),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();

      recordingController.setState(
        const RetellRecordingState(
          phase: RetellRecordingPhase.idle,
          currentAttempt: SpeechPracticeAttempt(
            promptId: 'retell:a1:0',
            filePath: '/tmp/retell.m4a',
            finalTranscript: 'retell transcript',
            status: SpeechPracticeAttemptStatus.passed,
            score: 0.8,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 不应弹出首次提示
      expect(
        find.text('Auto-play your recording after retelling?'),
        findsNothing,
      );
      // 直接自动回放，回放结束前不启动倒计时
      expect(service.playedFiles, ['/tmp/retell.m4a']);
      expect(player.postEvaluationPauseCalls, 0);

      service.playCompleter?.complete();
      await tester.pumpAndSettle();

      expect(player.postEvaluationPauseCalls, 1);
    });

    testWidgets('关闭复述评级时显示录音 badge 且段间停顿不传评分', (tester) async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
        LearningSettingsKeys.retellRatingEnabled: false,
      });
      final prefs = await SharedPreferences.getInstance();
      final service = _BlockingAudioPlaybackService();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          settings: const RetellSettings(
            keywordMethod: KeywordMethod.random,
            autoPlayRecordingAfterCompletion: true,
          ),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = TestRetellRecordingController(
        const RetellRecordingState(phase: RetellRecordingPhase.processing),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.processing,
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingPreviewProvider.overrideWithValue(
              AudioPreviewController(service: service),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();

      recordingController.setState(
        const RetellRecordingState(
          phase: RetellRecordingPhase.idle,
          currentAttempt: SpeechPracticeAttempt(
            promptId: 'retell:a1:0',
            filePath: '/tmp/retell.m4a',
            status: SpeechPracticeAttemptStatus.unavailable,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(service.playedFiles, ['/tmp/retell.m4a']);
      expect(find.text('Recording'), findsOneWidget);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
      expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
      expect(player.postEvaluationPauseCalls, 0);

      service.playCompleter?.complete();
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
      expect(player.postEvaluationPauseCalls, 1);
      expect(player.lastPostEvaluationScore, isNull);
    });

    testWidgets('已开启自动回听时 badge 显示停止态，停止后才启动倒计时', (tester) async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final service = _BlockingAudioPlaybackService();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          settings: const RetellSettings(
            keywordMethod: KeywordMethod.random,
            autoPlayRecordingAfterCompletion: true,
          ),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = TestRetellRecordingController(
        const RetellRecordingState(phase: RetellRecordingPhase.processing),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.processing,
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingPreviewProvider.overrideWithValue(
              AudioPreviewController(service: service),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();

      recordingController.setState(
        const RetellRecordingState(
          phase: RetellRecordingPhase.idle,
          currentAttempt: SpeechPracticeAttempt(
            promptId: 'retell:a1:0',
            filePath: '/tmp/retell.m4a',
            finalTranscript: 'retell transcript',
            status: SpeechPracticeAttemptStatus.passed,
            score: 0.72,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(service.playedFiles, ['/tmp/retell.m4a']);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
      expect(find.byIcon(Icons.volume_up_outlined), findsNothing);
      expect(player.postEvaluationPauseCalls, 0);

      await tester.tap(find.byIcon(Icons.stop_rounded));
      await tester.pump();
      await tester.pumpAndSettle();

      expect(service.stopCalls, 1);
      expect(find.byIcon(Icons.volume_up_outlined), findsOneWidget);
      expect(player.postEvaluationPauseCalls, 1);
      expect(player.lastPostEvaluationScore, 0.72);
    });

    testWidgets('手动控制模式下评估完成仍会自动回听录音', (tester) async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final service = _BlockingAudioPlaybackService();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          settings: const RetellSettings(
            keywordMethod: KeywordMethod.random,
            controlMode: ShadowingControlMode.manual,
            autoPlayRecordingAfterCompletion: true,
          ),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = TestRetellRecordingController(
        const RetellRecordingState(phase: RetellRecordingPhase.processing),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.processing,
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingPreviewProvider.overrideWithValue(
              AudioPreviewController(service: service),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();

      recordingController.setState(
        const RetellRecordingState(
          phase: RetellRecordingPhase.idle,
          currentAttempt: SpeechPracticeAttempt(
            promptId: 'retell:a1:0',
            filePath: '/tmp/manual-retell.m4a',
            finalTranscript: 'manual retell transcript',
            status: SpeechPracticeAttemptStatus.passed,
            score: 0.81,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      expect(service.playedFiles, ['/tmp/manual-retell.m4a']);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);

      service.playCompleter?.complete();
      await tester.pumpAndSettle();

      expect(player.postEvaluationPauseCalls, 0);
    });

    testWidgets('用户点击录音按钮停止后仍会自动回听录音', (tester) async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final service = _BlockingAudioPlaybackService();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          settings: const RetellSettings(
            keywordMethod: KeywordMethod.random,
            autoPlayRecordingAfterCompletion: true,
          ),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = _RecordingResultRetellController(
        const RetellRecordingState(
          phase: RetellRecordingPhase.recording,
          promptId: 'retell:a1:0',
        ),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.recording,
            promptId: 'retell:a1:0',
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingPreviewProvider.overrideWithValue(
              AudioPreviewController(service: service),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.byType(RecordingButton));
      await tester.pump();
      await tester.pump();

      expect(service.playedFiles, ['/tmp/manual-stop-retell.m4a']);
      expect(find.byIcon(Icons.stop_rounded), findsOneWidget);
      expect(player.postEvaluationPauseCalls, 0);

      service.playCompleter?.complete();
      await tester.pumpAndSettle();

      expect(player.postEvaluationPauseCalls, 1);
      expect(player.lastPostEvaluationScore, 0.83);
    });

    testWidgets('同一段再次录音完成后仍会自动回听最新录音', (tester) async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final service = _BlockingAudioPlaybackService();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          settings: const RetellSettings(
            keywordMethod: KeywordMethod.random,
            controlMode: ShadowingControlMode.manual,
            autoPlayRecordingAfterCompletion: true,
          ),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = _RecordingResultRetellController(
        const RetellRecordingState(
          phase: RetellRecordingPhase.recording,
          promptId: 'retell:a1:0',
        ),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.recording,
            promptId: 'retell:a1:0',
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingPreviewProvider.overrideWithValue(
              AudioPreviewController(service: service),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();

      // 第一次录音完成并自动回听。
      await tester.tap(find.byType(RecordingButton));
      await tester.pump();
      await tester.pump();
      expect(service.playedFiles, ['/tmp/manual-stop-retell.m4a']);
      service.playCompleter?.complete();
      await tester.pumpAndSettle();

      // 用户不点击主播放按钮，直接开始并停止同一段的第二次录音。
      recordingController.setState(
        const RetellRecordingState(
          phase: RetellRecordingPhase.recording,
          promptId: 'retell:a1:0',
        ),
      );
      await tester.pump();
      await tester.tap(find.byType(RecordingButton));
      await tester.pump();
      await tester.pump();

      expect(service.playedFiles, [
        '/tmp/manual-stop-retell.m4a',
        '/tmp/manual-stop-retell.m4a',
      ]);
    });

    testWidgets('等待态下手动开始录音，完成后仍会自动回听并启动倒计时', (tester) async {
      // Bug：打开设置面板会进入 isWaitingForUser=true，随后直接点录音按钮开始录音，
      // 若不退出等待态，评估完成处理会被 !isWaitingForUser 门控整体跳过 →
      // 不自动回放也不启动倒计时。
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final service = _BlockingAudioPlaybackService();
      final testParagraphs = createTestParagraphs();
      final player = _StaticRetellPlayer(
        RetellPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: testParagraphs.length,
          phase: RetellPhase.retelling,
          // 关键：初始处于等待用户态（模拟刚关闭设置面板）
          isWaitingForUser: true,
          settings: const RetellSettings(
            keywordMethod: KeywordMethod.random,
            autoPlayRecordingAfterCompletion: true,
          ),
        ),
        testParagraphs,
        const {},
      );
      final recordingController = TestRetellRecordingController(
        const RetellRecordingState(phase: RetellRecordingPhase.idle),
      );

      await tester.pumpWidget(
        createTestWidget(
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => player,
          recordingState: const RetellRecordingState(
            phase: RetellRecordingPhase.idle,
          ),
          extraOverrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            initialLearningSettingsProvider.overrideWithValue(
              LearningSettings.fromPrefsSync(prefs),
            ),
            retellRecordingPreviewProvider.overrideWithValue(
              AudioPreviewController(service: service),
            ),
            retellRecordingControllerProvider.overrideWith(
              () => recordingController,
            ),
          ],
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      // 等待态下手动点录音 → 应退出等待态并开始录音
      await tester.tap(find.byType(RecordingButton));
      await tester.pump();

      // 模拟录音自动完成
      recordingController.setState(
        const RetellRecordingState(
          phase: RetellRecordingPhase.idle,
          currentAttempt: SpeechPracticeAttempt(
            promptId: 'retell:a1:0',
            filePath: '/tmp/waiting-start-retell.m4a',
            finalTranscript: 'retell transcript',
            status: SpeechPracticeAttemptStatus.passed,
            score: 0.77,
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 自动回放发生，回放结束前不启动倒计时
      expect(service.playedFiles, ['/tmp/waiting-start-retell.m4a']);
      expect(player.postEvaluationPauseCalls, 0);

      service.playCompleter?.complete();
      await tester.pumpAndSettle();

      expect(player.postEvaluationPauseCalls, 1);
      expect(player.lastPostEvaluationScore, 0.77);
    });

    testWidgets('点击左侧讲解按钮进入详情前会进入 waiting for user', (tester) async {
      final testParagraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: testParagraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        testParagraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          const ValueKey('$kMaskedSentenceExplanationHitAreaKeyPrefix-0'),
        ),
      );
      await tester.pump();

      expect(trackingPlayer.waitingCalls, 1);
      expect(trackingPlayer.lastStopImmediately, true);
      // 讲解入口不触发播放 seek
      expect(trackingPlayer.seekCalls, 0);
    });

    testWidgets('复述长按菜单进入讲解前停止录音并进入等待态', (tester) async {
      final paragraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: paragraphs.length,
        phase: RetellPhase.retelling,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(
          controlMode: ShadowingControlMode.manual,
          keywordMethod: KeywordMethod.random,
        ),
      );
      final player = _TrackingRetellPlayer(initialState, paragraphs, const {});
      final recording = _TrackingRetellRecordingController(
        const RetellRecordingState(
          phase: RetellRecordingPhase.recording,
          promptId: 'retell:a1:0',
        ),
      );
      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: paragraphs,
          playerFactory: (_, __, ___) => player,
          extraOverrides: [
            retellRecordingControllerProvider.overrideWith(() => recording),
          ],
        ),
      );
      // 录音指示器持续动画，按帧建立页面，不等待整页静止。
      await tester.pump();
      await tester.pump(kThemeAnimationDuration);
      await tester.longPress(
        find.byKey(const ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-0')),
      );
      // 只推进菜单进入动画（300ms），不等待录音指示器停止。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(recording.cancelCalls, 0);
      expect(player.waitingCalls, 0);
      await tester.tap(find.byKey(const ValueKey('sentence-menu-explain')));
      await tester.pumpAndSettle();
      expect(player.waitingCalls, 1);
      expect(player.lastStopImmediately, true);
      expect(player.seekCalls, 0);
      expect(recording.cancelCalls, 1);
      expect(recording.startCalls, 0);
      expect(find.text('Sentence Detail'), findsOneWidget);
    });

    testWidgets('纯音频复述详情的播放与高亮来源都使用媒体引擎', (tester) async {
      final testParagraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: testParagraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        testParagraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          const ValueKey('$kMaskedSentenceExplanationHitAreaKeyPrefix-0'),
        ),
      );
      await tester.pumpAndSettle();

      final detailContext = tester.element(find.text('Sentence Detail'));
      final extra = GoRouterState.of(detailContext).extra;
      expect(extra, isA<SentenceDetailArgs>());
      if (extra case final SentenceDetailArgs args) {
        final mediaEngine = ProviderScope.containerOf(detailContext)
            .read(mediaEngineProvider.notifier);
        expect(args.rangePlaybackBuilder, isNotNull);
        expect(
          args.rangePlaybackBuilder!(() => 1.0),
          isA<MediaSenseGroupRangePlayback>(),
        );
        expect(args.wordHighlightSource.audioItemId, 'a1');
        expect(
          args.wordHighlightSource.currentPosition,
          mediaEngine.wordHighlightPosition,
        );
      }
    });

    testWidgets('点击句子正文调用 seekToSentence（不进入讲解页）', (tester) async {
      final testParagraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: testParagraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        testParagraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
        ),
      );
      await tester.pumpAndSettle();

      // 点击第 2 句正文，从该句继续播放。
      await tester.tap(
        find.byKey(const ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-1')),
      );
      await tester.pump();

      expect(trackingPlayer.seekCalls, 1);
      expect(trackingPlayer.lastSeekGlobalIndex, testParagraphs[0][1].index);
    });

    testWidgets('点击右侧收藏按钮直接切换收藏，不进入讲解页', (tester) async {
      final testParagraphs = createTestParagraphs();
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: testParagraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.showAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        testParagraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: testParagraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(
          const ValueKey('$kMaskedSentenceBookmarkHitAreaKeyPrefix-0'),
        ),
      );
      await tester.pump();

      expect(trackingPlayer.bookmarkCalls, 1);
      expect(trackingPlayer.lastBookmarkedSentenceIndex, 0);
      expect(trackingPlayer.waitingCalls, 0);
    });
  });

  group('RetellPlayerScreen — 播放跟随', () {
    testWidgets('播放句切到列表下方时，字幕列表滚动到当前句', (tester) async {
      final paragraphs = [createTestSentences(count: 30)];
      final initialState = RetellPlayerState(
        currentParagraphIndex: 0,
        totalParagraphs: paragraphs.length,
        phase: RetellPhase.listening,
        isPlaying: true,
        playingSentenceIndex: 0,
        displayMode: RetellDisplayMode.hideAll,
        settings: const RetellSettings(keywordMethod: KeywordMethod.random),
      );
      final trackingPlayer = _TrackingRetellPlayer(
        initialState,
        paragraphs,
        const {},
      );

      await tester.pumpWidget(
        createTestWidget(
          playerState: initialState,
          paragraphs: paragraphs,
          playerFactory: (_, __, ___) => trackingPlayer,
        ),
      );
      await tester.pumpAndSettle();

      trackingPlayer.emit(
        trackingPlayer.state.copyWith(playingSentenceIndex: 15),
      );
      await tester.pumpAndSettle();

      final sentenceFinder = find.byWidgetPredicate(
        (w) => w is MaskedSentenceTile && w.sentence.index == 15,
      );
      expect(sentenceFinder, findsOneWidget, reason: '第 15 句应滚动到可见区域');
      final list = tester.getRect(find.byType(ParagraphSentenceListCard));
      final tile = tester.getRect(sentenceFinder);
      expect(tile.top, greaterThanOrEqualTo(list.top));
      expect(tile.bottom, lessThanOrEqualTo(list.bottom));
    });
  });

}
