import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/rating_prompt/data/rating_prompt_task_completion_store.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/features/rating_prompt/rating_prompt_providers.dart';

// 精听播放器页面测试
import 'dart:async';

import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echo_loop/features/dictation/domain/sentence_practice_mode.dart';
import 'package:echo_loop/features/dictation/widgets/dictation_practice_view.dart';
import 'package:echo_loop/features/dictation/widgets/sentence_practice_mode_button.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/intensive_listen_settings.dart';
import 'package:echo_loop/models/media_intensive_listen_startup.dart';
import 'package:echo_loop/models/media_load_result.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/screens/intensive_listen_player_screen.dart';
import 'package:echo_loop/providers/practice_media_split_provider.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/providers/learning_session/intensive_listen_player_provider.dart';
import 'package:echo_loop/providers/sentence_ai_provider.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/widgets/dialogs/unclear_auto_save_dialog.dart';
import 'package:echo_loop/database/app_database.dart' show AudioItem, Bookmark;
import 'package:echo_loop/database/daos/audio_item_dao.dart';
import 'package:echo_loop/database/daos/bookmark_dao.dart';

import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/services/sentence_ai_api_client.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/common/bookmark_toggle_row.dart';
import 'package:echo_loop/widgets/common/countdown_ring.dart';
import 'package:echo_loop/widgets/common/playback_controls.dart';
import 'package:echo_loop/widgets/common/capsule_selector.dart';
import 'package:echo_loop/widgets/practice/sentence_annotation_card.dart';
import 'package:echo_loop/widgets/practice/sentence_explanation_view.dart';
import 'package:echo_loop/widgets/practice/practice_normal_mode_view.dart';
import 'package:flutter_riverpod/misc.dart';

import '../helpers/mock_providers.dart';
import '../helpers/toast_helpers.dart';

class _MockApiClient extends Mock implements SentenceAiApiClient {}

/// 返回 [finder] 唯一命中节点的祖先中处于 ignoring 状态的 IgnorePointer。
List<IgnorePointer> _ignoringAncestors(WidgetTester tester, Finder finder) {
  final result = <IgnorePointer>[];
  tester.element(finder).visitAncestorElements((ancestor) {
    final widget = ancestor.widget;
    if (widget is IgnorePointer && widget.ignoring) result.add(widget);
    return true;
  });
  return result;
}

/// 测试用 BookmarkDao
class _TestBookmarkDao implements BookmarkDao {
  _TestBookmarkDao({List<Bookmark> bookmarks = const []})
    : _bookmarks = bookmarks;

  final List<Bookmark> _bookmarks;

  @override
  Future<List<Bookmark>> getByAudioId(String audioItemId) async => _bookmarks;

  /// 测试不解析字幕：第 n 条收藏视为第 n 句。
  Set<int> get _indices => {for (var i = 0; i < _bookmarks.length; i++) i};

  @override
  Future<Set<int>> getBookmarkedIndices(String audioItemId) async => _indices;

  @override
  Stream<Set<int>> watchBookmarkedIndices(String audioItemId) =>
      Stream<Set<int>>.value(_indices);

  @override
  dynamic noSuchMethod(Invocation invocation) {
    return Future<void>.value();
  }
}

class _TestAudioItemDao implements AudioItemDao {
  @override
  Future<AudioItem?> getById(String id) async => null;

  @override
  Future<String?> getTranscriptSrt(String audioItemId) async => null;

  @override
  Future<void> updateWordTimestamps(String audioItemId, String? json) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}

class _RecordingIntensiveListenPlayer extends TestIntensiveListenPlayer {
  _RecordingIntensiveListenPlayer(super.initialState, super.testSentences);

  int pauseCalls = 0;
  int resumeCalls = 0;
  int replayInDetailsCalls = 0;
  int replayDuringCountdownCalls = 0;
  int blindWaitCalls = 0;
  int goToNextCalls = 0;
  int goToPreviousCalls = 0;
  int goToSentenceCalls = 0;
  int startPlayingCalls = 0;

  @override
  Future<void> startPlaying() async {
    startPlayingCalls += 1;
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
    await super.pause();
  }

  @override
  Future<void> resume() async {
    resumeCalls += 1;
    await super.resume();
  }

  @override
  Future<void> replayInAnnotationMode() async {
    replayInDetailsCalls += 1;
    await super.replayInAnnotationMode();
  }

  @override
  Future<void> replayDuringCountdown() async {
    replayDuringCountdownCalls += 1;
    await super.replayDuringCountdown();
  }

  @override
  void enterWaitingForUserInBlindMode() {
    blindWaitCalls += 1;
    super.enterWaitingForUserInBlindMode();
  }

  @override
  Future<void> goToNext() async {
    goToNextCalls += 1;
    await super.goToNext();
  }

  @override
  Future<void> goToPrevious() async {
    goToPreviousCalls += 1;
    await super.goToPrevious();
  }

  @override
  Future<void> goToSentence(int index) async {
    goToSentenceCalls += 1;
    if (index < 0 || index >= state.totalSentences) return;
    state = state.copyWith(
      currentSentenceIndex: index,
      currentPlayCount: 1,
      isAnnotationMode: false,
      annotationState: null,
      isTextRevealed: false,
      isCurrentSentenceAutoMarked: false,
    );
  }

  void emit(IntensiveListenState nextState) {
    state = nextState;
  }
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

/// 记录完成弹窗前后对页面学习计时的暂停与恢复调用。
class _StudySessionRecordingPlayer extends TestIntensiveListenPlayer {
  _StudySessionRecordingPlayer(super.initialState, super.testSentences);

  final List<String> studySessionEvents = [];

  @override
  void pauseStudySession() => studySessionEvents.add('pause');

