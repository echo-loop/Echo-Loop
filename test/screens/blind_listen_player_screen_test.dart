import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/providers/practice_media_split_provider.dart';
import 'package:echo_loop/features/rating_prompt/data/rating_prompt_task_completion_store.dart';
import 'package:echo_loop/features/rating_prompt/rating_prompt_providers.dart';

// 全文盲听播放器页面 Widget 测试
//
// 验证共享段落骨架已经接入，页面底部只有一套播放控制，
// 且文本显隐开关位于句子列表下方。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/blind_listen_settings.dart';
import 'package:echo_loop/models/media_learning_startup.dart';
import 'package:echo_loop/models/media_load_result.dart';
import 'package:echo_loop/models/intensive_listen_settings.dart'
    show ShadowingControlMode;
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/providers/audio_engine/audio_engine_provider.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_session/blind_listen_player_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/providers/listening_practice/listening_practice_provider.dart';
import 'package:echo_loop/providers/notification_permission_provider.dart';
import 'package:echo_loop/screens/blind_listen_player_screen.dart';
import 'package:echo_loop/services/notification_permission_service.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/common/capsule_selector.dart';
import 'package:echo_loop/widgets/common/countdown_ring.dart';
import 'package:echo_loop/widgets/common/masked_sentence_tile.dart';
import 'package:echo_loop/widgets/common/playback_controls.dart';
import 'package:echo_loop/widgets/practice/practice_progress_section.dart';
import 'package:flutter_riverpod/misc.dart';

import '../helpers/mock_providers.dart';

class _StaticBlindListenPlayer extends TestBlindListenPlayer {
  _StaticBlindListenPlayer(super.initialState);

  VoidCallback? onStart;
  int activityCalls = 0;
  int waitingCalls = 0;

  @override
  void enterWaitingForUser({bool afterCurrentParagraph = false}) =>
      waitingCalls += 1;

  @override
  Future<void> startPlaying() async => onStart?.call();

  @override
  void markStudyActivity() => activityCalls += 1;
}

class _MutableBlindListenPlayer extends _StaticBlindListenPlayer {
  _MutableBlindListenPlayer(super.initialState);

  void emit(BlindListenPlayerState nextState) {
    state = nextState;
  }
}

/// 重播时推进遍数，模拟真实会话在「再来一遍」后进入下一遍。
class _PassCountingLearningSession extends TestLearningSession {
  _PassCountingLearningSession(super.initialState);

  @override
  Future<void> replayBlindListen() async {
    state = state.copyWith(
      blindListenCompleted: false,
      blindListenPassCount: state.blindListenPassCount + 1,
    );
  }
}

class _MockNotificationPermissionService extends Mock
    implements NotificationPermissionService {}

class _TrackingBlindListenPlayer extends _StaticBlindListenPlayer {
  _TrackingBlindListenPlayer(super.initialState, this.paragraphs);

  final List<List<Sentence>> paragraphs;

  int bookmarkCalls = 0;
  int? lastBookmarkedSentenceIndex;

  @override
  List<Sentence> get currentParagraphSentences =>
      paragraphs[state.currentParagraphIndex];

  @override
  Future<void> toggleBookmark(String audioItemId, Sentence sentence) async {
    bookmarkCalls += 1;
    lastBookmarkedSentenceIndex = sentence.index;
    await super.toggleBookmark(audioItemId, sentence);
  }
}

