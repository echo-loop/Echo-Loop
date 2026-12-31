/// 跟读播放器页面
///
/// 难句跟读界面，逐句显示难句文本（带★标记），
/// 用户听完后在停顿时间内跟读。
///
/// 流程控制通过 [ListenAndRepeatController] 驱动（统一管理播放、录音、倒计时）。
/// 录音 UI 状态通过 [SpeechRecordingController] 读取（转录文本、评估结果）。
///
/// 完成处理：所有句子播完 → 完成对话框 → completeCurrentSubStage → 退出
/// 退出处理：PopScope → 保存断点 → exitLearningMode → pop
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../widgets/common/cloud_recognition_guide.dart';
import '../features/auth/sign_in_required_dialog.dart';
import '../widgets/speech_permission_dialog.dart';

import 'package:go_router/go_router.dart';

import '../database/enums.dart';
import '../models/practice_completion_result.dart';
import '../features/chatbot/widgets/sentence_chat_button.dart';
import '../features/chatbot/sentence_passage.dart';
import '../features/rating_prompt/rating_prompt_providers.dart';
import '../models/intensive_listen_settings.dart';
import '../models/media_learning_startup.dart';
import '../models/word_highlight_binding.dart';
import '../utils/wakelock_mixin.dart';
import '../l10n/app_localizations.dart';
import '../providers/learning_plan_provider.dart';
import '../providers/learning_progress_provider.dart';
import '../models/stage_settings_overrides.dart';
import '../providers/intensive_listen_prefs_provider.dart';
import '../providers/learning_settings_provider.dart';
import '../providers/learning_session/learning_session_provider.dart';
import '../providers/speech/speech_recording_controller.dart';
import '../providers/listen_and_repeat/listen_and_repeat_controller.dart';
import '../providers/listen_and_repeat/listen_and_repeat_phase.dart';
import '../providers/listen_and_repeat/listen_and_repeat_settings_provider.dart';
import '../providers/listen_and_repeat/listen_and_repeat_session_state.dart';
import '../providers/media_engine/media_engine_provider.dart';
import '../providers/repeat_flow/repeat_flow_state.dart';
import '../providers/sentence_ai_provider.dart';
import '../providers/sentence_ai_prewarm.dart';
import '../services/app_logger.dart';
import '../theme/app_theme.dart';
import '../widgets/common/bookmark_toggle_row.dart';
import '../widgets/common/countdown_ring.dart';
import '../widgets/listen_and_repeat/listen_and_repeat_settings_sheet.dart';
import '../widgets/dialogs/free_play_complete_dialog.dart';
import '../widgets/dialogs/step_complete_dialog.dart';
import '../widgets/review/review_briefing_sheet.dart';
import '../widgets/player_hotkey_scope.dart';
import '../widgets/dictionary/dictionary_panel_host.dart';
import '../widgets/practice/sentence_explanation_view.dart';
import '../widgets/common/playback_controls.dart';
import '../widgets/common/practice_playback_footer.dart';
import '../widgets/common/recording_button.dart' show RecordingButtonMode;
import '../widgets/common/repeat_practice_panel.dart';
import '../widgets/common/repeat_recording_review_mixin.dart';
import '../widgets/practice/practice_progress_section.dart';
import '../widgets/practice/practice_play_count_label.dart';
import '../widgets/common/practice_media_split_layout.dart';
import '../widgets/common/practice_media_startup_host.dart';
import '../widgets/common/practice_media_presentation_host.dart';
import '../widgets/practice/practice_sentence_pager.dart';
import '../widgets/study/study_activity_detector.dart';

/// 跟读播放器页面
class ListenAndRepeatPlayerScreen extends ConsumerStatefulWidget {
  /// 合集 ID（用于返回导航，从独立音频路由进入时为 null）
  final String? collectionId;

  /// 音频项 ID
  final String audioItemId;

  /// 媒体入口的延迟启动命令；普通或已初始化路由为 null。
  final MediaLearningStartup? mediaStartup;

  const ListenAndRepeatPlayerScreen({
    super.key,
    this.collectionId,
    required this.audioItemId,
    this.mediaStartup,
  });

  @override
  ConsumerState<ListenAndRepeatPlayerScreen> createState() =>
      _ListenAndRepeatPlayerScreenState();
}