  @override
  void resumeStudySession() => studySessionEvents.add('resume');
}

void main() {
  /// 创建测试用的精听状态
  IntensiveListenState createPlayerState({
    int currentSentenceIndex = 0,
    int totalSentences = 5,
    int currentPlayCount = 1,
    IntensiveListenSettings settings = const IntensiveListenSettings(),
    bool isPlaying = true,
    bool isAnnotationMode = false,
    bool isTextRevealed = false,
    bool isPauseBetweenPlays = false,
    bool isPauseBetweenSentences = false,
    Duration pauseRemaining = Duration.zero,
    Duration pauseDuration = Duration.zero,
    Set<int> difficultSentences = const {},
    bool isCurrentSentenceAutoMarked = false,
    bool isCountdownPaused = false,
    bool isCountdownFastForward = false,
    bool hasVideo = false,
  }) {
    return IntensiveListenState(
      currentSentenceIndex: currentSentenceIndex,
      totalSentences: totalSentences,
      currentPlayCount: currentPlayCount,
      settings: settings,
      isPlaying: isPlaying,
      isAnnotationMode: isAnnotationMode,
      isTextRevealed: isTextRevealed,
      isPauseBetweenPlays: isPauseBetweenPlays,
      isPauseBetweenSentences: isPauseBetweenSentences,
      pauseRemaining: pauseRemaining,
      pauseDuration: pauseDuration,
      difficultSentences: difficultSentences,
      isCurrentSentenceAutoMarked: isCurrentSentenceAutoMarked,
      isCountdownPaused: isCountdownPaused,
      isCountdownFastForward: isCountdownFastForward,
      hasVideo: hasVideo,
    );
  }

  Widget createTestWidget({
    Locale locale = const Locale('en'),
    IntensiveListenState? playerState,
    LearningSessionState? sessionState,
    _TestBookmarkDao? bookmarkDao,
    List<Override> extraOverrides = const [],
    bool startAtHome = false,
    bool unclearReminderShown = true,
    bool showPlaybackSpeedButton = false,
    MediaIntensiveListenStartup? mediaStartup,
    TestIntensiveListenPlayer Function(
      IntensiveListenState initialState,
      List<Sentence> sentences,
    )?
    playerFactory,
  }) {
    final sentences = createTestSentences(count: 5);
    final initialPlayerState = playerState ?? createPlayerState();

    final router = GoRouter(
      initialLocation: startAtHome
          ? '/'
          : '/collections/col-1/test-1/intensive-listen',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () =>
                    context.push('/collections/col-1/test-1/intensive-listen'),
                child: const Text('Open player'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/collections/:collectionId/:audioId/intensive-listen',
          builder: (context, state) {
            final collectionId = state.pathParameters['collectionId']!;
            final audioId = state.pathParameters['audioId']!;
            return IntensiveListenPlayerScreen(
              collectionId: collectionId,
              audioItemId: audioId,
              mediaStartup: mediaStartup,
            );
          },
        ),
      ],
    );

    return ProviderScope(
      overrides: dedupeOverrides([
        isAuthenticatedProvider.overrideWithValue(true),
        analyticsOverride(),
        ...studyTimeOverrides(),
        ...learningSettingsOverrides(
          unclearAutoSaveReminderShown: unclearReminderShown,
          showPlaybackSpeedButton: showPlaybackSpeedButton,
        ),
        learningProgressProvider.overrideWith(
          () => TestLearningProgressNotifier(),
        ),
        learningSessionProvider.overrideWith(
          () =>
              TestLearningSession(sessionState ?? const LearningSessionState()),
        ),
        intensiveListenPlayerProvider.overrideWith(
          () =>
              playerFactory?.call(initialPlayerState, sentences) ??
              TestIntensiveListenPlayer(initialPlayerState, sentences),
        ),
        bookmarkDaoProvider.overrideWithValue(
          bookmarkDao ?? _TestBookmarkDao(),
        ),
        audioItemDaoProvider.overrideWithValue(_TestAudioItemDao()),
        sentenceAiNotifierProvider.overrideWithValue(
          SentenceAiNotifier(
            cacheDao: createStubbedMockCacheDao(),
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

  group('IntensiveListenPlayerScreen', () {
    testWidgets('恢复路由缺少启动任务和已初始化会话时返回入口页', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          startAtHome: true,
          playerState: createPlayerState(totalSentences: 0),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();

      expect(find.text('Open player'), findsOneWidget);
      expect(find.byType(IntensiveListenPlayerScreen), findsNothing);
    });

    // 回归：加载期间会话尚未 initialize（hasVideo 仍为 false），加载占位也必须按
    // 分栏布局排版，而不是顶部通栏遮罩。
    testWidgets('宽屏视频加载中保持左右分栏，占位在左侧且内容区不可交互', (tester) async {
      tester.view.physicalSize = const Size(1200, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final load = Completer<MediaLoadResult>();
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(),
          mediaStartup: MediaIntensiveListenStartup(
            loadKey: 'video-1',
            load: () => load.future,
            cancel: () async {},
          ),
        ),
      );
      await tester.pump();

      final canvas = find.byKey(const ValueKey('media-startup-canvas'));
      final pageView = find.byKey(
        const ValueKey('intensive-sentence-page-view'),
      );
      expect(
        find.byKey(const ValueKey('practice-media-split-side-by-side')),
        findsOneWidget,
      );
      expect(canvas, findsOneWidget);
      expect(
        tester.getTopLeft(canvas).dx,
        lessThan(tester.getTopLeft(pageView).dx),
      );
      expect(_ignoringAncestors(tester, pageView), isNotEmpty);

      load.complete(MediaLoadResult.ready);
      await tester.pumpAndSettle();

      expect(_ignoringAncestors(tester, pageView), isEmpty);
    });

    testWidgets('窄屏视频加载中保持上下分栏，占位在上方', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final load = Completer<MediaLoadResult>();
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(),
          mediaStartup: MediaIntensiveListenStartup(
            loadKey: 'video-1',
            load: () => load.future,
            cancel: () async {},
          ),
        ),
      );
      await tester.pump();

      final canvas = find.byKey(const ValueKey('media-startup-canvas'));
      final pageView = find.byKey(
        const ValueKey('intensive-sentence-page-view'),
      );
      expect(
        find.byKey(const ValueKey('practice-media-split-stacked')),
        findsOneWidget,
      );
      expect(
        tester.getTopLeft(canvas).dy,
        lessThan(tester.getTopLeft(pageView).dy),
      );
    });

    testWidgets('视频启动任务未完成时立即显示精听页加载动画', (tester) async {
      final load = Completer<MediaLoadResult>();
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(hasVideo: true),
          mediaStartup: MediaIntensiveListenStartup(
            loadKey: 'video-1',
            load: () => load.future,
            cancel: () async {},
          ),
          playerFactory: (state, sentences) =>
              player = _RecordingIntensiveListenPlayer(state, sentences),
        ),
      );
      await tester.pump();

      expect(find.text('Listen sentence by sentence'), findsOneWidget);
      expect(find.text('Loading video…'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byIcon(Icons.tune), findsNothing);
      expect(player.startPlayingCalls, 0);

      load.complete(MediaLoadResult.ready);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('media-video-canvas')), findsOneWidget);
      expect(find.byIcon(Icons.tune), findsOneWidget);
      expect(player.startPlayingCalls, 1);
    });