List<List<Sentence>> _testParagraphs() {
  final sentences = createTestSentences(count: 4);
  return [
    [sentences[0], sentences[1]],
    [sentences[2], sentences[3]],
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
  Widget createTestWidget({
    Locale locale = const Locale('en'),
    BlindListenPlayerState? playerState,
    List<Override> extraOverrides = const [],
    MediaLearningStartup? mediaStartup,
    bool showPlaybackSpeedButton = false,
    TestBlindListenPlayer Function(BlindListenPlayerState initialState)?
    playerFactory,
    bool startAtHome = false,
  }) {
    final sentences = createTestSentences(count: 4);
    final initialState =
        playerState ??
        const BlindListenPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: 2,
          currentRepeatCount: 1,
          displayMode: BlindListenDisplayMode.hideAll,
        );

    final router = GoRouter(
      initialLocation: startAtHome ? '/' : '/collections/c1/a1/blind-listen',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () =>
                    context.push('/collections/c1/a1/blind-listen'),
                child: const Text('Open player'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/collections/:collectionId/:audioId/blind-listen',
          builder: (context, state) {
            final collectionId = state.pathParameters['collectionId']!;
            final audioId = state.pathParameters['audioId']!;
            return BlindListenPlayerScreen(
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
        listeningPracticeProvider.overrideWith(
          () => TestListeningPractice(
            ListeningPracticeState(sentences: sentences),
          ),
        ),
        audioEngineProvider.overrideWith(() => TestAudioEngine()),
        learningProgressProvider.overrideWith(
          () => TestLearningProgressNotifier(),
        ),
        learningSessionProvider.overrideWith(() => TestLearningSession()),
        blindListenPlayerProvider.overrideWith(
          () => (playerFactory ?? TestBlindListenPlayer.new)(initialState),
        ),
        ...studyTimeOverrides(),
        ...learningSettingsOverrides(
          showPlaybackSpeedButton: showPlaybackSpeedButton,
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

  group('BlindListenPlayerScreen', () {
    testWidgets('视频启动完成后显示共享画面，启动前不播放', (tester) async {
      final load = Completer<MediaLoadResult>();
      var starts = 0;
      final session = TestLearningSession(
        const LearningSessionState(
          learningMode: LearningMode.blindListen,
          playbackChain: LearningPlaybackChain.mediaEngine,
        ),
      );
      await tester.pumpWidget(
        createTestWidget(
          mediaStartup: MediaLearningStartup(
            loadKey: 'video-1',
            load: () => load.future,
            cancel: () async {},
          ),
          playerFactory: (state) =>
              _StaticBlindListenPlayer(state)..onStart = () => starts += 1,
          extraOverrides: [learningSessionProvider.overrideWith(() => session)],
        ),
      );
      await tester.pump();

      expect(find.text('Loading video…'), findsOneWidget);
      // 加载层只覆盖 Scaffold.body，不能像整页遮罩一样吞掉盲听的 AppBar。
      expect(find.text('Listen without subtitles'), findsOneWidget);
      final canvasTop = tester
          .getTopLeft(find.byKey(const ValueKey('media-startup-canvas')))
          .dy;
      expect(canvasTop, greaterThan(0));
      expect(starts, 0);

      load.complete(MediaLoadResult.ready);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('media-video-canvas')), findsOneWidget);
      expect(starts, 1);
    });

    // 回归：段落任务共享骨架也要让加载占位按分栏排版，ready 前后布局不跳变。
    for (final (label, size, splitKey) in [
      ('宽屏', const Size(1200, 700), 'practice-media-split-side-by-side'),
      ('窄屏', const Size(390, 844), 'practice-media-split-stacked'),
    ]) {
      testWidgets('$label视频加载中占位位于视频槽，内容区不可交互', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final load = Completer<MediaLoadResult>();
        final session = TestLearningSession(
          const LearningSessionState(
            learningMode: LearningMode.blindListen,
            playbackChain: LearningPlaybackChain.mediaEngine,
          ),
        );
        await tester.pumpWidget(
          createTestWidget(
            mediaStartup: MediaLearningStartup(
              loadKey: 'video-1',
              load: () => load.future,
              cancel: () async {},
            ),
            extraOverrides: [
              learningSessionProvider.overrideWith(() => session),
            ],
          ),
        );
        await tester.pump();

        expect(find.byKey(ValueKey(splitKey)), findsOneWidget);
        final canvas = find.byKey(const ValueKey('media-startup-canvas'));
        final progress = find.byType(PracticeProgressBar);
        final isSideBySide = size.width > size.height;
        if (isSideBySide) {
          expect(
            tester.getTopRight(canvas).dx,
            lessThanOrEqualTo(tester.getTopLeft(progress).dx),
          );
        } else {
          expect(
            tester.getBottomLeft(canvas).dy,
            lessThanOrEqualTo(tester.getTopLeft(progress).dy),
          );
        }
        final isProgressIgnored = tester
            .widgetList<IgnorePointer>(
              find.ancestor(of: progress, matching: find.byType(IgnorePointer)),
            )
            .any((w) => w.ignoring);
        expect(isProgressIgnored, isTrue);
        expect(tester.takeException(), isNull);

        load.complete(MediaLoadResult.ready);
        await tester.pumpAndSettle();

        expect(find.byKey(ValueKey(splitKey)), findsOneWidget);
        expect(canvas, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('音频启动复用加载托管层且不展示视频画布', (tester) async {
      final load = Completer<MediaLoadResult>();
      var starts = 0;
      final session = TestLearningSession(
        const LearningSessionState(
          learningMode: LearningMode.blindListen,
          playbackChain: LearningPlaybackChain.mediaEngine,
        ),
      );
      await tester.pumpWidget(
        createTestWidget(
          mediaStartup: MediaLearningStartup(
            loadKey: 'audio-1',
            showVideoLoading: false,
            load: () => load.future,
            cancel: () async {},
          ),
          playerFactory: (state) =>
              _StaticBlindListenPlayer(state)..onStart = () => starts += 1,
          extraOverrides: [learningSessionProvider.overrideWith(() => session)],
        ),
      );
      await tester.pump();

      expect(find.text('Loading video…'), findsNothing);
      expect(
        find.byKey(const ValueKey('managed-media-overlay-canvas')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('media-video-canvas')), findsNothing);
      expect(starts, 0);

      load.complete(MediaLoadResult.ready);
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('media-video-canvas')), findsNothing);
      expect(starts, 1);
    });

    testWidgets('只渲染一套底部播放控制', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.byType(PlaybackControls), findsOneWidget);
      expect(find.byIcon(Icons.skip_next_rounded), findsOneWidget);
    });

    testWidgets('底部状态标签显示当前播放速度', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            settings: BlindListenSettings(playbackSpeed: 1.3),
          ),
          playerFactory: _StaticBlindListenPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Auto · Round 1/1 · 1.3x'), findsOneWidget);
    });

    testWidgets('默认不显示速度按钮', (tester) async {
      await tester.pumpWidget(createTestWidget());
      await tester.pumpAndSettle();

      expect(find.byType(CapsuleSelector<double>), findsNothing);
    });

    testWidgets('开启速度按钮后轻点选择速度即应用到播放状态', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          showPlaybackSpeedButton: true,
          playerFactory: _StaticBlindListenPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('1.0x'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1.2x'));
      await tester.pumpAndSettle();

      expect(find.text('Auto · Round 1/1 · 1.2x'), findsOneWidget);
    });

    testWidgets('文本显隐开关位于句子列表下方', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            displayMode: BlindListenDisplayMode.hideAll,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final sentenceCard = find.byType(Card).first;
      final toggleText = find.text('Peek at subtitles');

      expect(toggleText, findsOneWidget);
      expect(
        tester.getRect(toggleText).top,
        greaterThanOrEqualTo(tester.getRect(sentenceCard).bottom - 1),
      );
    });

    testWidgets('用户操作转发给页面学习计时器', (tester) async {
      final player = _StaticBlindListenPlayer(
        const BlindListenPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: 2,
          currentRepeatCount: 1,
        ),
      );

      await tester.pumpWidget(createTestWidget(playerFactory: (_) => player));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Peek at subtitles'));

      expect(player.activityCalls, greaterThan(0));
    });

    testWidgets('倒计时阶段复用共享骨架并显示进度条', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            isPauseCountdown: true,
            pauseRemaining: Duration(seconds: 2),
            pauseDuration: Duration(seconds: 3),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 多段模式进度条按段落驱动，且可拖动跳段（共享骨架的进度区域）
      expect(find.byType(PracticeProgressBar), findsOneWidget);
      expect(find.byType(PracticeSentenceInfoRow), findsOneWidget);
      // 倒计时阶段不再显示多余的「回忆提示」label（仅倒计时行）。
      expect(find.text('Recall what you just heard'), findsNothing);
      expect(find.byType(PlaybackControls), findsOneWidget);
    });

    testWidgets('段间倒计时主播放按钮显示暂停，点击进入等待用户', (tester) async {
      late _StaticBlindListenPlayer player;
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            isPauseCountdown: true,
            pauseRemaining: Duration(seconds: 2),
            pauseDuration: Duration(seconds: 3),
          ),
          playerFactory: (state) {
            player = _StaticBlindListenPlayer(state);
            return player;
          },
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(PlaybackCountdownRing), findsOneWidget);
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsOneWidget,
      );

      await tester.tap(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
      );
      await tester.pump();

      expect(player.waitingCalls, 1);
    });

    testWidgets('手动模式播放前显示先听再回忆提示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            settings: BlindListenSettings(
              controlMode: ShadowingControlMode.manual,
            ),
          ),
          playerFactory: _StaticBlindListenPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Listen first, then recall'), findsOneWidget);
      expect(find.text('Recall what you just heard'), findsNothing);
    });

    testWidgets('WaitingForUser 态即使 isPlaying 为 true 也显示播放图标', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            isPlaying: true,
            isWaitingForUser: true,
          ),
          playerFactory: _StaticBlindListenPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.play)),
        findsOneWidget,
      );
      expect(
        find.byKey(playbackCenterIconKey(PlaybackToggleIcon.pause)),
        findsNothing,
      );
    });

    testWidgets('手动模式播放完成后显示回忆提示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            hasCompletedCurrentParagraphPlayback: true,
            settings: BlindListenSettings(
              controlMode: ShadowingControlMode.manual,
            ),
          ),
          playerFactory: _StaticBlindListenPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recall what you just heard'), findsOneWidget);
      expect(find.text('Listen first, then recall'), findsNothing);
    });

    testWidgets('手动停止播放后显示先听再回忆提示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            isPlaying: false,
            hasCompletedCurrentParagraphPlayback: false,
          ),
          playerFactory: _StaticBlindListenPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Listen first, then recall'), findsOneWidget);
      expect(find.text('Recall what you just heard'), findsNothing);
    });

    testWidgets('waiting for user 状态显示先听再回忆提示', (tester) async {
      await tester.pumpWidget(
        createTestWidget(
          playerState: const BlindListenPlayerState(
            currentParagraphIndex: 0,
            totalParagraphs: 2,
            currentRepeatCount: 1,
            isWaitingForUser: true,
            hasCompletedCurrentParagraphPlayback: true,
          ),
          playerFactory: _StaticBlindListenPlayer.new,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Listen first, then recall'), findsOneWidget);
      expect(find.text('Listen closely...'), findsNothing);
      expect(find.text('Recall what you just heard'), findsNothing);
    });

    testWidgets('完成后不再检查学习版通知提示', (tester) async {
      final notificationService = _MockNotificationPermissionService();
      when(() => notificationService.canShowPrompt())
          .thenAnswer((_) async => true);

      final player = _MutableBlindListenPlayer(
        const BlindListenPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: 2,
          currentRepeatCount: 1,
          isPlaying: true,
        ),
      );

      await tester.pumpWidget(
        createTestWidget(
          playerFactory: (_) => player,
          extraOverrides: [
            notificationPermissionServiceProvider.overrideWithValue(
              notificationService,
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();

      player.emit(player.state.copyWith(stepFinished: true, isPlaying: false));
      await tester.pumpAndSettle();

      verifyNever(() => notificationService.canShowPrompt());
    });

    testWidgets('正常完成盲听后记录任务完成，供评分提醒判断', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = _RecordingCompletionStore(
        await SharedPreferences.getInstance(),
      );
      final player = _MutableBlindListenPlayer(
        const BlindListenPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: 2,
          currentRepeatCount: 1,
          isPlaying: true,
        ),
      );

      await tester.pumpWidget(
        createTestWidget(
          playerFactory: (_) => player,
          startAtHome: true,
          extraOverrides: [
            ratingPromptTaskCompletionStoreProvider.overrideWithValue(store),
            // 已听满目标遍数，完成时弹出完成对话框而不是再来一遍。
            learningSessionProvider.overrideWith(
              () => TestLearningSession(
                const LearningSessionState(
                  learningMode: LearningMode.blindListen,
                  blindListenPassCount: 1,
                  targetBlindListenPasses: 1,
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();

      player.emit(player.state.copyWith(stepFinished: true, isPlaying: false));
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

    testWidgets('未满目标遍数自动重播后，最后一遍播完仍弹出完成对话框', (tester) async {
      final player = _MutableBlindListenPlayer(
        const BlindListenPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: 2,
          currentRepeatCount: 1,
          isPlaying: true,
        ),
      );

      await tester.pumpWidget(
        createTestWidget(
          playerFactory: (_) => player,
          startAtHome: true,
          extraOverrides: [
            learningSessionProvider.overrideWith(
              () => _PassCountingLearningSession(
                const LearningSessionState(
                  learningMode: LearningMode.blindListen,
                  blindListenPassCount: 1,
                  targetBlindListenPasses: 2,
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open player'));
      await tester.pumpAndSettle();

      // 第一遍播完：还有剩余遍数，自动重播，不弹窗。
      player.emit(player.state.copyWith(stepFinished: true, isPlaying: false));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(Dialog), findsNothing);

      // 第二遍开始并播完：已满目标遍数，应弹出完成对话框。
      player.emit(player.state.copyWith(stepFinished: false, isPlaying: true));
      await tester.pump();
      player.emit(player.state.copyWith(stepFinished: true, isPlaying: false));
      await tester.pump(const Duration(milliseconds: 700));
      expect(find.byType(Dialog), findsOneWidget);
    });

    // 盲听页面不再支持点词查词（已移除 onWordTap）
    // 点正文→seekToSentence 的链路由 Provider 单测 + Widget 单测 + 复述 Screen 单测 共同覆盖：
    // - Provider 单测验证 seekToSentence 行为
    // - Widget 单测（masked_sentence_tile_test）验证 tile 正文→onPlayFromTap 分发
    // - 复述 Screen 单测验证 onPlayFromTap → player.seekToSentence 的接线
    // 盲听 Screen 接入是同款代码（_handleSentencePlayFrom + onSentencePlayFrom 透传），不重复测。

    testWidgets('盲听遮盖句子的长按菜单复用收藏切换入口', (tester) async {
      final trackingPlayer = _TrackingBlindListenPlayer(
        const BlindListenPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: 2,
          displayMode: BlindListenDisplayMode.hideAll,
        ),
        _testParagraphs(),
      );
      await tester.pumpWidget(
        createTestWidget(playerFactory: (_) => trackingPlayer),
      );
      await tester.pumpAndSettle();
      await tester.longPress(
        find.byKey(const ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-0')),
      );
      await tester.pumpAndSettle();
      expect(trackingPlayer.bookmarkCalls, 0);
      await tester.tap(
        find.byKey(const ValueKey('sentence-menu-toggleBookmark')),
      );
      await tester.pumpAndSettle();
      expect(trackingPlayer.bookmarkCalls, 1);
      expect(trackingPlayer.lastBookmarkedSentenceIndex, 0);
      expect(find.text('Sentence saved'), findsOneWidget);
    });

    testWidgets('点击右侧收藏按钮直接切换收藏，不进入讲解页', (tester) async {
      final trackingPlayer = _TrackingBlindListenPlayer(
        const BlindListenPlayerState(
          currentParagraphIndex: 0,
          totalParagraphs: 2,
          currentRepeatCount: 1,
          displayMode: BlindListenDisplayMode.hideAll,
        ),
        _testParagraphs(),
      );

      await tester.pumpWidget(
        createTestWidget(playerFactory: (_) => trackingPlayer),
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
      expect(find.text('Sentence Detail'), findsNothing);
    });
  });
}