class _ListenAndRepeatPlayerScreenState
    extends ConsumerState<ListenAndRepeatPlayerScreen>
    with WakelockMixin, RepeatRecordingReviewMixin {
  @override
  RepeatFlowPhase? get repeatFlowPhase =>
      ref.read(listenAndRepeatControllerProvider).phase;

  @override
  void completeRecordingReview(int reviewId) => ref
      .read(listenAndRepeatControllerProvider.notifier)
      .completeRecordingReview(reviewId);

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

  /// 是否正在退出页面，防止退出过程中 listener 触发弹窗
  bool _isExiting = false;

  /// 词典面板宿主（返回/退出时先关面板的 guard 用）
  final GlobalKey<DictionaryPanelHostState> _dictPanelHostKey =
      GlobalKey<DictionaryPanelHostState>();

  /// 是否正在显示完成弹窗，防止重复弹窗
  bool _isShowingDialog = false;

  ProviderSubscription<ListenAndRepeatSessionState>? _controllerSubscription;
  ProviderSubscription<IntensiveListenSettings>? _settingsSubscription;
  final PracticeSentencePagerController _sentencePager =
      PracticeSentencePagerController();
  bool _speechReady = false;
  bool _mediaStartupReady = false;
  bool _autoPlayScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final controller = ref.read(listenAndRepeatControllerProvider.notifier);
      if (widget.mediaStartup == null && !controller.isSessionPrepared) {
        AppLogger.log(
          'L&R Screen',
          '恢复路由缺少已初始化会话，返回入口页: audioId=${widget.audioItemId}',
        );
        if (context.canPop()) context.pop();
        return;
      }
      final ok = await ensureSpeechReadyForSubStage(
        context,
        ref,
        SubStageType.listenAndRepeat,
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
    _controllerSubscription = ref.listenManual<ListenAndRepeatSessionState>(
      listenAndRepeatControllerProvider,
      _handleControllerStateChanged,
    );
    _settingsSubscription = ref.listenManual<IntensiveListenSettings>(
      listenAndRepeatSettingsProvider,
      _handleSettingsChanged,
    );
  }

  /// 媒体与跟读业务会话均准备完成后，开放页面交互并尝试自动播放。
  void _handleMediaStartupReady() {
    if (!mounted || _mediaStartupReady) return;
    setState(() => _mediaStartupReady = true);
    _maybeStartPlaying();
  }

  /// 等待录音权限与可选媒体任务全部 ready，且只启动一次跟读流程。
  void _maybeStartPlaying() {
    final mediaReady = widget.mediaStartup == null || _mediaStartupReady;
    if (!_speechReady || !mediaReady || _autoPlayScheduled) return;
    _autoPlayScheduled = true;
    unawaited(
      ref.read(listenAndRepeatControllerProvider.notifier).startPlaying(),
    );
  }

  /// 视频仍在加载或加载失败时取消进入任务并返回，不保存未开始的断点。
  /// 收藏当前句需要登录；取消收藏不经过登录门槛。
  Future<void> _handleToggleBookmark() async {
    final isBookmarked = ref
        .read(listenAndRepeatControllerProvider)
        .currentSentenceBookmarked;
    if (!isBookmarked &&
        !await ensureSignedInForFavorite(context: context, ref: ref)) {
      return;
    }
    await ref
        .read(listenAndRepeatControllerProvider.notifier)
        .toggleCurrentBookmark();
  }

  Future<void> _handleMediaStartupExit() async {
    await widget.mediaStartup?.cancel();
    if (mounted) context.pop();
  }

  @override
  void dispose() {
    _settingsSubscription?.close();
    _controllerSubscription?.close();
    super.dispose();
  }

  void _handleControllerStateChanged(
    ListenAndRepeatSessionState? prev,
    ListenAndRepeatSessionState next,
  ) {
    handleRepeatFlowPhaseChanged(prev?.phase, next.phase);
    if (prev != null && !_isExiting) {
      if (next.phase is SessionCompleted && prev.phase is! SessionCompleted) {
        shortenIdleTimeout(5);
        // 完成弹窗显示期间保留末句练习界面，交由用户决定下一步。
        // 不能停在 SessionCompleted，否则练习面板会失去可渲染的交互状态。
        ref
            .read(listenAndRepeatControllerProvider.notifier)
            .enterWaitingForUser();
        unawaited(_handleCompleted());
      }
    }
  }

  void _handleSettingsChanged(
    IntensiveListenSettings? prev,
    IntensiveListenSettings next,
  ) {
    final controller = ref.read(listenAndRepeatControllerProvider.notifier);
    // initialize(settings) 会先发布偏好，再 prepare RepeatFlowEngine；此窗口内
    // 不得读取尚未赋值的 engine.config。
    if (prev == null || _isExiting || !controller.isSessionPrepared) return;
    // 速度变化无需重启当前句：直接把新速度推给 MediaEngine 即可。
    // 其它字段变化仍走 applySettingsChange（会重建当前句配置）。
    // IntensiveListenSettings 无 == 重载，逐字段比对（除 speed 外全相等即"仅速度变了"）。
    final speedOnly =
        next.playbackSpeed != prev.playbackSpeed &&
        next.repeatCount == prev.repeatCount &&
        next.pauseMode == prev.pauseMode &&
        next.fixedPauseSeconds == prev.fixedPauseSeconds &&
        next.pauseMultiplier == prev.pauseMultiplier &&
        next.controlMode == prev.controlMode;
    if (speedOnly) {
      unawaited(
        ref
            .read(listenAndRepeatControllerProvider.notifier)
            .applyPlaybackSpeed(next.playbackSpeed),
      );
      return;
    }
    unawaited(
      ref
          .read(listenAndRepeatControllerProvider.notifier)
          .applySettingsChange(),
    );
  }

  /// 处理退出（close 按钮 / 系统返回）
  Future<void> _handleExit() async {
    // 词典面板开着时本次返回只关面板，不退出页面
    if (_dictPanelHostKey.currentState?.closeIfOpen() ?? false) return;
    _isExiting = true;
    final ctrl = ref.read(listenAndRepeatControllerProvider.notifier);
    ctrl.enterWaitingForUser();
    if (!mounted) return;

    final ctrlState = ref.read(listenAndRepeatControllerProvider);
    if (ctrlState.isFreePlay) {
      await ctrl.saveBreakpoint(isFreePlay: true);
      await ctrl.exitLearningMode();
      if (mounted) context.pop();
      return;
    }

    final l10n = AppLocalizations.of(context)!;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.exitListenAndRepeatTitle),
        content: Text(l10n.exitListenAndRepeatMessage),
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

    await ctrl.saveBreakpoint(isFreePlay: false);
    await ctrl.exitLearningMode();
    if (mounted) context.pop();
  }

  /// 获取当前步骤的上下文信息
  ({int stepIndex, int totalSteps, String stageName, bool isLastStep})
  _getStepContext() {
    final l10n = AppLocalizations.of(context)!;
    final plan = ref.read(learningPlanForAudioProvider(widget.audioItemId));
    final progress = ref
        .read(learningProgressProvider)
        .progressMap[widget.audioItemId];

    final stage = progress?.currentStage ?? LearningStage.firstLearn;
    final currentSub =
        progress?.currentSubStage ?? SubStageType.listenAndRepeat;
    final planned = plan.subStagesFor(stage);
    final currentIdx = planned.indexOf(currentSub);
    // 大阶段内可乱序完成：「最后一步」指当前大阶段最后一个未处理的子步骤
    final isLast =
        progress?.isLastUnhandledSubStage(
          plan,
          ref.read(learningProgressProvider).completionsFor(widget.audioItemId),
        ) ??
        false;

    return (
      stepIndex: currentIdx >= 0 ? currentIdx : planned.length,
      totalSteps: planned.length,
      stageName: reviewStageLabel(l10n, stage),
      isLastStep: isLast,
    );
  }

  /// 处理播放完成
  Future<void> _handleCompleted() async {
    if (_isShowingDialog || _isExiting || !mounted) return;
    _isShowingDialog = true;

    final ctrl = ref.read(listenAndRepeatControllerProvider.notifier);
    final ctrlState = ref.read(listenAndRepeatControllerProvider);
    ctrl.pauseStudySession();

    if (!mounted) return;

    // 递增遍数统计
    await ctrl.incrementPassCount();

    if (!mounted) return;

    // 自由练习模式
    if (ctrlState.isFreePlay) {
      final l10n = AppLocalizations.of(context)!;
      await handleFreePlayComplete(
        context: context,
        title: l10n.listenAndRepeatCompleteTitle,
        stats: [
          (
            value: '${ctrlState.totalSentences}',
            label: l10n.statDifficultSentences,
          ),
        ],
        onStudyAgain: () async {
          ctrl.resumeStudySession();
          // 重新开始（从第一句，复用当前 config）
          await ctrl.prepareSession(
            sentences: ctrl.sentences,
            config: ctrl.config,
            startIndex: 0,
            isFreePlay: true,
          );
          await ctrl.startPlaying();
        },
        onExit: () async {
          _isExiting = true;
          await ref
              .read(learningSessionProvider.notifier)
              .recordCatchUpCompletionIfAny(widget.audioItemId);
          await ctrl.clearBreakpoint(isFreePlay: true);
          await ctrl.exitLearningMode();
          await recordRatingTaskCompletion(
            () => ref.read(ratingPromptTaskCompletionStoreProvider),
          );
          if (mounted) context.pop(PracticeCompletionResult.completed);
        },
      );
      _isShowingDialog = false;
      return;
    }

    // 正式学习模式
    final stepCtx = _getStepContext();
    if (!mounted) return;

    final l10n = AppLocalizations.of(context)!;
    final result = await showStepCompleteDialog(
      context: context,
      title: l10n.listenAndRepeatCompleteTitle,
      stats: [
        (
          value: '${ctrlState.totalSentences}',
          label: l10n.statDifficultSentences,
        ),
      ],
      stepIndex: stepCtx.stepIndex,
      totalSteps: stepCtx.totalSteps,
      stageName: stepCtx.stageName,
      isLastStep: stepCtx.isLastStep,
    );

    if (!mounted || result == null) {
      ctrl.resumeStudySession();
      _isShowingDialog = false;
      return;
    }

    AppLogger.log(
      'ListenAndRepeatScreen',
      '完成弹窗选择 audio=${widget.audioItemId} '
          'action=${result.action.name} stage=${stepCtx.stageName} '
          'isLastStep=${stepCtx.isLastStep}',
    );

    // 清除断点 + 标记完成
    _isExiting = true;
    await ctrl.clearBreakpoint(isFreePlay: false);
    await ctrl.completeSubStage();
    await recordRatingTaskCompletion(
      () => ref.read(ratingPromptTaskCompletionStoreProvider),
    );
    await ctrl.exitLearningMode();
    if (!mounted) return;

    context.pop(PracticeCompletionResult.completed);
  }

  /// 播放栏速度按钮与设置面板走同一更新路径，保证两处行为一致。
  void _handlePlaybackSpeedSelected(double speed) {
    final settings = ref.read(listenAndRepeatSettingsProvider);
    ref
        .read(listenAndRepeatSettingsProvider.notifier)
        .update(settings.copyWith(playbackSpeed: speed));
  }

  /// 先完成向上一句的分页动画，再提交业务切句。
  void _handlePrevious() {
    final state = ref.read(listenAndRepeatControllerProvider);
    if (state.isFirstSentence) return;
    final ctrl = ref.read(listenAndRepeatControllerProvider.notifier);
    unawaited(
      _sentencePager.animateAndCommit(
        state.sentenceIndex - 1,
        commit: () =>
            ctrl.previousSentence(source: RepeatNavigationSource.previousArrow),
      ),
    );
  }

  /// 先完成向下一句的分页动画，再提交业务切句；末句进入等待态后显示完成弹窗。
  void _handleNext() {
    final state = ref.read(listenAndRepeatControllerProvider);
    final ctrl = ref.read(listenAndRepeatControllerProvider.notifier);
    if (state.isLastSentence) {
      // 自由练习从这里直接弹完成窗，不能 stopSession 进入 Idle，
      // 否则弹窗期间练习区会丢失录音按钮。
      ctrl.enterWaitingForUser();
      unawaited(_handleCompleted());
      return;
    }
    unawaited(
      _sentencePager.animateAndCommit(
        state.sentenceIndex + 1,
        commit: () =>
            ctrl.nextSentence(source: RepeatNavigationSource.nextArrow),
      ),
    );
  }

  /// 处理画面与底部控制共用的播放/暂停动作，不改变键盘旧语义。
  void _handleCenter() {
    final state = ref.read(listenAndRepeatControllerProvider);
    final ctrl = ref.read(listenAndRepeatControllerProvider.notifier);
    // 遍间倒计时：点击即停止自动推进，进入等待用户。
    if (state.isCountingDown) {
      ctrl.enterWaitingForUser();
    } else if (state.phase is PlayingPrompt) {
      ctrl.pausePlayback();
    } else {
      unawaited(ctrl.resumeOrReplayCurrentSentence());
    }
  }

  /// 难句跟读只在首学出现，偏好槽位固定。
  static final String _prefsSlot = stageSlotKey(
    StageSettingsSlots.listenAndRepeat,
    LearningStage.firstLearn,
  );

  void _setSubtitleMasked(bool value) {
    AppLogger.log('L&R Screen', '切换字幕遮蔽: masked=$value');
    unawaited(
      ref
          .read(intensiveListenPrefsProvider.notifier)
          .setSubtitleMasked(_prefsSlot, value),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    // 监听 ListenAndRepeatController 状态变化（避免倒计时 tick 重建整个页面）
    ref.watch(
      listenAndRepeatControllerProvider.select(
        (s) => (
          s.sentenceIndex,
          s.totalSentences,
          s.repeatIndex,
          s.totalRepeats,
          s.phase.runtimeType,
          s.isCountingDown && s.phase is WaitingInterval
              ? (s.phase as WaitingInterval).isPaused
              : false,
          s.recordingScore,
          s.currentSentenceBookmarked,
          s.hasVideo,
        ),
      ),
    );
    final isManualMode = ref.watch(
      listenAndRepeatSettingsProvider.select((s) => s.isManualMode),
    );
    // 整体监听跟读设置：保持与改动前一致的重建时机，速度取自同一份设置。
    final listenAndRepeatSettings = ref.watch(listenAndRepeatSettingsProvider);
    final playbackSpeed = listenAndRepeatSettings.playbackSpeed;
    final showPlaybackSpeedButton = ref.watch(
      learningSettingsProvider.select((s) => s.showPlaybackSpeedButton),
    );
    final isSubtitleMasked = ref.watch(
      intensiveListenPrefsProvider.select(
        (p) => p.maybe(_prefsSlot)?.isSubtitleMasked ?? false,
      ),
    );
    final ctrlState = ref.read(listenAndRepeatControllerProvider);
    final ctrl = ref.read(listenAndRepeatControllerProvider.notifier);
    final mediaReady = widget.mediaStartup == null || _mediaStartupReady;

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

    final currentSentence = ctrl.currentSentence;
    final currentPromptId = ctrl.currentPromptId;
    final currentAttempt = turnState.currentAttempt;
    final isPlaying = ctrlState.phase is PlayingPrompt;
    final isInPause = ctrlState.isInPause;
    final showCountdown = ctrlState.isCountingDown;
    final isRecording = turnState.isRecordingPrompt(currentPromptId);
    final recordingMode = isRecording
        ? RecordingButtonMode.recording
        : RecordingButtonMode.idle;
    final isProcessing =
        turnState.promptId == currentPromptId &&
        turnState.phase == SpeechRecordingPhase.processing;
    // 当前句录音分析出结果后揭开字幕；下一遍或切句会清除录音，随之重新遮蔽。
    final hasRecordingResult =
        turnState.phase == SpeechRecordingPhase.idle &&
        currentAttempt?.promptId == currentPromptId &&
        (currentAttempt?.hasFinalFeedback ?? false);

    // 句子时长（如 "2.8秒"）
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
      onActivity: ctrl.markStudyActivity,
      child: wakelockBody(
        child: LearningHotkeyScope(
          onPlayPause: mediaReady
              ? () {
                  final state = ref.read(listenAndRepeatControllerProvider);
                  final controller = ref.read(
                    listenAndRepeatControllerProvider.notifier,
                  );
                  if (state.isCountingDown) {
                    controller.enterWaitingForUser();
                  } else if (state.isInPause) {
                    unawaited(controller.replayCurrentSentence());
                  } else if (state.phase is PlayingPrompt) {
                    controller.enterWaitingForUserAfterCurrentPrompt();
                  } else {
                    unawaited(controller.replayCurrentSentence());
                  }
                }
              : () {},
          onPrevious: mediaReady ? _handlePrevious : () {},
          onNext: mediaReady ? _handleNext : () {},
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              if (mediaReady) {
                _handleExit();
              } else {
                _handleMediaStartupExit();
              }
            },
            child: PracticeMediaPresentationHost(
              enabled: ctrlState.hasVideo,
              audioItemId: widget.audioItemId,
              isPlaying: isPlaying,
              onPlayPause: _handleCenter,
              fillVisualSurface: true,
              builder: (context, presentation, mediaSurface) => Scaffold(
                appBar: presentation.expanded
                    ? null
                    : AppBar(
                        actionsPadding: const EdgeInsets.only(
                          right: AppSpacing.s,
                        ),
                        title: Text(l10n.listenAndRepeatAppBarTitle),
                        centerTitle: true,
                        leading: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: mediaReady
                              ? _handleExit
                              : _handleMediaStartupExit,
                        ),
                        actions: [
                          // AI 助手入口：打开前暂停自动推进（同设置按钮的处理）。
                          if (mediaReady)
                            SentenceChatButton(
                              target: SentenceChatTarget(
                                text: currentSentence?.text ?? '',
                                audioItemId: widget.audioItemId,
                                sentenceIndex: currentSentence?.index,
                              ),
                              onBeforeOpen: () {
                                // 结束查词，避免选区操作条和词典面板留在 AI 助教弹窗后面。
                                _dictPanelHostKey.currentState?.closeIfOpen();
                                ref
                                    .read(
                                      listenAndRepeatControllerProvider
                                          .notifier,
                                    )
                                    .enterWaitingForUserAfterCurrentPrompt();
                              },
                            ),
                          if (mediaReady)
                            IconButton(
                              icon: const Icon(Icons.tune),
                              onPressed: () {
                                ref
                                    .read(
                                      listenAndRepeatControllerProvider
                                          .notifier,
                                    )
                                    .enterWaitingForUserAfterCurrentPrompt();
                                showListenAndRepeatSettingsSheet(
                                  context: context,
                                );
                              },
                            ),
                        ],
                      ),
                // 词典面板宿主：面板内嵌 body、非 modal（显示期间正文可继续点词）
                body: PracticeMediaStartupHost(
                  startup: widget.mediaStartup,
                  onReady: _handleMediaStartupReady,
                  buildBody: (status) => presentation.expanded
                      ? mediaSurface
                      : PracticeMediaSplitLayout(
                          media: ctrlState.hasVideo ? mediaSurface : null,
                          isMediaResizable: presentation.visualTrackVisible,
                          videoAspectRatio: presentation.videoAspectRatio,
                          startupStatus: status,
                          panelHostBuilder: (child) => DictionaryPanelHost(
                            key: _dictPanelHostKey,
                            child: child,
                          ),
                          content: Column(
                            children: [
                              PracticeProgressBar(
                                current: ctrlState.sentenceIndex + 1,
                                total: ctrlState.totalSentences,
                                elapsed: ctrl.currentSentence?.startTime,
                                remaining:
                                    ctrl.sentences.isEmpty ||
                                        ctrl.currentSentence == null
                                    ? null
                                    : ctrl.sentences.last.endTime -
                                          ctrl.currentSentence!.startTime,
                                onSeek: (i) => ref
                                    .read(
                                      listenAndRepeatControllerProvider
                                          .notifier,
                                    )
                                    .goToSentence(i),
                              ),
                              PracticeSentenceInfoRow(
                                progressText: l10n.listenAndRepeatProgress(
                                  ctrlState.sentenceIndex + 1,
                                  ctrlState.totalSentences,
                                ),
                                durationText: durationText,
                                trailing: BookmarkToggleRow(
                                  isDifficult:
                                      ctrlState.currentSentenceBookmarked,
                                  onTap: _handleToggleBookmark,
                                ),
                              ),
                              // 主体内容：标注内容
                              Expanded(
                                child: PracticeSentencePager(
                                  controller: _sentencePager,
                                  pageViewKey: const ValueKey(
                                    'listen-and-repeat-sentence-page-view',
                                  ),
                                  currentIndex: ctrlState.sentenceIndex,
                                  itemCount: ctrl.sentences.length,
                                  horizontalPadding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.m,
                                  ),
                                  isTransitionLocked: ctrlState.isTransitioning,
                                  onSentenceSettled: (index) =>
                                      ctrl.goToSentence(
                                        index,
                                        source: RepeatNavigationSource.swipe,
                                      ),
                                  itemBuilder: (context, sentenceIndex) {
                                    final sentence =
                                        ctrl.sentences[sentenceIndex];
                                    final isActive =
                                        sentenceIndex ==
                                        ctrlState.sentenceIndex;
                                    final wordHighlightSource = isActive
                                        ? _wordHighlightSource()
                                        : null;
                                    return Column(
                                      children: [
                                        Expanded(
                                          child: SentenceExplanationView(
                                            text: sentence.text,
                                            showSentenceText:
                                                !isSubtitleMasked ||
                                                (isActive &&
                                                    hasRecordingResult),
                                            aiNotifier: ref.read(
                                              sentenceAiNotifierProvider,
                                            ),
                                            audioItemId: widget.audioItemId,
                                            wordHighlightSource:
                                                wordHighlightSource,
                                            senseGroupRangePlayback:
                                                ctrl.senseGroupRangePlayback,
                                            sentenceIndex: sentence.index,
                                            sentenceStartMs: sentence
                                                .startTime
                                                .inMilliseconds,
                                            sentenceEndMs:
                                                sentence.endTime.inMilliseconds,
                                            highlightedSegments: isActive
                                                ? currentAttempt
                                                      ?.referenceSegments
                                                : null,
                                            enableGuide: false,
                                            isActiveSentence: isActive,
                                            explanationContext:
                                                const SentenceExplanationContext(
                                                  source: 'listenAndRepeat',
                                                ),
                                            prewarmTargets: isActive
                                                ? upcomingSentencePrewarmTargets(
                                                    sentences: ctrl.sentences,
                                                    position: sentenceIndex,
                                                    audioItemId:
                                                        widget.audioItemId,
                                                  )
                                                : const [],
                                            onStopMainPlayer:
                                                ctrl.enterWaitingForUser,
                                            onToolbarButtonTapped: () {
                                              AppLogger.log(
                                                'L&R Screen',
                                                '工具栏点击: 打断流程',
                                              );
                                              ctrl.onUserInteraction();
                                            },
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),

                              // 底部区域：评分 + 录音/倒计时 + 播放控制 + 遍数
                              RepeatPracticePanel(
                                l10n: l10n,
                                theme: theme,
                                recordingMode: recordingMode,
                                isVoiceActive: turnState.isVoiceActive,
                                isProcessing: isProcessing,
                                currentAttempt: currentAttempt,
                                hintText: isPlaying
                                    ? l10n.listenAndRepeatListenHint
                                    : null,
                                isInPause: isInPause,
                                onRecordTap: () => ctrl.onRecordButtonTapped(),
                                onBeforePlayback: () => ref
                                    .read(
                                      listenAndRepeatControllerProvider
                                          .notifier,
                                    )
                                    .prepareForPlayback(),
                                ratingPreviewControllerFactory: () =>
                                    ref.read(repeatRecordingPreviewProvider),
                              ),
                              PracticePlaybackFooter(
                                canGoPrev: !ctrlState.isFirstSentence,
                                isLast: ctrlState.isLastSentence,
                                // 遍间倒计时仍是播放循环的一部分，主按钮显示暂停。
                                centerIcon: isPlaying || showCountdown
                                    ? PlaybackToggleIcon.pause
                                    : PlaybackToggleIcon.play,
                                centerRing: Consumer(
                                  builder: (context, ref, _) {
                                    final phase = ref.watch(
                                      listenAndRepeatControllerProvider.select(
                                        (s) => s.phase,
                                      ),
                                    );
                                    if (phase is! WaitingInterval) {
                                      return const SizedBox.shrink();
                                    }
                                    return PlaybackCountdownRing(
                                      total: phase.total,
                                      isPaused: phase.isPaused,
                                      isFastForward: phase.speed > 1.0,
                                    );
                                  },
                                ),
                                onPrevious: _handlePrevious,
                                onNext: _handleNext,
                                onCenter: _handleCenter,
                                studyElapsed: () => ctrl.elapsed,
                                isManualMode: isManualMode,
                                playCountText: formatPracticePlayCount(
                                  l10n,
                                  currentCount: ctrlState.repeatIndex + 1,
                                  totalCount: ctrlState.totalRepeats,
                                ),
                                playbackSpeed: showPlaybackSpeedButton
                                    ? playbackSpeed
                                    : null,
                                onPlaybackSpeedChanged: showPlaybackSpeedButton
                                    ? _handlePlaybackSpeedSelected
                                    : null,
                                trailingControl: Tooltip(
                                  message: isSubtitleMasked
                                      ? l10n.showTranscript
                                      : l10n.hideTranscript,
                                  child: PlaybackNavButton(
                                    key: const ValueKey(
                                      'listen-and-repeat-subtitle-mask-button',
                                    ),
                                    icon: isSubtitleMasked
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                    iconSize: 24,
                                    enabled: true,
                                    onTap: () =>
                                        _setSubtitleMasked(!isSubtitleMasked),
                                  ),
                                ),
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
}