    testWidgets('音频启动任务显示普通加载状态且不创建视频画面', (tester) async {
      final load = Completer<MediaLoadResult>();
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(),
          mediaStartup: MediaIntensiveListenStartup(
            loadKey: 'audio-1',
            load: () => load.future,
            cancel: () async {},
            showVideoLoading: false,
          ),
          playerFactory: (state, sentences) =>
              player = _RecordingIntensiveListenPlayer(state, sentences),
        ),
      );
      await tester.pump();

      expect(find.text('Loading video…'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.byKey(const ValueKey('media-video-canvas')), findsNothing);
      expect(player.startPlayingCalls, 0);

      load.complete(MediaLoadResult.ready);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('media-video-canvas')), findsNothing);
      expect(player.startPlayingCalls, 1);
    });

    testWidgets('视频加载中关闭会取消任务并返回入口页', (tester) async {
      final load = Completer<MediaLoadResult>();
      var cancelCalls = 0;
      await tester.pumpWidget(
        createTestWidget(
          startAtHome: true,
          mediaStartup: MediaIntensiveListenStartup(
            loadKey: 'video-1',
            load: () => load.future,
            cancel: () async => cancelCalls += 1,
          ),
        ),
      );
      await tester.tap(find.text('Open player'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Loading video…'), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      expect(find.text('Open player'), findsOneWidget);
      expect(cancelCalls, greaterThanOrEqualTo(1));
    });

    // 回归：视频被拉到最大时，学习区剩余高度仍需完整容纳盲听与讲解内容。
    for (final isAnnotationMode in [false, true]) {
      testWidgets('视频拉到最大时学习区不溢出（${isAnnotationMode ? '讲解' : '盲听'}）', (
        tester,
      ) async {
        // 宽高比不足以切到左右布局，且学习区下限而非视频比例决定视频高度。
        tester.view.physicalSize = const Size(700, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          createTestWidget(
            playerState: createPlayerState(
              hasVideo: true,
              isAnnotationMode: isAnnotationMode,
            ),
            extraOverrides: [
              practiceMediaSplitProvider.overrideWithBuild(
                (ref, notifier) =>
                    const PracticeMediaSplit(stackedVideoFraction: 0.95),
              ),
            ],
          ),
        );
        await tester.pump();

        expect(tester.takeException(), isNull);
        final contentHeight = tester
            .getSize(find.byKey(const ValueKey('intensive-sentence-page-view')))
            .height;
        expect(contentHeight, greaterThan(0));
      });
    }

    testWidgets('视频会话显示共享画面', (tester) async {
      await tester.pumpWidget(
        createTestWidget(playerState: createPlayerState(hasVideo: true)),
      );
      await tester.pump();

      expect(find.byKey(const ValueKey('media-video-canvas')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('media-visual-surface')),
        findsOneWidget,
      );
    });

    testWidgets('显示精听 AppBar 标题', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.text('Listen sentence by sentence'), findsOneWidget);
    });

    testWidgets('显示进度文本', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 10,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // "Sentence 3/10" (1-based)
      expect(find.text('Sentence 3/10'), findsOneWidget);
      expect(
        tester.getTopRight(find.byType(BookmarkToggleRow)).dx,
        closeTo(tester.getSize(find.byType(Scaffold)).width - AppSpacing.m, 1),
      );
    });

    testWidgets('普通模式显示偷看和听不懂按钮', (tester) async {
      await tester.pumpWidget(
        createTestWidget(playerState: createPlayerState(isPlaying: true)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Peek at subtitles'), findsOneWidget);
      expect(find.text('Unclear'), findsOneWidget);
    });

    testWidgets('讲解工具栏随内容滚动，句次和收藏保留在顶部进度区', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(isAnnotationMode: true),
        ),
      );
      await tester.pumpAndSettle();

      final scrollView = find.descendant(
        of: find.byType(SentenceExplanationView),
        matching: find.byType(SingleChildScrollView),
      );

      expect(scrollView, findsOneWidget);
      expect(
        find.ancestor(of: find.text('Sentence 1/5'), matching: scrollView),
        findsNothing,
      );
      expect(
        find.ancestor(
          of: find.byType(BookmarkToggleRow),
          matching: find.byType(SentenceExplanationView),
        ),
        findsNothing,
      );
      final pageViewRect = tester.getRect(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
      );
      final explanationRect = tester.getRect(
        find.byType(SentenceExplanationView),
      );
      expect(explanationRect.left, closeTo(pageViewRect.left, 1));
      expect(explanationRect.right, closeTo(pageViewRect.right, 1));
    });

    testWidgets('普通模式显示播放遍数（默认 1 次）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(playerState: createPlayerState(currentPlayCount: 1)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Auto · Round 1/1 · 1.0x'), findsOneWidget);
    });

    testWidgets('自定义遍数正确显示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentPlayCount: 2,
            settings: const IntensiveListenSettings(repeatCount: 3),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Auto · Round 2/3 · 1.0x'), findsOneWidget);
    });

    testWidgets('手动模式显示当前遍数和设置的总次数', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentPlayCount: 2,
            settings: const IntensiveListenSettings(
              controlMode: ShadowingControlMode.manual,
              repeatCount: 3,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Manual · Round 2/3 · 1.0x'), findsOneWidget);
    });

    testWidgets('详情模式右侧显示下一句按钮，不再显示继续按钮', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isAnnotationMode: true,
            isPlaying: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      expect(find.text('Next'), findsNothing);
      expect(
        find.byKey(const ValueKey('intensive-annotation-continue-button')),
        findsNothing,
      );
    });

    testWidgets('手动模式讲解页使用下一句导航，不显示继续按钮', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 0,
            totalSentences: 5,
            settings: const IntensiveListenSettings(
              controlMode: ShadowingControlMode.manual,
            ),
            isPlaying: false,
            isAnnotationMode: true,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('intensive-annotation-continue-button')),
        findsNothing,
      );
      final nextButton = find.byIcon(Icons.skip_next_rounded);
      expect(nextButton, findsOneWidget);

      await tester.tap(nextButton);
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 1);
      expect(player.currentIndex, 1);
      expect(player.state.isAnnotationMode, isFalse);
    });

    testWidgets('从普通倒计时点击听不懂进入详情页时只显示下一句按钮', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPlaying: false,
            isPauseBetweenPlays: true,
            isPauseBetweenSentences: false,
            pauseRemaining: const Duration(seconds: 3),
            pauseDuration: const Duration(seconds: 3),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unclear'));
      await tester.pumpAndSettle();

      expect(find.byType(SentenceAnnotationCard), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      expect(find.text('3s'), findsNothing);
    });

    testWidgets('首次点击听不懂先弹出自动收藏说明，确认后才进入讲解', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          unclearReminderShown: false,
          playerState: createPlayerState(isPlaying: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unclear'));
      await tester.pumpAndSettle();

      expect(find.byType(UnclearAutoSaveDialog), findsOneWidget);
      expect(find.byType(SentenceAnnotationCard), findsNothing);

      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(IntensiveListenPlayerScreen)),
      );
      expect(
        container.read(learningSettingsProvider).unclearAutoSaveReminderShown,
        isTrue,
      );
      expect(find.byType(UnclearAutoSaveDialog), findsNothing);
      expect(find.byType(SentenceAnnotationCard), findsOneWidget);
    });

    testWidgets('说明弹窗里关闭自动收藏开关后再进入讲解，开关值被保存', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          unclearReminderShown: false,
          playerState: createPlayerState(isPlaying: true),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Unclear'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SwitchListTile));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Got it'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byType(IntensiveListenPlayerScreen)),
      );
      expect(
        container.read(learningSettingsProvider).autoSaveOnUnclear,
        isFalse,
      );
      expect(find.byType(SentenceAnnotationCard), findsOneWidget);
    });

    testWidgets('显示播放/暂停和上下句按钮', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.skip_previous_rounded), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
      // 播放中显示暂停图标
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );
    });

    testWidgets('讲解页开启速度按钮后同样显示速度按钮', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          showPlaybackSpeedButton: true,
          playerState: createPlayerState(
            isAnnotationMode: true,
            isPlaying: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CapsuleSelector<double>), findsOneWidget);
    });

    testWidgets('默认不显示速度按钮', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.byType(CapsuleSelector<double>), findsNothing);
    });

    testWidgets('轻点速度按钮选择 1.2x 后应用，播放状态不变且不弹出提示', (tester) async {
      await tester.pumpWidget(createTestWidget(showPlaybackSpeedButton: true));
      await tester.pumpAndSettle();

      await tester.tap(find.text('1.0x'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.2x'));
      await tester.pumpAndSettle();

      expect(find.text('Auto · Round 1/1 · 1.2x'), findsOneWidget);
      expect(find.text('Playback speed 1.2x'), findsNothing);
      // 只改速度，仍处于播放中（显示暂停图标）
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );
    });

    testWidgets('长按速度按钮后滑动到 1.5x 松手即应用', (tester) async {
      await tester.pumpWidget(createTestWidget(showPlaybackSpeedButton: true));
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('1.0x')),
      );
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      expect(find.text('1.5x'), findsOneWidget);
      await gesture.moveTo(tester.getCenter(find.text('1.5x')));
      await tester.pump();
      await gesture.up();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Auto · Round 1/1 · 1.5x'), findsOneWidget);
    });

    testWidgets('速度按钮与上一句、播放、下一句四个按钮中心等距，360 宽度下不溢出', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(createTestWidget(showPlaybackSpeedButton: true));
      await tester.pumpAndSettle();

      double centerX(Finder finder) => tester.getCenter(finder).dx;
      final centers = [
        centerX(find.byType(CapsuleSelector<double>)),
        centerX(find.byIcon(Icons.skip_previous_rounded)),
        centerX(find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause))),
        centerX(find.byIcon(Icons.skip_next_rounded)),
      ];
      for (var i = 1; i < centers.length; i++) {
        expect(centers[i] - centers[i - 1], closeTo(64, 0.5));
      }
      // 速度按钮与导航按钮尺寸一致
      final navSize = tester.getSize(
        find.ancestor(
          of: find.byIcon(Icons.skip_next_rounded),
          matching: find.byType(PlaybackNavButton),
        ),
      );
      expect(tester.getSize(find.byType(CapsuleSelector<double>)), navSize);
      expect(tester.takeException(), isNull);
    });

    testWidgets('宽屏下速度按钮与各按钮间距拉开到标准中心距 104，播放按钮仍居中', (tester) async {
      await tester.pumpWidget(createTestWidget(showPlaybackSpeedButton: true));
      await tester.pumpAndSettle();

      double centerX(Finder finder) => tester.getCenter(finder).dx;
      final centers = [
        centerX(find.byType(CapsuleSelector<double>)),
        centerX(find.byIcon(Icons.skip_previous_rounded)),
        centerX(find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause))),
        centerX(find.byIcon(Icons.skip_next_rounded)),
      ];
      for (var i = 1; i < centers.length; i++) {
        expect(centers[i] - centers[i - 1], closeTo(104, 0.5));
      }
    });

    testWidgets('窄屏（320pt）放不下速度按钮时隐藏它，且不溢出', (tester) async {
      tester.view.physicalSize = const Size(320 * 3, 800 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(createTestWidget(showPlaybackSpeedButton: true));
      await tester.pumpAndSettle();

      expect(find.byType(CapsuleSelector<double>), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('第一句时上一句按钮透明度降低（禁用态）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(currentSentenceIndex: 0),
        ),
      );
      await tester.pumpAndSettle();

      // _NavButton 使用 AnimatedOpacity，禁用态 opacity=0.15
      final prevIcon = find.byIcon(Icons.skip_previous_rounded);
      expect(prevIcon, findsOneWidget);
      final opacity = tester.widget<AnimatedOpacity>(
        find
            .ancestor(of: prevIcon, matching: find.byType(AnimatedOpacity))
            .first,
      );
      expect(opacity.opacity, 0.15);
    });

    testWidgets('正常完成精听后记录任务完成，供评分提醒判断', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final store = _RecordingCompletionStore(prefs);
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 4,
            totalSentences: 5,
          ),
          startAtHome: true,
          extraOverrides: [
            ratingPromptTaskCompletionStoreProvider.overrideWithValue(store),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();
      expect(store.records, isEmpty);

      // 最后一句点击完成图标，触发完成对话框。
      await tester.tap(find.byIcon(Icons.check_circle_rounded));
      await tester.pump(const Duration(milliseconds: 700));
      expect(store.records, isEmpty, reason: '未确认完成对话框前不记录');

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
      final prefs = await SharedPreferences.getInstance();
      final store = _RecordingCompletionStore(prefs);
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 4,
            totalSentences: 5,
          ),
          sessionState: const LearningSessionState(isFreePlay: true),
          startAtHome: true,
          extraOverrides: [
            ratingPromptTaskCompletionStoreProvider.overrideWithValue(store),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();
      expect(store.records, isEmpty);

      // 最后一句点击完成图标，触发完成对话框。
      await tester.tap(find.byIcon(Icons.check_circle_rounded));
      await tester.pump(const Duration(milliseconds: 700));
      expect(store.records, isEmpty, reason: '未确认完成对话框前不记录');

      await tester.tap(find.text('Done'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        // 测试环境收尾阶段的 pop 会抛出 GoError，与本断言无关。
        tester.takeException();
      }
      expect(store.records, hasLength(1));
    });

    testWidgets('完成弹窗出现时暂停学习计时，关闭弹窗继续学习时恢复，点完成不再恢复', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      Future<_StudySessionRecordingPlayer> openCompletionDialog() async {
        late _StudySessionRecordingPlayer player;
        await tester.pumpWidget(
          createTestWidget(
            playerState: createPlayerState(
              currentSentenceIndex: 4,
              totalSentences: 5,
            ),
            sessionState: const LearningSessionState(isFreePlay: true),
            startAtHome: true,
            playerFactory: (state, sentences) =>
                player = _StudySessionRecordingPlayer(state, sentences),
            extraOverrides: [
              ratingPromptTaskCompletionStoreProvider.overrideWithValue(
                _RecordingCompletionStore(prefs),
              ),
              sharedPreferencesProvider.overrideWithValue(prefs),
            ],
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Open player'));
        await tester.pumpAndSettle();
        await tester.tap(find.byIcon(Icons.check_circle_rounded));
        await tester.pump(const Duration(milliseconds: 700));
        expect(find.byType(Dialog), findsOneWidget);
        expect(player.studySessionEvents, ['pause']);
        return player;
      }

      final dismissed = await openCompletionDialog();
      await tester.tap(
        find
            .descendant(
              of: find.byType(Dialog),
              matching: find.byType(IconButton),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(dismissed.studySessionEvents, ['pause', 'resume']);

      await tester.pumpWidget(const SizedBox.shrink());
      final completed = await openCompletionDialog();
      await tester.tap(find.text('Done'));
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        // 测试环境收尾阶段的 pop 会抛出 GoError，与本断言无关。
        tester.takeException();
      }
      expect(completed.studySessionEvents, ['pause']);
    });

    testWidgets('最后一句时下一句按钮变为完成图标且可点击', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 4,
            totalSentences: 5,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 最后一句显示 check_circle 图标
      final checkIcon = find.byIcon(Icons.check_circle_rounded);
      expect(checkIcon, findsOneWidget);
      // 始终可点击（opacity 0.6）
      final opacity = tester.widget<Opacity>(
        find.ancestor(of: checkIcon, matching: find.byType(Opacity)).first,
      );
      expect(opacity.opacity, 0.6);
    });

    testWidgets('遍间停顿显示倒计时控件', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPauseBetweenPlays: true,
            isPauseBetweenSentences: false,
            isPlaying: false,
            pauseRemaining: const Duration(seconds: 3),
            pauseDuration: const Duration(seconds: 3),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 环形倒计时显示秒数文本和进度环
      expect(find.text('3'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('句间停顿显示倒计时控件', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPauseBetweenPlays: true,
            isPauseBetweenSentences: true,
            isPlaying: false,
            pauseRemaining: const Duration(seconds: 3),
            pauseDuration: const Duration(seconds: 3),
          ),
        ),
      );
      await tester.pump();
      await tester.pump();

      // 环形倒计时显示秒数文本和进度环
      expect(find.text('3'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('点击设置按钮打开设置面板', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.tune));
      await tester.pumpAndSettle();

      // 设置面板标题
      expect(find.text('Settings'), findsWidgets);
    });

    testWidgets('标注模式不显示难句标记行（onToggle 为 null）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isAnnotationMode: true,
            isPlaying: false,
            difficultSentences: {0},
            isCurrentSentenceAutoMarked: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 标注模式现在也显示书签标记行（通过 _AnnotationWithBookmark）
      // difficultSentences 包含 0 且 currentSentenceIndex=0，所以显示 bookmark 实心图标
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
    });

    testWidgets('正常模式下难句显示标记行和取消标记按钮', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 0,
            difficultSentences: {0},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 难句标记行：★ + 文案
      expect(find.byIcon(Icons.bookmark), findsOneWidget);
      expect(find.text('Unsave'), findsOneWidget);
      // 底部显示"取消标记"和"听不懂"按钮
      expect(find.text('Unmark'), findsOneWidget);
      expect(find.text('Unclear'), findsOneWidget);
    });

    testWidgets('正常模式下非难句显示空心星标', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 0,
            difficultSentences: {1, 2},
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 当前句子（索引0）不在难句集合中，显示空心星标 + 灰色文案
      expect(find.byIcon(Icons.bookmark_border), findsOneWidget);
      expect(find.text('Save'), findsOneWidget);
    });

    testWidgets('偷看字幕点击切换 — 初始隐藏', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPlaying: true,
            isTextRevealed: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 隐藏状态：听觉图标可见，句子文本不可见
      expect(find.byIcon(Icons.hearing), findsOneWidget);
      expect(find.text('Test sentence number 1.'), findsNothing);
      // 偷看按钮显示 visibility_outlined 图标
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    });

    testWidgets('偷看字幕点击切换 — 点击显示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPlaying: true,
            isTextRevealed: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 点击偷看按钮切换为显示
      await tester.tap(find.text('Peek at subtitles'));
      await tester.pumpAndSettle();

      // 统一可点词组件：整句渲染为单个 RichText
      expect(
        find.textContaining('Test sentence number', findRichText: true),
        findsOneWidget,
      );
      // 偷看按钮图标变为 visibility_off
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    });

    testWidgets('偷看字幕点击切换 — 再次点击隐藏', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPlaying: true,
            isTextRevealed: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 第一次点击显示
      await tester.tap(find.text('Peek at subtitles'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Test sentence number', findRichText: true),
        findsOneWidget,
      );

      // 第二次点击隐藏（文案已变为 Hide）
      await tester.tap(find.text('Hide subtitles'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Test sentence number', findRichText: true),
        findsNothing,
      );
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    });

    testWidgets('偷看字幕切换句子后自动重置', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPlaying: true,
            isTextRevealed: true,
            currentSentenceIndex: 0,
            totalSentences: 5,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 初始为已显示状态
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);

      // 切到下一句（TestIntensiveListenPlayer.goToNext 会 reset isTextRevealed）
      final nextIcon = find.byIcon(Icons.skip_next_rounded);
      await tester.tap(nextIcon);
      await tester.pumpAndSettle();

      // 下一句应自动隐藏
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    });

    testWidgets('正文左滑切到下一句并同步进度', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 5,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      final pagerRect = tester.getRect(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
      );
      final screenWidth =
          tester.view.physicalSize.width / tester.view.devicePixelRatio;
      expect(pagerRect.left, greaterThanOrEqualTo(AppSpacing.m));
      expect(pagerRect.right, lessThanOrEqualTo(screenWidth - AppSpacing.m));

      final subtitleRegionRect = tester.getRect(
        find.byKey(PracticeNormalModeView.subtitleRegionKey),
      );
      expect(subtitleRegionRect.left, closeTo(pagerRect.left, 1));
      expect(subtitleRegionRect.right, closeTo(pagerRect.right, 1));

      await tester.fling(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
        const Offset(-400, 0),
        1000,
      );
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 1);
      expect(player.currentIndex, 3);
      expect(find.text('Sentence 4/5'), findsOneWidget);
    });

    testWidgets('正文右滑切到上一句并同步进度', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 5,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.fling(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
        const Offset(400, 0),
        1000,
      );
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 1);
      expect(player.currentIndex, 1);
      expect(find.text('Sentence 2/5'), findsOneWidget);
    });

    testWidgets('句间倒计时点击上一句与右滑使用同一目标索引', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 5,
            isPauseBetweenPlays: true,
            isPauseBetweenSentences: true,
            isPlaying: false,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.skip_previous_rounded));
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 1);
      expect(player.goToPreviousCalls, 0);
      expect(player.currentIndex, 1);
      expect(find.text('Sentence 2/5'), findsOneWidget);
    });

    testWidgets('外部自动切句驱动分页但不会重复切句', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 5,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      // 模拟盲听流程自然播完后推进到相邻句。
      player.emit(player.state.copyWith(currentSentenceIndex: 3));
      await tester.pumpAndSettle();

      expect(player.currentIndex, 3);
      expect(player.goToSentenceCalls, 0);
      expect(find.text('Sentence 4/5'), findsOneWidget);
    });

    testWidgets('从首句自动推进时分页使用 320ms 横滑动画', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 0,
            totalSentences: 5,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      player.emit(player.state.copyWith(currentSentenceIndex: 1));
      await tester.pump();
      // 分页同步通过 post-frame 回调启动动画，先让该回调完成。
      await tester.pump();
      // 300ms 时动画仍未结束，避免时长退回较快的 280ms。
      await tester.pump(const Duration(milliseconds: 300));

      final pageView = tester.widget<PageView>(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
      );
      expect(pageView.controller!.page, greaterThan(0));
      expect(pageView.controller!.page, lessThan(1));
      expect(player.goToSentenceCalls, 0);
    });

    testWidgets('短距离或垂直拖动正文不会切句', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(currentSentenceIndex: 2),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
        const Offset(-32, 0),
      );
      await tester.drag(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
        const Offset(0, -80),
      );
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 0);
      expect(player.currentIndex, 2);
    });

    testWidgets('讲解状态下横滑也会切句', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            isAnnotationMode: true,
            isPlaying: false,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.fling(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
        const Offset(-400, 0),
        1000,
      );
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 1);
      expect(player.currentIndex, 3);
      expect(player.state.isAnnotationMode, isFalse);
    });

    testWidgets('讲解状态横滑停稳前目标页显示盲听且不重置源句', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            isAnnotationMode: true,
            isPlaying: false,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      final gesture = await tester.startGesture(
        tester.getCenter(
          find.byKey(const ValueKey('intensive-sentence-page-view')),
        ),
      );
      final pagerSize = tester.getSize(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
      );
      await gesture.moveBy(Offset(-pagerSize.width * 0.75, 0));
      await tester.pump();
      await tester.pump();

      expect(
        find.byKey(const ValueKey('intensive-sentence-mode-3-blind')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('intensive-sentence-mode-3-blind')),
          matching: find.text('Continue'),
        ),
        findsNothing,
      );
      expect(player.goToSentenceCalls, 0);
      expect(player.currentIndex, 2);
      expect(player.state.isAnnotationMode, isTrue);

      await gesture.up();
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 1);
      expect(player.currentIndex, 3);
      expect(player.state.isAnnotationMode, isFalse);
    });

    testWidgets('讲解状态取消横滑时保留源句讲解态', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            isAnnotationMode: true,
            isPlaying: false,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(
        find.byKey(const ValueKey('intensive-sentence-page-view')),
        const Offset(-32, 0),
      );
      await tester.pumpAndSettle();

      expect(player.goToSentenceCalls, 0);
      expect(player.currentIndex, 2);
      expect(player.state.isAnnotationMode, isTrue);
    });

    testWidgets('标注模式下导航按钮可用（非重播状态）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 5,
            isAnnotationMode: true,
            isPlaying: false,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 标注模式下（非 annotationReplay）右侧仍是下一句按钮，与手动模式一致。
      final prevIcon = find.byIcon(Icons.skip_previous_rounded);
      expect(prevIcon, findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);

      final prevOpacity = tester.widget<Opacity>(
        find.ancestor(of: prevIcon, matching: find.byType(Opacity)).first,
      );
      expect(prevOpacity.opacity, 0.6);
    });

    testWidgets('详情页播放中导航按钮仍可用', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 5,
            isAnnotationMode: true,
            isPlaying: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final prevIcon = find.byIcon(Icons.skip_previous_rounded);
      final nextIcon = find.byIcon(Icons.skip_next_rounded);
      final prevOpacity = tester.widget<Opacity>(
        find.ancestor(of: prevIcon, matching: find.byType(Opacity)).first,
      );
      final nextOpacity = tester.widget<Opacity>(
        find.ancestor(of: nextIcon, matching: find.byType(Opacity)).first,
      );

      expect(prevOpacity.opacity, 0.6);
      expect(nextOpacity.opacity, 0.6);
    });

    testWidgets('详情页倒计时中导航按钮仍可用', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            currentSentenceIndex: 2,
            totalSentences: 5,
            isAnnotationMode: true,
            isPauseBetweenPlays: true,
            isPauseBetweenSentences: true,
            isPlaying: false,
            pauseRemaining: const Duration(seconds: 3),
            pauseDuration: const Duration(seconds: 3),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final prevIcon = find.byIcon(Icons.skip_previous_rounded);
      final nextIcon = find.byIcon(Icons.skip_next_rounded);
      final prevOpacity = tester.widget<Opacity>(
        find.ancestor(of: prevIcon, matching: find.byType(Opacity)).first,
      );
      final nextOpacity = tester.widget<Opacity>(
        find.ancestor(of: nextIcon, matching: find.byType(Opacity)).first,
      );

      expect(prevOpacity.opacity, 0.6);
      expect(nextOpacity.opacity, 0.6);
    });

    testWidgets('详情页播放中点击播放按钮先暂停，不触发详情页内重播', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isAnnotationMode: true,
            isPlaying: true,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
      );
      await tester.pumpAndSettle();

      expect(player.pauseCalls, 1);
      expect(player.resumeCalls, 0);
      expect(player.replayInDetailsCalls, 0);
    });

    testWidgets('详情页查看讲解时点击播放不显示重播提示且保留下一句按钮', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isAnnotationMode: true,
            isPlaying: false,
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.play)),
      );
      await tester.pumpAndSettle();

      expect(player.replayInDetailsCalls, 1);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    });

    testWidgets('讲解循环间隙在主播放按钮上显示环形倒计时秒数', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isAnnotationMode: true,
            isPlaying: true,
            isPauseBetweenPlays: true,
            isPauseBetweenSentences: true,
            pauseDuration: const Duration(seconds: 5),
            pauseRemaining: const Duration(seconds: 5),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(CountdownSecondsBadge), findsOneWidget);
      expect(find.byType(CountdownRing), findsOneWidget);
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );
    });

    testWidgets('盲听遍间停顿主播放按钮显示暂停，点击进入等待用户而非重播', (tester) async {
      late _RecordingIntensiveListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: createPlayerState(
            isPauseBetweenPlays: true,
            isPauseBetweenSentences: false,
            isPlaying: false,
            pauseRemaining: const Duration(seconds: 3),
            pauseDuration: const Duration(seconds: 3),
          ),
          playerFactory: (state, sentences) {
            player = _RecordingIntensiveListenPlayer(state, sentences);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
      );
      await tester.pumpAndSettle();

      expect(player.blindWaitCalls, 1);
      expect(player.replayDuringCountdownCalls, 0);
    });

    testWidgets('偷看按钮点击切换 isTextRevealed（非按住）', (tester) async {
      await tester.pumpWidget(
        createTestWidget(playerState: createPlayerState(isTextRevealed: false)),
      );
      await tester.pumpAndSettle();

      // 找到偷看按钮并点击
      final peekButton = find.byIcon(Icons.visibility_outlined);
      expect(peekButton, findsOneWidget);

      await tester.tap(peekButton);
      await tester.pumpAndSettle();

      // 点击后应切换为 revealed，图标变为 visibility_off
      expect(find.byIcon(Icons.visibility_off_outlined), findsOneWidget);
    });

    testWidgets('偷看按钮再次点击取消显示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(playerState: createPlayerState(isTextRevealed: true)),
      );
      await tester.pumpAndSettle();

      // 已显示状态，图标为 visibility_off
      final peekButton = find.byIcon(Icons.visibility_off_outlined);
      expect(peekButton, findsOneWidget);

      await tester.tap(peekButton);
      await tester.pumpAndSettle();

      // 点击后应切换回隐藏，图标变为 visibility
      expect(find.byIcon(Icons.visibility_outlined), findsOneWidget);
    });

    group('练习模式', () {
      final modeButton = find.byType(SentencePracticeModeButton);

      Future<void> selectMode(WidgetTester tester, String label) async {
        await tester.tap(modeButton);
        await tester.pumpAndSettle();
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      IntensiveListenState createDictationState(
        SentencePracticeMode mode, {
        bool hasVideo = false,
      }) => createPlayerState(
        hasVideo: hasVideo,
        settings: IntensiveListenSettings(practiceMode: mode),
      );

      testWidgets('默认盲听；从菜单切到整句听写再切回盲听', (tester) async {
        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();
        expect(find.byType(PracticeNormalModeView), findsOneWidget);

        await selectMode(tester, 'Full Dictation');
        expect(find.byType(DictationPracticeView), findsOneWidget);
        expect(find.byType(PracticeNormalModeView), findsNothing);
        expect(
          find.text('Full Dictation · Round 1/1 · 1.0x'),
          findsOneWidget,
        );

        await selectMode(tester, 'Listen Only');
        expect(find.byType(PracticeNormalModeView), findsOneWidget);
        expect(find.text('Auto · Round 1/1 · 1.0x'), findsOneWidget);
      });

      testWidgets('选中选词听写弹出提醒，选中其他模式不弹出', (tester) async {
        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        await selectMode(tester, 'Full Dictation');
        expect(
          find.text(
            'Word selection can give you a false sense of comprehension. Try gap-fill or full dictation instead.',
          ),
          findsNothing,
        );

        await selectMode(tester, 'Word Selection');
        await pumpUntilToast(
          tester,
          'Word selection can give you a false sense of comprehension. Try gap-fill or full dictation instead.',
        );
        await dismissToasts(tester);
      });

      testWidgets('设置面板选中选词听写弹出提醒，重复选中当前模式不再弹出', (tester) async {
        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();

        await tester.tap(find.byIcon(Icons.tune));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('practice-mode-wordBankCloze')),
        );
        await pumpUntilToast(
          tester,
          'Word selection can give you a false sense of comprehension. Try gap-fill or full dictation instead.',
        );
        await dismissToasts(tester);

        await tester.tap(
          find.byKey(const ValueKey('practice-mode-wordBankCloze')),
        );
        await tester.pumpAndSettle();
        expect(
          find.text(
            'Word selection can give you a false sense of comprehension. Try gap-fill or full dictation instead.',
          ),
          findsNothing,
        );
      });

      testWidgets('底部菜单与设置面板共用同一份模式', (tester) async {
        await tester.pumpWidget(createTestWidget());
        await tester.pumpAndSettle();
        await selectMode(tester, 'Word Selection');
        await dismissToasts(tester);

        await tester.tap(find.byIcon(Icons.tune));
        await tester.pumpAndSettle();
        // 分段控件的选中态通过按钮语义暴露。
        bool isSegmentSelected(SentencePracticeMode mode) =>
            tester
                .widget<Semantics>(
                  find.descendant(
                    of: find.byKey(ValueKey('practice-mode-${mode.name}')),
                    matching: find.byWidgetPredicate(
                      (widget) =>
                          widget is Semantics && widget.properties.button == true,
                    ),
                  ),
                )
                .properties
                .selected ==
            true;
        expect(isSegmentSelected(SentencePracticeMode.wordBankCloze), isTrue);

        await tester.tap(
          find.byKey(const ValueKey('practice-mode-fullDictation')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('settings-sheet-close')));
        await tester.pumpAndSettle();
        expect(
          tester.widget<SentencePracticeModeButton>(modeButton).mode,
          SentencePracticeMode.fullDictation,
        );
        expect(find.byType(TextField), findsOneWidget);
      });

      testWidgets('检查后点下一句切句，返回时保留上一句的作答', (tester) async {
        await tester.pumpWidget(
          createTestWidget(
            playerState: createDictationState(
              SentencePracticeMode.fullDictation,
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'test sentence');
        await tester.pump();
        await tester.tap(find.text('Check'));
        await tester.pumpAndSettle();
        expect(find.text('2/4 words correct'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('dictation-next-button')),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('2/5'), findsOneWidget);
        expect(find.byType(TextField), findsOneWidget);

        await tester.tap(find.byIcon(Icons.skip_previous_rounded));
        await tester.pumpAndSettle();
        expect(find.text('2/4 words correct'), findsOneWidget);
      });

      testWidgets('听不太懂进入讲解', (tester) async {
        await tester.pumpWidget(
          createTestWidget(
            playerState: createDictationState(SentencePracticeMode.typedCloze),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('dictation-unclear-button')),
        );
        await tester.pumpAndSettle();
        expect(find.byType(SentenceExplanationView), findsOneWidget);
      });

      for (final mode in SentencePracticeMode.values.where(
        (mode) => mode.isDictation,
      )) {
        for (final hasVideo in [false, true]) {
          testWidgets('小屏弹出键盘时不溢出且检查按钮可见 '
              '${mode.name} video=$hasVideo', (tester) async {
            tester.view.physicalSize = const Size(360, 640);
            tester.view.devicePixelRatio = 1;
            addTearDown(tester.view.reset);
            await tester.pumpWidget(
              createTestWidget(
                showPlaybackSpeedButton: true,
                playerState: createDictationState(mode, hasVideo: hasVideo),
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);

            tester.view.viewInsets = const FakeViewPadding(bottom: 280);
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
            final button = tester.getRect(
              find.byKey(const ValueKey('dictation-check-button')),
            );
            expect(button.bottom, lessThanOrEqualTo(640 - 280));
          });
        }
      }

      testWidgets('360 宽度下模式按钮与速度按钮对称，播放按钮居中', (tester) async {
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          createTestWidget(showPlaybackSpeedButton: true),
        );
        await tester.pumpAndSettle();

        final center = tester
            .getCenter(
              find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
            )
            .dx;
        expect(center, closeTo(180, 0.5));
        expect(
          tester.getCenter(modeButton).dx - center,
          closeTo(
            center - tester.getCenter(find.byType(CapsuleSelector<double>)).dx,
            0.5,
          ),
        );
      });
    });
  });
}
