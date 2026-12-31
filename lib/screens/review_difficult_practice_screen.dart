/// 复习难句补练页面
///
/// 仅加载已标记为难句的句子，逐句执行：
/// 1. 盲听一遍（不显示字幕）
/// 2. 句间停顿 → 自动推进下一句
/// 3. 用户可随时「偷看」字幕或按「听不懂」进入跟读模式
/// 4. 跟读模式：播放句子（显示字幕）→ 自动录音 → 评分 → 倒计时 → 下一遍
///
/// 录音通过 [SpeechRecordingController] 驱动（跟读专用控制器）。
/// 录音回放通过 [AudioPlaybackService] 播放本地 .m4a 文件。
///
/// 交互与逐句精听页面（IntensiveListenPlayerScreen）一致。
/// R1+ 可取消难句标记（听懂的句子 unbookmark）。
/// 完成后弹完成对话框，支持"继续下一步"或"返回计划"。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/sign_in_required_dialog.dart';
import '../models/media_learning_startup.dart';
import '../models/practice_completion_result.dart';
import '../models/word_highlight_binding.dart';
import '../widgets/common/cloud_recognition_guide.dart';
import '../widgets/speech_permission_dialog.dart';
import '../database/enums.dart';
import '../features/chatbot/widgets/sentence_chat_button.dart';
import '../features/chatbot/sentence_passage.dart';
import '../features/dictation/domain/sentence_practice_mode.dart';
import '../features/dictation/providers/dictation_session_provider.dart';
import '../features/dictation/widgets/dictation_practice_view.dart';
import '../features/dictation/widgets/sentence_practice_mode_button.dart';
import '../features/dictation/widgets/sentence_practice_mode_labels.dart';
import '../providers/difficult_practice_prefs_provider.dart';
import '../widgets/practice/subtitle_mask_button.dart';
import '../features/rating_prompt/rating_prompt_providers.dart';
import '../l10n/app_localizations.dart';
import '../providers/learning_plan_provider.dart';
import '../providers/learning_progress_provider.dart';
import '../providers/learning_settings_provider.dart';
import '../providers/learning_session/learning_session_provider.dart';
import '../providers/learning_session/review_difficult_practice_provider.dart';
import '../providers/media_engine/media_engine_provider.dart';
import '../providers/speech/speech_recording_controller.dart';
import '../utils/wakelock_mixin.dart';
import '../providers/sentence_ai_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/dialogs/free_play_complete_dialog.dart';
import '../widgets/dialogs/step_complete_dialog.dart';
import '../widgets/review/review_briefing_sheet.dart';
import '../widgets/difficult_practice/difficult_practice_settings_sheet.dart';
import '../widgets/practice/selectable_sentence_text.dart';
import '../widgets/player_hotkey_scope.dart';
import '../models/speech_practice_models.dart';
import '../services/app_logger.dart';
import '../providers/repeat_flow/repeat_flow_phase.dart';
import '../providers/repeat_flow/repeat_flow_state.dart';
import '../widgets/common/countdown_ring.dart';
import '../widgets/common/recording_button.dart' show RecordingButtonMode;
import '../widgets/common/repeat_practice_panel.dart';
import '../widgets/common/repeat_recording_review_mixin.dart';
import '../widgets/practice/practice_normal_mode_view.dart';
import '../widgets/dictionary/dictionary_panel_host.dart';
import '../widgets/practice/sentence_explanation_view.dart';
import '../widgets/common/bookmark_toggle_row.dart';
import '../widgets/common/playback_controls.dart';
import '../widgets/common/practice_playback_footer.dart';
import '../widgets/common/practice_media_split_layout.dart';
import '../widgets/common/practice_media_startup_host.dart';
import '../widgets/common/practice_media_presentation_host.dart';
import '../widgets/practice/practice_progress_section.dart';
import '../widgets/practice/practice_play_count_label.dart';
import '../widgets/practice/practice_sentence_pager.dart';
import '../widgets/study/study_activity_detector.dart';

/// 复习难句补练页面
class ReviewDifficultPracticeScreen extends ConsumerStatefulWidget {
  /// 合集 ID（独立音频路由时为 null）
  final String? collectionId;

  /// 音频项 ID
  final String audioItemId;

  /// 媒体入口的延迟启动命令；普通或已初始化路由为 null。
  final MediaLearningStartup? mediaStartup;

  const ReviewDifficultPracticeScreen({
    super.key,
    this.collectionId,
    required this.audioItemId,
    this.mediaStartup,
  });

  @override
  ConsumerState<ReviewDifficultPracticeScreen> createState() =>
      _ReviewDifficultPracticeScreenState();
}

class _ReviewDifficultPracticeScreenState
    extends ConsumerState<ReviewDifficultPracticeScreen>
    with WakelockMixin, RepeatRecordingReviewMixin {
  @override
  RepeatFlowPhase? get repeatFlowPhase =>
      ref.read(reviewDifficultPracticeProvider).repeatFlowState?.phase;

  @override
  void completeRecordingReview(int reviewId) => ref
      .read(reviewDifficultPracticeProvider.notifier)
      .repeatEngine
      ?.completeRecordingReview(reviewId);

  WordHighlightSource _wordHighlightSource() {
    final engine = ref.read(mediaEngineProvider.notifier);
    return WordHighlightSource(
      audioItemId: widget.audioItemId,
      positionStream: engine.wordHighlightPositionStream,
      currentPosition: engine.wordHighlightPosition,
      playbackStatus: engine.wordHighlightPlaybackStatus,
      playbackStatusStream: engine.wordHighlightPlaybackStatusStream,
    );
  }

  /// 难句补练与逐句精听共用的横向分页控制器。
  final PracticeSentencePagerController _sentencePager =
      PracticeSentencePagerController();

  /// 是否正在退出页面，防止退出过程中 listener 触发弹窗
  bool _isExiting = false;

  /// 词典面板宿主（返回/退出时先关面板的 guard 用）
  final GlobalKey<DictionaryPanelHostState> _dictPanelHostKey =
      GlobalKey<DictionaryPanelHostState>();

  /// 是否正在显示完成弹窗，防止重复弹窗
  bool _isShowingDialog = false;

  ProviderSubscription<ReviewDifficultPracticeState>? _playerSubscription;
  ProviderSubscription<DictationSession>? _dictationSubscription;
  bool _speechReady = false;
  bool _mediaStartupReady = false;
  bool _autoPlayScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final ok = await ensureSpeechReadyForSubStage(
        context,
        ref,
        SubStageType.reviewDifficultPractice,
      );
      if (!mounted) return;
      if (!ok) {
        await widget.mediaStartup?.cancel();
        if (!mounted) return;
        if (context.canPop()) context.pop();
        return;
      }
      _speechReady = true;
      _maybeStartPlaying();
    });
    // 作答只由可见句子订阅；页面持有订阅，切句或切换模式时才不会被自动释放。
    _dictationSubscription = ref.listenManual(
      dictationSessionProvider(widget.audioItemId),
      (_, _) {},
    );
    _playerSubscription = ref.listenManual<ReviewDifficultPracticeState>(
      reviewDifficultPracticeProvider,
      _handlePlayerStateChanged,
    );
  }

  /// 媒体与录音权限均准备完成后，只启动一次难句补练。
  void _maybeStartPlaying() {
    final mediaReady = widget.mediaStartup == null || _mediaStartupReady;
    if (!_speechReady || !mediaReady || _autoPlayScheduled) return;
    _autoPlayScheduled = true;
    final player = ref.read(reviewDifficultPracticeProvider.notifier);
    player.syncRecordingMode();
    unawaited(player.startPlaying());
  }

  void _handleMediaStartupReady() {
    if (!mounted || _mediaStartupReady) return;
    setState(() => _mediaStartupReady = true);
    _maybeStartPlaying();
  }

  Future<void> _handleMediaStartupExit() async {
    await widget.mediaStartup?.cancel();
    if (mounted) context.pop();
  }

  @override
  void dispose() {
    _playerSubscription?.close();
    _dictationSubscription?.close();
    super.dispose();
  }

  /// 取消录音
  Future<void> _cancelRecordingAndPlayback() async {
    await ref
        .read(speechRecordingControllerProvider.notifier)
        .cancelActiveRecording();
  }

  /// 处理退出
  Future<void> _handleExit() async {
    // 词典面板开着时本次返回只关面板，不退出页面
    if (_dictPanelHostKey.currentState?.closeIfOpen() ?? false) return;
    _isExiting = true;
    await _cancelRecordingAndPlayback();
    final player = ref.read(reviewDifficultPracticeProvider.notifier);
    player.pause();
    if (!mounted) return;

    final session = ref.read(learningSessionProvider);
    final l10n = AppLocalizations.of(context)!;

    // 自由练习模式直接退出
    if (session.isFreePlay) {
      await _exit();
      return;
    }

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.exitReviewDifficultPracticeTitle),
        content: Text(l10n.exitReviewDifficultPracticeConfirmMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.confirmExit),
          ),
        ],
      ),
    );

    if (confirm != true || !mounted) {
      _isExiting = false;
      return;
    }

    await _exit();
  }

  /// 执行退出（保存断点、释放录音后退出）
  Future<void> _exit() async {
    _isExiting = true;
    await ref.read(speechRecordingControllerProvider.notifier).fullReset();

    // 保存当前句子索引作为断点
    final session = ref.read(learningSessionProvider);
    final player = ref.read(reviewDifficultPracticeProvider.notifier);
    await ref
        .read(learningProgressProvider.notifier)
        .saveDifficultPracticeSentenceIndex(
          widget.audioItemId,
          player.currentIndex,
          isFreePlay: session.isFreePlay,
        );

    await ref.read(learningSessionProvider.notifier).exitLearningMode();
    if (mounted) context.pop();
  }

  /// 切换当前句子的难句标记
  Future<void> _handleToggleDifficult() async {
    final current = ref
        .read(reviewDifficultPracticeProvider.notifier)
        .currentSentence;
    if (current != null &&
        !current.isBookmarked &&
        !await ensureSignedInForFavorite(context: context, ref: ref)) {
      return;
    }
    await ref
        .read(reviewDifficultPracticeProvider.notifier)
        .toggleCurrentBookmark(widget.audioItemId);
  }

  void _handlePlayerStateChanged(
    ReviewDifficultPracticeState? prev,
    ReviewDifficultPracticeState next,
  ) {
    handleRepeatFlowPhaseChanged(
      prev?.repeatFlowState?.phase,
      next.repeatFlowState?.phase,
    );
    if (prev != null &&
        prev.currentSentenceIndex != next.currentSentenceIndex) {
      // 查词会话绑定在当前句上，跨句存活会把焦点投影到离屏页。
      _dictPanelHostKey.currentState?.closeIfOpen();
      ref.read(speechRecordingControllerProvider.notifier).clearRecording();
    }

    if (prev != null && !_isExiting) {
      if (!prev.stepFinished && next.stepFinished) {
        shortenIdleTimeout(5);
        unawaited(_handleCompleted());
      }
    }

    if (prev?.isManualMode != next.isManualMode) {
      ref.read(reviewDifficultPracticeProvider.notifier).syncRecordingMode();
    }

    if (next.isPauseBetweenPlays &&
        next.isManualMode &&
        !next.isCountdownPaused) {
      ref.read(reviewDifficultPracticeProvider.notifier).pauseCountdown();
    }
  }

  /// 获取当前步骤上下文
  ({int stepIndex, int totalSteps, String stageName, bool isLastStep})
  _getStepContext() {
    final l10n = AppLocalizations.of(context)!;
    final plan = ref.read(learningPlanForAudioProvider(widget.audioItemId));
    final progress = ref
        .read(learningProgressProvider)
        .progressMap[widget.audioItemId];

    if (progress == null) {
      return (stepIndex: 0, totalSteps: 1, stageName: '', isLastStep: true);
    }

    final stage = progress.currentStage;
    final currentSub = progress.currentSubStage;
    final planned = plan.subStagesFor(stage);
    final currentIdx = planned.indexOf(currentSub);
    // 大阶段内可乱序完成：「最后一步」指当前大阶段最后一个未处理的子步骤
    final isLast = progress.isLastUnhandledSubStage(
      plan,
      ref.read(learningProgressProvider).completionsFor(widget.audioItemId),
    );

    return (
      stepIndex: currentIdx >= 0 ? currentIdx : planned.length,
      totalSteps: planned.length,
      stageName: reviewStageLabel(l10n, stage),
      isLastStep: isLast,
    );
  }

  /// 处理完成
  Future<void> _handleCompleted() async {
    if (_isShowingDialog || _isExiting || !mounted) return;
    _isShowingDialog = true;
    // 自动播完与末句点完成都走这里。完成弹窗期间不计学习时长；关闭弹窗或
    // 重新练习时恢复，确认完成后随页面退出停止。
    ref.read(reviewDifficultPracticeProvider.notifier).pauseStudySession();

    // 完成时释放录音
    await ref.read(speechRecordingControllerProvider.notifier).fullReset();

    final session = ref.read(learningSessionProvider);

    // 自由练习模式：弹窗询问"完成"或"再练一遍"
    if (session.isFreePlay) {
      if (!mounted) return;
      final playerState = ref.read(reviewDifficultPracticeProvider);
      final l10n = AppLocalizations.of(context)!;

      // 弹窗前清除断点
      await ref
          .read(learningProgressProvider.notifier)
          .saveDifficultPracticeSentenceIndex(
            widget.audioItemId,
            null,
            isFreePlay: true,
          );

      if (!mounted) return;

      await handleFreePlayComplete(
        context: context,
        title: l10n.reviewDifficultPracticeCompleteTitle,
        stats: [
          (
            value: '${playerState.totalSentences}',
            label: l10n.statDifficultSentences,
          ),
        ],
        onStudyAgain: () async {
          ref
              .read(reviewDifficultPracticeProvider.notifier)
              .resumeStudySession();
          await ref
              .read(reviewDifficultPracticeProvider.notifier)
              .resetToStart();
        },
        onExit: () async {
          _isExiting = true;
          await ref
              .read(learningSessionProvider.notifier)
              .recordCatchUpCompletionIfAny(widget.audioItemId);
          await ref.read(learningSessionProvider.notifier).exitLearningMode();
          await recordRatingTaskCompletion(
            () => ref.read(ratingPromptTaskCompletionStoreProvider),
          );
          if (mounted) context.pop();
        },
      );
      // 自由练习完成弹窗也可能被系统返回键关闭，关闭后继续累计页面学习时长。
      if (!_isExiting && mounted) {
        ref.read(reviewDifficultPracticeProvider.notifier).resumeStudySession();
      }
      _isShowingDialog = false;
      return;
    }

    final playerState = ref.read(reviewDifficultPracticeProvider);
    final stepCtx = _getStepContext();

    if (!mounted) return;

    final l10n = AppLocalizations.of(context)!;
    final result = await showStepCompleteDialog(
      context: context,
      title: l10n.reviewDifficultPracticeCompleteTitle,
      stats: [
        (
          value: '${playerState.totalSentences}',
          label: l10n.statDifficultSentences,
        ),
      ],
      stepIndex: stepCtx.stepIndex,
      totalSteps: stepCtx.totalSteps,
      stageName: stepCtx.stageName,
      isLastStep: stepCtx.isLastStep,
    );

    if (!mounted) return;
    if (result == null) {
      ref.read(reviewDifficultPracticeProvider.notifier).resumeStudySession();
      _isShowingDialog = false;
      return;
    }

    AppLogger.log(
      'ReviewDifficultPracticeScreen',
      '完成弹窗选择 audio=${widget.audioItemId} '
          'action=${result.action.name} stage=${stepCtx.stageName} '
          'isLastStep=${stepCtx.isLastStep}',
    );

    // 用户确认后：清除断点 + 标记完成
    try {
      await ref
          .read(learningProgressProvider.notifier)
          .saveDifficultPracticeSentenceIndex(
            widget.audioItemId,
            null,
            isFreePlay: false,
          );
      await ref
          .read(learningProgressProvider.notifier)
          .completeCurrentSubStage(widget.audioItemId);
      // 仅用户确认完成对话框后的正常结束才记为任务完成，供评分提醒判断。
      await recordRatingTaskCompletion(
        () => ref.read(ratingPromptTaskCompletionStoreProvider),
      );
    } catch (e) {
      debugPrint('难句补练完成处理出错: $e');
    }

    _isExiting = true;
    await ref.read(learningSessionProvider.notifier).exitLearningMode();
    if (!mounted) return;

    context.pop(PracticeCompletionResult.completed);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final mediaReady = widget.mediaStartup == null || _mediaStartupReady;
    final showPlaybackSpeedButton = ref.watch(
      learningSettingsProvider.select((s) => s.showPlaybackSpeedButton),
    );

    // select 过滤倒计时 tick（100ms 一次的 remaining 变化），避免整页频繁 rebuild
    // 导致 TapGestureRecognizer 被反复 dispose/重建，点击单词无法触发词典弹窗。
    ref.watch(
      reviewDifficultPracticeProvider.select(
        (s) => (
          s.currentSentenceIndex,
          s.totalSentences,
          s.currentPlayCount,
          s.isPlaying,
          s.isPauseBetweenPlays,
          s.isAnnotationMode,
          s.isTextRevealed,
          s.isCountdownPaused,
          s.stepFinished,
          s.bookmarkVersion,
          s.isManualMode,
          s.settings,
          s.repeatFlowState?.phase.runtimeType,
          // 倒计时暂停状态独立监听，否则点暂停时 phase.runtimeType 不变，
          // 页面不 rebuild，快进按钮等依赖 isPaused 的渲染会停留在旧值。
          s.repeatFlowState?.phase is WaitingInterval
              ? (s.repeatFlowState!.phase as WaitingInterval).isPaused
              : false,
          s.repeatFlowState?.repeatIndex,
          s.repeatFlowState?.isReviewPlaybackActive,
          s.repeatFlowState?.recordingScore,
          s.sentenceFlowState?.phase.runtimeType,
          s.hasVideo,
        ),
      ),
    );
    final playerState = ref.read(reviewDifficultPracticeProvider);
    final player = ref.read(reviewDifficultPracticeProvider.notifier);

    // watch 录音相关状态（仅监听 build 中实际使用的字段，避免转录更新触发重建）
    ref.watch(
      speechRecordingControllerProvider.select(
        (s) => (s.phase, s.currentAttempt, s.promptId, s.isVoiceActive),
      ),
    );
    final turnState = ref.read(speechRecordingControllerProvider);
    ref.listen(speechRecordingControllerProvider, (previous, next) {
      guideCloudRecognitionFailure(
        context,
        ref,
        previous?.currentAttempt,
        next.currentAttempt,
      );
    });

    // 跟读模式下录音状态变化由 RepeatFlowEngine 内部处理，无需 Screen 层桥接。
    // 盲听模式下不涉及录音。

    final currentSentence = player.currentSentence;
    final currentAttempt = turnState.currentAttempt;
    // 跟读模式用 engine 的 promptId，盲听模式无录音
    final currentPromptId = playerState.isAnnotationMode
        ? (player.repeatEngine?.currentPromptId ?? '')
        : '';

    // 跟读模式下自动录音由 RepeatFlowEngine 内部驱动，无需 Screen 触发。

    final practiceMode = playerState.settings.practiceMode;
    final isSubtitleMasked = ref.watch(
      difficultPracticePrefsProvider.select(
        (p) => p.maybe(kDifficultPracticeSharedSlot)?.isSubtitleMasked ?? false,
      ),
    );
    // 听写时键盘会占去大半屏幕，收起进度信息，把空间留给作答区。
    // 盲听不订阅键盘状态，布局与重建时机保持不变。
    final isKeyboardOpen =
        practiceMode.isDictation && MediaQuery.viewInsetsOf(context).bottom > 0;

    // 句子时长和时间戳
    final hasDuration =
        currentSentence != null && currentSentence.duration > Duration.zero;
    final durationText = hasDuration
        ? l10n.sentenceDuration(
            (currentSentence.duration.inMilliseconds / 1000.0).toStringAsFixed(
              1,
            ),
          )
        : null;
    return StudyActivityDetector(
      onActivity: player.markStudyActivity,
      child: wakelockBody(
        child: LearningHotkeyScope(
          onPlayPause: mediaReady ? _handleCenter : () {},
          onPrevious: mediaReady
              ? () => _handlePrevious(source: 'hotkey')
              : () {},
          onNext: mediaReady ? () => _handleNext(source: 'hotkey') : () {},
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              mediaReady ? _handleExit() : _handleMediaStartupExit();
            },
            child: PracticeMediaPresentationHost(
              enabled: playerState.hasVideo,
              audioItemId: widget.audioItemId,
              isPlaying: _isCurrentPlaybackActive(playerState),
              onPlayPause: _handleCenter,
              fillVisualSurface: true,
              builder: (context, presentation, mediaSurface) => Scaffold(
                appBar: presentation.expanded
                    ? null
                    : AppBar(
                        actionsPadding: const EdgeInsets.only(
                          right: AppSpacing.s,
                        ),
                        title: Text(l10n.reviewDifficultPracticeTitle),
                        centerTitle: true,
                        leading: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: mediaReady
                              ? _handleExit
                              : _handleMediaStartupExit,
                        ),
                        actions: mediaReady
                            ? [
                                // AI 助手入口：打开前暂停自动推进（同设置按钮的处理）。
                                SentenceChatButton(
                                  target: SentenceChatTarget(
                                    text: currentSentence?.text ?? '',
                                    audioItemId: widget.audioItemId,
                                    sentenceIndex: currentSentence?.index,
                                  ),
                                  onBeforeOpen: () {
                                    // 结束查词，避免选区操作条和词典面板留在 AI 助教弹窗后面。
                                    _dictPanelHostKey.currentState
                                        ?.closeIfOpen();
                                    if (playerState.isAnnotationMode) {
                                      player.repeatEngine?.onUserInteraction();
                                    } else {
                                      player
                                          .enterWaitingForUserInSentenceFlow();
                                    }
                                  },
                                ),
                                IconButton(
                                  icon: const Icon(Icons.tune),
                                  onPressed: () {
                                    final player = ref.read(
                                      reviewDifficultPracticeProvider.notifier,
                                    );
                                    if (playerState.isAnnotationMode) {
                                      player.repeatEngine?.onUserInteraction();
                                    } else {
                                      player
                                          .enterWaitingForUserInSentenceFlow();
                                    }
                                    showDifficultPracticeSettingsSheet(
                                      context: context,
                                    );
                                  },
                                ),
                              ]
                            : const [],
                      ),
                // 词典面板宿主：面板内嵌 body、非 modal（显示期间正文可继续点词）
                body: PracticeMediaStartupHost(
                  startup: widget.mediaStartup,
                  onReady: _handleMediaStartupReady,
                  buildBody: (status) => presentation.expanded
                      ? mediaSurface
                      : PracticeMediaSplitLayout(
                          media: playerState.hasVideo ? mediaSurface : null,
                          isMediaResizable: presentation.visualTrackVisible,
                          videoAspectRatio: presentation.videoAspectRatio,
                          startupStatus: status,
                          panelHostBuilder: (child) => DictionaryPanelHost(
                            key: _dictPanelHostKey,
                            child: child,
                          ),
                          content: Column(
                            children: [
                              if (!isKeyboardOpen) ...[
                                // 进度区域
                                PracticeProgressBar(
                                  current: playerState.currentSentenceIndex + 1,
                                  total: playerState.totalSentences,
                                  elapsed: currentSentence?.startTime,
                                  remaining:
                                      player.sentences.isEmpty ||
                                          currentSentence == null
                                      ? null
                                      : player.sentences.last.endTime -
                                            currentSentence.startTime,
                                  onSeek: (i) => ref
                                      .read(
                                        reviewDifficultPracticeProvider
                                            .notifier,
                                      )
                                      .goToSentence(i),
                                ),
                                PracticeSentenceInfoRow(
                                  progressText: l10n
                                      .reviewDifficultPracticeProgress(
                                        playerState.currentSentenceIndex + 1,
                                        playerState.totalSentences,
                                      ),
                                  durationText: durationText,
                                  // 收藏操作固定在进度信息行，避免盲听/跟读切换时发生位移。
                                  trailing: BookmarkToggleRow(
                                    isDifficult:
                                        currentSentence?.isBookmarked ?? true,
                                    onTap: _handleToggleDifficult,
                                  ),
                                ),
                              ],

                              // 主体内容：盲听/跟读 双态切换
                              // 固定 key：上方进度信息收起时保留分页与输入状态。
                              Expanded(
                                key: const ValueKey('review-difficult-content'),
                                child: PracticeSentencePager(
                                  controller: _sentencePager,
                                  pageViewKey: const ValueKey(
                                    'review-difficult-practice-sentence-page-view',
                                  ),
                                  currentIndex:
                                      playerState.currentSentenceIndex,
                                  itemCount: player.sentences.length,
                                  horizontalPadding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.m,
                                  ),
                                  onSentenceSettled: (index) =>
                                      _navigateToSentence(
                                        index,
                                        source: 'swipe',
                                      ),
                                  itemBuilder: (context, sentenceIndex) {
                                    final sentence =
                                        player.sentences[sentenceIndex];
                                    final isActivePage =
                                        sentenceIndex ==
                                        playerState.currentSentenceIndex;
                                    final wordHighlightSource = isActivePage
                                        ? _wordHighlightSource()
                                        : null;
                                    final wordHighlightBinding =
                                        wordHighlightSource == null
                                        ? null
                                        : WordHighlightBinding(
                                            source: wordHighlightSource,
                                            sentenceStartMs: sentence
                                                .startTime
                                                .inMilliseconds,
                                            sentenceEndMs:
                                                sentence.endTime.inMilliseconds,
                                          );
                                    final showAnnotationContent =
                                        isActivePage &&
                                        playerState.isAnnotationMode;

                                    if (showAnnotationContent) {
                                      return Column(
                                        children: [
                                          Expanded(
                                            child: SentenceExplanationView(
                                              text: sentence.text,
                                              showSentenceText:
                                                  !isSubtitleMasked ||
                                                  turnState.hasFinalFeedbackFor(
                                                    currentPromptId,
                                                  ),
                                              aiNotifier: ref.read(
                                                sentenceAiNotifierProvider,
                                              ),
                                              audioItemId: widget.audioItemId,
                                              wordHighlightSource:
                                                  wordHighlightSource,
                                              senseGroupRangePlayback: player
                                                  .senseGroupRangePlayback,
                                              sentenceIndex:
                                                  player.currentIndex,
                                              sentenceStartMs: sentence
                                                  .startTime
                                                  .inMilliseconds,
                                              sentenceEndMs: sentence
                                                  .endTime
                                                  .inMilliseconds,
                                              highlightedSegments:
                                                  currentAttempt
                                                      ?.referenceSegments,
                                              onStopMainPlayer: () {
                                                player.repeatEngine
                                                    ?.enterWaitingForUser();
                                              },
                                              onToolbarButtonTapped: () {
                                                player.repeatEngine
                                                    ?.onUserInteraction();
                                              },
                                            ),
                                          ),
                                          _buildAnnotationMiddlePanel(
                                            playerState: playerState,
                                            turnState: turnState,
                                            currentAttempt: currentAttempt,
                                            currentPromptId: currentPromptId,
                                            l10n: l10n,
                                            theme: theme,
                                          ),
                                        ],
                                      );
                                    }

                                    if (practiceMode.isDictation) {
                                      return DictationPracticeView(
                                        // 切换模式后重建作答区，避免沿用上一模式的焦点。
                                        key: ValueKey(
                                          'review-difficult-dictation-'
                                          '$sentenceIndex-${practiceMode.name}',
                                        ),
                                        itemId: widget.audioItemId,
                                        exerciseKey: (
                                          // 难句列表会增删，用原文句序区分题目。
                                          sentenceIndex: sentence.index,
                                          text: sentence.text,
                                          mode: practiceMode,
                                          blankRatioPercent: playerState
                                              .settings
                                              .blankRatioPercent,
                                        ),
                                        isActive: isActivePage,
                                        isLast:
                                            sentenceIndex >=
                                            playerState.totalSentences - 1,
                                        lookupOrigin: DictionaryLookupOrigin(
                                          audioItemId: widget.audioItemId,
                                          sentenceIndex: sentence.index,
                                          sentenceText: sentence.text,
                                          sentenceStartMs:
                                              sentence.startTime.inMilliseconds,
                                          sentenceEndMs:
                                              sentence.endTime.inMilliseconds,
                                        ),
                                        onInputChanged:
                                            player.markStudyActivity,
                                        onChecked: player
                                            .enterWaitingForUserInSentenceFlow,
                                        onNext: () =>
                                            _handleNext(source: 'dictation'),
                                        onUnclear: player.enterAnnotationMode,
                                        onBeforeLookup: player
                                            .enterWaitingForUserInSentenceFlow,
                                      );
                                    }

                                    return PracticeNormalModeView(
                                      l10n: l10n,
                                      theme: theme,
                                      horizontalPadding: EdgeInsets.zero,
                                      isTextRevealed:
                                          isActivePage &&
                                          playerState.isTextRevealed,
                                      onPeekToggle: () {
                                        player
                                            .enterWaitingForUserInSentenceFlow();
                                        player.setTextRevealed(
                                          !playerState.isTextRevealed,
                                        );
                                      },
                                      onUnclear: () =>
                                          player.enterAnnotationMode(),
                                      onToggleMark: _handleToggleDifficult,
                                      isDifficult: sentence.isBookmarked,
                                      showBookmarkRow: false,
                                      sentenceText: sentence.text,
                                      wordHighlightBinding:
                                          wordHighlightBinding,
                                      lookupOrigin: DictionaryLookupOrigin(
                                        audioItemId: widget.audioItemId,
                                        sentenceIndex: sentence.index,
                                        sentenceText: sentence.text,
                                        sentenceStartMs:
                                            sentence.startTime.inMilliseconds,
                                        sentenceEndMs:
                                            sentence.endTime.inMilliseconds,
                                      ),
                                      onBeforeLookup: () => player
                                          .enterWaitingForUserInSentenceFlow(),
                                    );
                                  },
                                ),
                              ),

                              PracticePlaybackFooter(
                                canGoPrev: playerState.currentSentenceIndex > 0,
                                isLast:
                                    playerState.currentSentenceIndex >=
                                    playerState.totalSentences - 1,
                                centerIcon: _buildFooterCenterIcon(playerState),
                                centerRing: Consumer(
                                  builder: (context, ref, _) {
                                    final countdown = ref.watch(
                                      reviewDifficultPracticeProvider.select(
                                        _selectCenterCountdown,
                                      ),
                                    );
                                    if (countdown == null) {
                                      return const SizedBox.shrink();
                                    }
                                    return PlaybackCountdownRing(
                                      total: countdown.total,
                                      isPaused: countdown.isPaused,
                                      isFastForward: countdown.isFastForward,
                                    );
                                  },
                                ),
                                onPrevious: () =>
                                    _handlePrevious(source: 'footer'),
                                onNext: () => _handleNext(source: 'footer'),
                                onCenter: _handleCenter,
                                studyElapsed: () => player.elapsed,
                                isManualMode: playerState.isManualMode,
                                // 听写不受控制模式影响，改为显示练习模式。
                                modeLabel:
                                    !playerState.isAnnotationMode &&
                                        practiceMode.isDictation
                                    ? practiceMode.label(l10n)
                                    : null,
                                // 盲听页切换练习模式，跟读页切换字幕遮蔽。
                                trailingControl: playerState.isAnnotationMode
                                    ? SubtitleMaskButton(
                                        key: const ValueKey(
                                          'review-difficult-subtitle-mask-button',
                                        ),
                                        isMasked: isSubtitleMasked,
                                        onChanged: _setSubtitleMasked,
                                      )
                                    : SentencePracticeModeButton(
                                        mode: practiceMode,
                                        onChanged: _handlePracticeModeSelected,
                                      ),
                                playCountText: _buildPlayCountText(
                                  playerState,
                                  l10n,
                                ),
                                playbackSpeed: showPlaybackSpeedButton
                                    ? playerState.settings.playbackSpeed
                                    : null,
                                onPlaybackSpeedChanged: showPlaybackSpeedButton
                                    ? _handlePlaybackSpeedSelected
                                    : null,
                                l10n: l10n,
                                theme: theme,
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _setSubtitleMasked(bool value) {
    AppLogger.log('RDP Screen', '切换字幕遮蔽: masked=$value');
    unawaited(
      ref
          .read(difficultPracticePrefsProvider.notifier)
          .setSubtitleMasked(kDifficultPracticeSharedSlot, value),
    );
  }

  /// 与设置面板共用同一份设置，持久化与同步由 `updateSettings` 负责。
  void _handlePracticeModeSelected(SentencePracticeMode mode) {
    // 查词会话绑定在当前内容上，切换模式后原内容会被替换。
    _dictPanelHostKey.currentState?.closeIfOpen();
    final settings = ref.read(reviewDifficultPracticeProvider).settings;
    unawaited(
      ref
          .read(reviewDifficultPracticeProvider.notifier)
          .updateSettings(settings.copyWith(practiceMode: mode)),
    );
  }

  /// 跟读模式中间区域（与跟读页面架构一致）
  Widget _buildAnnotationMiddlePanel({
    required ReviewDifficultPracticeState playerState,
    required SpeechRecordingState turnState,
    required SpeechPracticeAttempt? currentAttempt,
    required String currentPromptId,
    required AppLocalizations l10n,
    required ThemeData theme,
  }) {
    final flowState = playerState.repeatFlowState;
    if (flowState == null) return const SizedBox.shrink();
    final engine = ref
        .read(reviewDifficultPracticeProvider.notifier)
        .repeatEngine;

    final isPlaying = flowState.phase is PlayingPrompt;
    final isInPause = flowState.isInPause;
    final effectivePromptId = engine?.currentPromptId ?? currentPromptId;
    final isRecording = turnState.isRecordingPrompt(effectivePromptId);
    final recordingMode = isRecording
        ? RecordingButtonMode.recording
        : RecordingButtonMode.idle;
    final isProcessing =
        turnState.promptId == effectivePromptId &&
        turnState.phase == SpeechRecordingPhase.processing;

    return RepeatPracticePanel(
      l10n: l10n,
      theme: theme,
      recordingMode: recordingMode,
      isVoiceActive: turnState.isVoiceActive,
      isProcessing: isProcessing,
      currentAttempt: currentAttempt,
      hintText: isPlaying ? l10n.listenAndRepeatListenHint : null,
      isInPause: isInPause,
      onRecordTap: () {
        if (engine == null) return;
        unawaited(engine.onRecordButtonTapped());
      },
      onBeforePlayback: engine != null
          ? () => engine.prepareForPlayback()
          : null,
      ratingPreviewControllerFactory: () =>
          ref.read(repeatRecordingPreviewProvider),
    );
  }

  PlaybackToggleIcon _buildFooterCenterIcon(
    ReviewDifficultPracticeState playerState,
  ) {
    final flowState = playerState.repeatFlowState;
    if (playerState.isAnnotationMode && flowState != null) {
      return _isRepeatPromptPlaybackActive(flowState)
          ? PlaybackToggleIcon.pause
          : PlaybackToggleIcon.play;
    }
    return _isSentenceFlowPlaybackActive(playerState)
        ? PlaybackToggleIcon.pause
        : PlaybackToggleIcon.play;
  }

  bool _isRepeatPromptPlaybackActive(RepeatFlowState flowState) {
    // 遍间倒计时仍是播放循环的一部分，主按钮显示暂停。
    return flowState.phase is PlayingPrompt || flowState.isCountingDown;
  }

  bool _isSentenceFlowPlaybackActive(ReviewDifficultPracticeState state) {
    if (_isAutoFlowInterval(state)) return true;
    return state.isPlaying &&
        !state.isPauseBetweenPlays &&
        !state.isPauseBetweenSentences;
  }

  bool _isCurrentPlaybackActive(ReviewDifficultPracticeState state) {
    final repeatState = state.repeatFlowState;
    if (state.isAnnotationMode && repeatState != null) {
      return _isRepeatPromptPlaybackActive(repeatState);
    }
    return _isSentenceFlowPlaybackActive(state);
  }

  String _buildPlayCountText(
    ReviewDifficultPracticeState playerState,
    AppLocalizations l10n,
  ) {
    if (playerState.isAnnotationMode && playerState.repeatFlowState != null) {
      final flowState = playerState.repeatFlowState!;
      return formatPracticePlayCount(
        l10n,
        currentCount: flowState.repeatIndex + 1,
        totalCount: playerState.targetRepeatCount,
      );
    }
    return formatPracticePlayCount(
      l10n,
      currentCount: playerState.currentPlayCount,
      totalCount: playerState.isManualMode
          ? 1
          : playerState.settings.blindListenRepeatCount,
    );
  }

  /// 播放栏速度按钮与设置面板走同一更新路径，保证两处行为一致。
  void _handlePlaybackSpeedSelected(double speed) {
    final settings = ref.read(reviewDifficultPracticeProvider).settings;
    ref
        .read(reviewDifficultPracticeProvider.notifier)
        .updateSettings(settings.copyWith(playbackSpeed: speed));
  }

  void _handlePrevious({required String source}) {
    final playerState = ref.read(reviewDifficultPracticeProvider);
    final target = playerState.currentSentenceIndex - 1;
    AppLogger.log(
      'RDP-Navigation',
      'event=previous-request source=$source '
          'mode=${playerState.isAnnotationMode ? 'annotation' : 'practice'} '
          'fromIndex=${playerState.currentSentenceIndex} targetIndex=$target '
          'totalSentences=${playerState.totalSentences}',
    );
    if (target < 0) {
      AppLogger.log(
        'RDP-Navigation',
        'event=previous-request-ignored source=$source '
            'reason=first-sentence currentIndex=${playerState.currentSentenceIndex}',
      );
      return;
    }
    unawaited(
      _sentencePager.animateAndCommit(
        target,
        source: '$source-previous',
        commit: () => _navigateToSentence(target, source: '$source-previous'),
      ),
    );
  }

  void _handleNext({required String source}) {
    final playerState = ref.read(reviewDifficultPracticeProvider);
    final player = ref.read(reviewDifficultPracticeProvider.notifier);
    final isLast =
        playerState.currentSentenceIndex >= playerState.totalSentences - 1;
    final target = playerState.currentSentenceIndex + 1;
    AppLogger.log(
      'RDP-Navigation',
      'event=next-request source=$source '
          'mode=${playerState.isAnnotationMode ? 'annotation' : 'practice'} '
          'fromIndex=${playerState.currentSentenceIndex} targetIndex=$target '
          'totalSentences=${playerState.totalSentences} action=${isLast ? 'complete' : 'navigate'}',
    );
    if (isLast) {
      unawaited(_cancelRecordingAndPlayback());
      ref.read(speechRecordingControllerProvider.notifier).clearRecording();
      player.stopPlayback();
      unawaited(_handleCompleted());
      return;
    }
    unawaited(
      _sentencePager.animateAndCommit(
        target,
        source: '$source-next',
        commit: () => _navigateToSentence(target, source: '$source-next'),
      ),
    );
  }

  /// 切换句子前结束录音并清空录音结果，再提交新的句子索引。
  Future<void> _navigateToSentence(int index, {required String source}) {
    final fromIndex = ref
        .read(reviewDifficultPracticeProvider)
        .currentSentenceIndex;
    AppLogger.log(
      'RDP-Navigation',
      'event=screen-commit source=$source fromIndex=$fromIndex targetIndex=$index',
    );
    unawaited(_cancelRecordingAndPlayback());
    ref.read(speechRecordingControllerProvider.notifier).clearRecording();
    return ref
        .read(reviewDifficultPracticeProvider.notifier)
        .goToSentence(index);
  }

  void _handleCenter() {
    final playerState = ref.read(reviewDifficultPracticeProvider);
    final player = ref.read(reviewDifficultPracticeProvider.notifier);
    final engine = player.repeatEngine;
    unawaited(_cancelRecordingAndPlayback());
    if (playerState.isAnnotationMode && engine != null) {
      final flowState = playerState.repeatFlowState;
      // 跟读遍间倒计时：点击即停止自动推进，进入等待用户。
      if (flowState?.isCountingDown ?? false) {
        engine.enterWaitingForUser();
      } else if (flowState?.isInPause ?? false) {
        unawaited(player.resume());
      } else if (flowState?.phase is PlayingPrompt) {
        player.pause();
      } else {
        unawaited(player.resume());
      }
      return;
    }
    // 自动间隙：点击即停止自动推进，进入等待用户。
    if (_isAutoFlowInterval(playerState)) {
      player.enterWaitingForUserInSentenceFlow();
      return;
    }
    if (playerState.isPauseBetweenPlays) {
      ref.read(speechRecordingControllerProvider.notifier).clearRecording();
      unawaited(player.replayDuringCountdown());
    } else if (playerState.isPlaying) {
      player.pause();
    } else {
      unawaited(player.resume());
    }
  }
}

/// 逐句练习页的自动间隙（遍间或句间倒计时）。手动模式的间隙不属于此类。
bool _isAutoFlowInterval(ReviewDifficultPracticeState state) =>
    !state.isAnnotationMode && state.isPauseBetweenPlays && !state.isManualMode;

/// 主播放按钮外圈倒计时的参数：跟读遍间取自重复流程阶段，盲听取自句间停顿。
/// 不在自动间隙时返回 null。
({Duration total, bool isPaused, bool isFastForward})? _selectCenterCountdown(
  ReviewDifficultPracticeState state,
) {
  if (state.isAnnotationMode) {
    final phase = state.repeatFlowState?.phase;
    if (phase is! WaitingInterval) return null;
    return (
      total: phase.total,
      isPaused: phase.isPaused,
      isFastForward: phase.speed > 1.0,
    );
  }
  if (!_isAutoFlowInterval(state)) return null;
  return (
    total: state.pauseDuration,
    isPaused: state.isCountdownPaused,
    isFastForward: state.isCountdownFastForward,
  );
}
