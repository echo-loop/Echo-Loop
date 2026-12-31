/// 精听播放器页面
///
/// 逐句精听界面，支持普通模式（文字遮盖）和“听不懂”后的详情模式。
///
/// 完成处理：所有句子播完 → 完成对话框 → completeCurrentSubStage → 退出
/// 退出处理：PopScope → 保存断点 → exitLearningMode → pop
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/auth/sign_in_required_dialog.dart';
import '../database/enums.dart';
import '../models/media_learning_startup.dart';
import '../models/practice_completion_result.dart';
import '../models/sentence.dart';
import '../models/word_highlight_binding.dart';
import '../utils/playback_speed.dart';
import '../utils/wakelock_mixin.dart';
import '../utils/difficulty_from_ratio.dart';
import '../database/providers.dart';
import '../features/chatbot/widgets/sentence_chat_button.dart';
import '../features/dictation/domain/sentence_practice_mode.dart';
import '../features/dictation/providers/dictation_session_provider.dart';
import '../features/dictation/widgets/dictation_practice_view.dart';
import '../features/dictation/widgets/sentence_practice_mode_button.dart';
import '../features/dictation/widgets/sentence_practice_mode_hint.dart';
import '../features/dictation/widgets/sentence_practice_mode_labels.dart';
import '../features/chatbot/sentence_passage.dart';
import '../features/rating_prompt/rating_prompt_providers.dart';
import '../l10n/app_localizations.dart';
import '../providers/learning_plan_provider.dart';
import '../providers/learning_progress_provider.dart';
import '../providers/learning_session/intensive_listen_player_provider.dart';
import '../providers/media_engine/media_engine_provider.dart';
import '../providers/learning_session/learning_session_provider.dart';
import '../providers/sentence_ai_provider.dart';
import '../providers/favorite_sentence_lifecycle_provider.dart';
import '../theme/app_theme.dart';
import '../widgets/notification_permission_dialog.dart'
    show maybeShowLearningNotificationPrompt;
import '../widgets/intensive_listen/intensive_listen_settings_sheet.dart';
import '../services/app_logger.dart';
import '../widgets/dialogs/unclear_auto_save_dialog.dart';
import '../widgets/dialogs/free_play_complete_dialog.dart';
import '../providers/learning_settings_provider.dart';
import '../widgets/dialogs/step_complete_dialog.dart';
import '../widgets/review/review_briefing_sheet.dart';
import '../widgets/practice/selectable_sentence_text.dart';
import '../widgets/common/bookmark_toggle_row.dart';
import '../widgets/common/sentence_context_menu.dart';
import '../widgets/common/text_context_menu.dart';
import '../widgets/common/countdown_ring.dart';
import '../widgets/common/playback_controls.dart';
import '../widgets/common/practice_playback_footer.dart';
import '../widgets/player_hotkey_scope.dart';
import '../widgets/dictionary/dictionary_panel_host.dart';
import '../widgets/practice/sentence_explanation_view.dart';
import '../widgets/practice/practice_play_count_label.dart';
import '../widgets/practice/practice_normal_mode_view.dart';
import '../widgets/practice/practice_progress_section.dart';
import '../widgets/common/practice_media_startup_host.dart';
import '../widgets/common/practice_media_presentation_host.dart';
import '../widgets/common/practice_media_split_layout.dart';
import '../widgets/practice/practice_sentence_pager.dart';
import '../widgets/study/study_activity_detector.dart';

/// 精听播放器页面
class IntensiveListenPlayerScreen extends ConsumerStatefulWidget {
  /// 合集 ID（用于返回导航，从独立音频路由进入时为 null）
  final String? collectionId;

  /// 音频项 ID
  final String audioItemId;

  /// 视频入口的延迟启动命令；音频或已初始化路由为 null。
  final MediaLearningStartup? mediaStartup;

  const IntensiveListenPlayerScreen({
    super.key,
    this.collectionId,
    required this.audioItemId,
    this.mediaStartup,
  });

  @override
  ConsumerState<IntensiveListenPlayerScreen> createState() =>
      _IntensiveListenPlayerScreenState();
}

class _IntensiveListenPlayerScreenState
    extends ConsumerState<IntensiveListenPlayerScreen>
    with WakelockMixin {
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

  /// 逐句精听的横向分页控制器。
  ///
  /// 由页面持有并在 dispose 释放；用户滑动和播放器自动切句都通过它呈现同一套过渡。
  final PracticeSentencePagerController _sentencePager =
      PracticeSentencePagerController();

  /// 是否正在退出页面，防止退出过程中 listener 触发弹窗
  bool _isExiting = false;

  bool _isSentenceContextMenuActive = false;

  /// 词典面板宿主（返回/退出时先关面板的 guard 用）
  final GlobalKey<DictionaryPanelHostState> _dictPanelHostKey =
      GlobalKey<DictionaryPanelHostState>();

  /// 是否正在显示完成弹窗，防止重复弹窗
  bool _isShowingDialog = false;

  ProviderSubscription<IntensiveListenState>? _playerSubscription;
  ProviderSubscription<DictationSession>? _dictationSubscription;
  bool _mediaStartupReady = false;
  bool _autoPlayScheduled = false;

  @override
  void initState() {
    super.initState();
    // 作答只由可见句子订阅；页面持有订阅，切句或切换模式时才不会被自动释放。
    _dictationSubscription = ref.listenManual(
      dictationSessionProvider(widget.audioItemId),
      (_, _) {},
    );
    _playerSubscription = ref.listenManual<IntensiveListenState>(
      intensiveListenPlayerProvider,
      (prev, next) {
        if (_isExiting || prev == null) return;
        // 切句即结束查词会话。横滑、自动推进、进度条跳句、底部切句最终都汇入
        // provider 的 goToSentence，所以这里是覆盖全部路径的单一入口。面板与
        // 选区绑在同一个句子上，而 PageView 每页是独立实例，跨句存活会让已经
        // 离屏的旧 owner 继续把焦点和操作条投影到离屏页的几何上。
        if (next.currentSentenceIndex != prev.currentSentenceIndex) {
          _dictPanelHostKey.currentState?.closeIfOpen();
        }
        if (!prev.stepFinished && next.stepFinished) {
          shortenIdleTimeout(5);
          unawaited(_handleCompleted());
        }
        // 设置面板拖动播放速度时即时生效：把新速度推给当前播放驱动，
        // 不必等下一次播放前的 setSpeed。
        if (next.settings.playbackSpeed != prev.settings.playbackSpeed) {
          unawaited(
            ref
                .read(intensiveListenPlayerProvider.notifier)
                .applyPlaybackSpeed(next.settings.playbackSpeed),
          );
        }
      },
    );
    if (widget.mediaStartup == null) {
      final playerState = ref.read(intensiveListenPlayerProvider);
      if (playerState.totalSentences == 0) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          AppLogger.log(
            'Intensive Screen',
            '恢复路由缺少已初始化会话，返回入口页: audioId=${widget.audioItemId}',
          );
          if (context.canPop()) context.pop();
        });
      } else {
        _scheduleAutoPlay();
      }
    }
  }

  /// 当前页面生命周期内只安排一次自动播放。
  void _scheduleAutoPlay() {
    if (_autoPlayScheduled) return;
    _autoPlayScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(intensiveListenPlayerProvider.notifier).startPlaying();
    });
  }

  /// 托管组件确认视频与学习会话均 ready 后开放业务 UI。
  void _handleMediaStartupReady() {
    if (!mounted || _mediaStartupReady) return;
    setState(() => _mediaStartupReady = true);
    _scheduleAutoPlay();
  }

  /// 加载或失败阶段直接取消并返回，不保存尚未开始的断点。
  Future<void> _handleMediaStartupExit() async {
    AppLogger.log('Navigation', '精听取消媒体启动，跳过断点保存');
    await widget.mediaStartup?.cancel();
    if (mounted) context.pop();
  }

  @override
  void dispose() {
    _playerSubscription?.close();
    _dictationSubscription?.close();
    super.dispose();
  }

  /// 处理退出（close 按钮 / 系统返回）
  ///
  /// 自由练习模式直接退出；正常学习模式弹出确认对话框，
  /// 确认后保存断点和难句，再退出。
  Future<void> _handleExit() async {
    // 词典面板开着时本次返回只关面板，不退出页面
    if (_dictPanelHostKey.currentState?.closeIfOpen() ?? false) {
      AppLogger.log('Navigation', '精听仅关闭词典面板');
      return;
    }
    AppLogger.log('Navigation', '精听请求退出');
    _isExiting = true;
    final player = ref.read(intensiveListenPlayerProvider.notifier);
    await player.pause();
    if (!mounted) return;

    final session = ref.read(learningSessionProvider);
    final isFreePlay = session.isFreePlay;
    if (!isFreePlay) {
      final l10n = AppLocalizations.of(context)!;
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.exitIntensiveListenTitle),
          content: Text(l10n.exitIntensiveListenMessage),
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

      AppLogger.log('Navigation', '精听退出确认 confirm=$confirm mounted=$mounted');
      if (confirm != true || !mounted) {
        _isExiting = false;
        return;
      }
    }

    var step = '保存断点';
    var completed = false;
    try {
      AppLogger.log('Navigation', '精听开始保存 freePlay=$isFreePlay');
      await _saveSentenceProgress(isFreePlay: isFreePlay);
      if (!mounted) return;
      step = '保存难句';
      await _saveDifficultSentences();
      if (!mounted) return;
      step = '退出学习模式';
      await ref.read(learningSessionProvider.notifier).exitLearningMode();
      completed = true;
    } finally {
      AppLogger.log(
        'Navigation',
        '精听退出流程 step=$step completed=$completed mounted=$mounted',
      );
    }
    if (mounted) context.pop();
  }

  /// 保存精听断点进度
  Future<void> _saveSentenceProgress({required bool isFreePlay}) async {
    final player = ref.read(intensiveListenPlayerProvider.notifier);
    await ref
        .read(learningProgressProvider.notifier)
        .saveIntensiveListenSentenceIndex(
          widget.audioItemId,
          player.currentIndex,
          isFreePlay: isFreePlay,
        );
  }

  /// 获取当前音频的难句总数（以数据库书签为准）
  ///
  /// 该值代表“全部已标记难句”，而非“本次会话临时集合”。
  Future<int> _loadTotalDifficultCount() async {
    final bookmarkDao = ref.read(bookmarkDaoProvider);
    final indices = await bookmarkDao.getBookmarkedIndices(widget.audioItemId);
    return indices.length;
  }

  /// 切换难句标记并即时持久化到数据库
  ///
  /// 先切换内存状态，再根据新状态决定新增或移除书签，
  /// 最后同步难句数快照到 learning_progress。
  Future<void> _toggleAndSaveDifficult({int? sentenceIndex}) async {
    final player = ref.read(intensiveListenPlayerProvider.notifier);
    final playerState = ref.read(intensiveListenPlayerProvider);
    final idx = sentenceIndex ?? playerState.currentSentenceIndex;
    if (idx < 0 || idx >= player.sentences.length) return;
    if (!playerState.difficultSentences.contains(idx) &&
        !await ensureSignedInForFavorite(context: context, ref: ref)) {
      return;
    }

    // 1. 切换内存状态
    player.toggleDifficultSentence(sentenceIndex: idx);

    // 2. 读取切换后的状态，判断是新增还是移除
    final newState = ref.read(intensiveListenPlayerProvider);
    final isNowDifficult = newState.difficultSentences.contains(idx);

    // 3. 即时持久化到 DB
    if (isNowDifficult) {
      if (idx < player.sentences.length) {
        final sentence = player.sentences[idx];
        await ref
            .read(favoriteSentenceLifecycleProvider)
            .save(widget.audioItemId, sentence);
      }
    } else {
      await ref
          .read(favoriteSentenceLifecycleProvider)
          .remove(widget.audioItemId, player.sentences[idx]);
    }
  }

  /// 显示逐句精听正文的桌面右键菜单。
  Future<void> _showSentenceContextMenu(
    Sentence sentence,
    int sentencePosition,
    Offset position,
  ) async {
    if (_isSentenceContextMenuActive || sentence.text.trim().isEmpty) return;
    final l10n = AppLocalizations.of(context);
    if (l10n == null) return;
    _isSentenceContextMenuActive = true;
    final wasBookmarked = ref
        .read(intensiveListenPlayerProvider)
        .difficultSentences
        .contains(sentencePosition);
    SentenceContextAction? action;
    try {
      action = await showSentenceContextMenu(
        context: context,
        position: position,
        isBookmarked: wasBookmarked,
        canToggleBookmark: true,
        canExplain: false,
        includeExplain: false,
      );
      if (!mounted || action == null) return;
      switch (action) {
        case SentenceContextAction.copy:
          await Clipboard.setData(ClipboardData(text: sentence.text));
          if (mounted) TextContextMenu.showFeedback(context, l10n.copied);
        case SentenceContextAction.toggleBookmark:
          final currentBookmarkState = ref
              .read(intensiveListenPlayerProvider)
              .difficultSentences
              .contains(sentencePosition);
          if (currentBookmarkState == wasBookmarked) {
            await _toggleAndSaveDifficult(sentenceIndex: sentencePosition);
          }
          if (mounted) {
            TextContextMenu.showFeedback(
              context,
              wasBookmarked ? l10n.sentenceMenuUnsaved : l10n.sentenceMenuSaved,
            );
          }
        case SentenceContextAction.edit:
        case SentenceContextAction.explain:
          break;
      }
    } catch (error, stackTrace) {
      AppLogger.log(
        'SentenceContextMenu',
        '右键菜单操作失败 action=${action?.name} 句子索引=${sentence.index} '
            '错误=$error\n$stackTrace',
      );
      if (mounted) {
        TextContextMenu.showFeedback(
          context,
          l10n.sentenceMenuActionFailed,
          icon: Icons.error_outline,
        );
      }
    } finally {
      _isSentenceContextMenuActive = false;
    }
  }

  /// 保存难句书签到数据库（增量同步：新增 + 移除）
  ///
  /// 对比初始书签状态与当前 difficultSentences，
  /// 新标记的添加到数据库，取消标记的从数据库移除。
  Future<void> _saveDifficultSentences() async {
    final playerState = ref.read(intensiveListenPlayerProvider);
    final player = ref.read(intensiveListenPlayerProvider.notifier);

    // 初始书签集合 — 使用位置索引，与 difficultSentences 保持一致
    final initialBookmarks = <int>{
      for (final (i, s) in player.sentences.indexed)
        if (s.isBookmarked) i,
    };

    // 新增的难句书签
    final added = playerState.difficultSentences.difference(initialBookmarks);
    for (final index in added) {
      if (index < player.sentences.length) {
        final sentence = player.sentences[index];
        await ref
            .read(favoriteSentenceLifecycleProvider)
            .save(widget.audioItemId, sentence);
      }
    }

    // 取消标记的书签：按位置取出句子逐句取消
    final removedPositions = initialBookmarks.difference(
      playerState.difficultSentences,
    );
    for (final pos in removedPositions) {
      if (pos < player.sentences.length) {
        await ref
            .read(favoriteSentenceLifecycleProvider)
            .remove(widget.audioItemId, player.sentences[pos]);
      }
    }
  }

  /// 进入难句跟读模式
  ///
  /// 精听完成后调用，读取难句书签并进入跟读。
  /// 0 个难句时显示 toast 提示并 pop 回计划页。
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
        progress?.currentSubStage ?? SubStageType.intensiveListen;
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

  /// 「听不太懂」入口：首次点击先弹出自动收藏说明，关闭后再进入讲解。
  ///
  /// 弹窗期间先接管盲听流程，防止倒计时自动翻句；关闭后才记录「已提示」并进入讲解，
  /// 进入讲解时才读取收藏开关，因此弹窗里改的值对本次点击立即生效。
  Future<void> _handleUnclear() async {
    // 听不太懂会自动收藏该句，需要登录。
    if (!await ensureSignedInForFavorite(context: context, ref: ref)) return;
    if (!mounted) return;
    final player = ref.read(intensiveListenPlayerProvider.notifier);
    final reminderShown = ref
        .read(learningSettingsProvider)
        .unclearAutoSaveReminderShown;
    if (reminderShown) {
      player.enterAnnotationMode();
      return;
    }

    player.enterWaitingForUserInBlindMode();
    await showUnclearAutoSaveDialog(context);
    if (!mounted) return;
    await ref
        .read(learningSettingsProvider.notifier)
        .markUnclearAutoSaveReminderShown();
    if (!mounted) return;
    player.enterAnnotationMode();
  }

  /// 处理播放完成
  ///
  /// 弹出完成对话框，支持双按钮："返回计划"和"继续下一步"。
  Future<void> _handleCompleted() async {
    if (_isShowingDialog || _isExiting || !mounted) return;
    _isShowingDialog = true;
    // 自动播完与末句点完成都走这里。完成弹窗期间不计学习时长；关闭弹窗或
    // 重新练习时恢复，确认完成后随页面退出停止。
    ref.read(intensiveListenPlayerProvider.notifier).pauseStudySession();

    final session = ref.read(learningSessionProvider);
    final playerState = ref.read(intensiveListenPlayerProvider);

    // 保存难句书签
    await _saveDifficultSentences();
    final totalDifficultCount = await _loadTotalDifficultCount();

    if (!mounted) return;

    // 自由练习模式：弹窗询问"完成"或"再来一遍"
    if (session.isFreePlay) {
      final l10n = AppLocalizations.of(context)!;
      // 弹窗前递增遍数
      await ref
          .read(learningProgressProvider.notifier)
          .incrementIntensiveListenPassCount(widget.audioItemId);

      if (!mounted) return;

      await handleFreePlayComplete(
        context: context,
        title: l10n.intensiveListenCompleteTitle,
        stats: [
          (value: '${playerState.totalSentences}', label: l10n.statSentences),
          (value: '$totalDifficultCount', label: l10n.statDifficultSentences),
        ],
        message: l10n.intensiveListenCompleteHint,
        onStudyAgain: () async {
          final player = ref.read(intensiveListenPlayerProvider.notifier);
          player.resumeStudySession();
          player.resetToStart();
        },
        onExit: () async {
          _isExiting = true;
          await ref
              .read(learningSessionProvider.notifier)
              .recordCatchUpCompletionIfAny(widget.audioItemId);
          await ref
              .read(learningProgressProvider.notifier)
              .saveIntensiveListenSentenceIndex(
                widget.audioItemId,
                null,
                isFreePlay: true,
              );
          await ref.read(learningSessionProvider.notifier).exitLearningMode();
          await recordRatingTaskCompletion(
            () => ref.read(ratingPromptTaskCompletionStoreProvider),
          );
          if (mounted) context.pop();
        },
      );
      // 弹窗被关闭按钮或系统返回关闭时继续留在页面学习，恢复计时。
      if (!_isExiting && mounted) {
        ref.read(intensiveListenPlayerProvider.notifier).resumeStudySession();
      }
      _isShowingDialog = false;
      return;
    }

    final stepCtx = _getStepContext();

    // 弹窗前保存统计（事实记录，不影响步骤进度）
    try {
      await ref
          .read(learningProgressProvider.notifier)
          .incrementIntensiveListenPassCount(widget.audioItemId);
    } catch (e) {
      debugPrint('精听保存统计出错: $e');
    }

    if (!mounted) return;

    final l10nDialog = AppLocalizations.of(context)!;
    final result = await showStepCompleteDialog(
      context: context,
      title: l10nDialog.intensiveListenCompleteTitle,
      stats: [
        (
          value: '${playerState.totalSentences}',
          label: l10nDialog.statSentences,
        ),
        (
          value: '$totalDifficultCount',
          label: l10nDialog.statDifficultSentences,
        ),
      ],
      contentBody: Text(l10nDialog.intensiveListenCompleteHint),
      stepIndex: stepCtx.stepIndex,
      totalSteps: stepCtx.totalSteps,
      stageName: stepCtx.stageName,
      isLastStep: stepCtx.isLastStep,
    );

    if (!mounted) return;
    if (result == null) {
      ref.read(intensiveListenPlayerProvider.notifier).resumeStudySession();
      _isShowingDialog = false;
      return;
    }

    AppLogger.log(
      'IntensiveListenScreen',
      '完成弹窗选择 audio=${widget.audioItemId} '
          'action=${result.action.name} stage=${stepCtx.stageName} '
          'isLastStep=${stepCtx.isLastStep}',
    );

    // 用户确认后：按难句比例自动判定难度 + 清除断点 + 标记完成
    try {
      final autoDifficulty = difficultyFromDifficultRatio(
        playerState.totalSentences,
        totalDifficultCount,
      );
      await ref
          .read(learningProgressProvider.notifier)
          .setDifficulty(widget.audioItemId, autoDifficulty);
      await ref
          .read(learningProgressProvider.notifier)
          .saveIntensiveListenSentenceIndex(
            widget.audioItemId,
            null,
            isFreePlay: false,
          );
      await ref
          .read(learningProgressProvider.notifier)
          .completeIntensiveListenAndAutoCompleteShadowingIfNoDifficult(
            widget.audioItemId,
          );
      // 仅用户确认完成对话框后的正常结束才记为任务完成，供评分提醒判断。
      await recordRatingTaskCompletion(
        () => ref.read(ratingPromptTaskCompletionStoreProvider),
      );
    } catch (e) {
      debugPrint('精听完成处理出错: $e');
    }

    if (!mounted) return;

    // 学习版通知提示只挂在首次学习当前第一任务的完成点。
    // 现行任务顺序下，该任务就是逐句精听。
    await maybeShowLearningNotificationPrompt(context, ref);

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

    // 只监听非倒计时字段，排除 pauseRemaining，
    // 避免倒计时每 100ms tick 导致整个页面（含 ListView、句子卡片）重建
    ref.watch(
      intensiveListenPlayerProvider.select(
        (s) => (
          s.currentSentenceIndex,
          s.totalSentences,
          s.currentPlayCount,
          s.settings,
          s.isPlaying,
          s.isPauseBetweenPlays,
          s.isPauseBetweenSentences,
          s.pauseDuration,
          s.isAnnotationMode,
          s.isTextRevealed,
          s.difficultSentences,
          s.isCurrentSentenceAutoMarked,
          s.isCountdownPaused,
          s.isCountdownFastForward,
          s.stepFinished,
          s.playingSenseGroupIndex,
          s.playedSenseGroupIndices,
          s.hasVideo,
        ),
      ),
    );
    final showPlaybackSpeedButton = ref.watch(
      learningSettingsProvider.select((s) => s.showPlaybackSpeedButton),
    );
    final playerState = ref.read(intensiveListenPlayerProvider);
    final player = ref.read(intensiveListenPlayerProvider.notifier);

    final currentSentence = player.currentSentence;
    // 听写时键盘会占去大半屏幕，收起进度信息，把空间留给作答区。
    // 盲听不订阅键盘状态，布局与重建时机保持不变。
    final isKeyboardOpen =
        playerState.settings.practiceMode.isDictation &&
        MediaQuery.viewInsetsOf(context).bottom > 0;

    // 句子时长（如 "3.5s"）和时间戳（如 "00:32.1 - 00:35.6"）分开传递，
    // 由 _ProgressSection 用不同样式渲染以建立视觉层级。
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
          onPrevious: mediaReady ? _handlePrevious : () {},
          onNext: mediaReady ? _handleNext : () {},
          child: PopScope(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              AppLogger.log(
                'Navigation',
                '精听返回回调 didPop=$didPop mediaReady=$mediaReady',
              );
              if (didPop) return;
              if (mediaReady) {
                _handleExit();
              } else {
                _handleMediaStartupExit();
              }
            },
            child: PracticeMediaPresentationHost(
              enabled: playerState.hasVideo,
              audioItemId: widget.audioItemId,
              isPlaying: playerState.isPlaying,
              onPlayPause: _handleCenter,
              fillVisualSurface: true,
              builder: (context, presentation, mediaSurface) => Scaffold(
                appBar: presentation.expanded
                    ? null
                    : AppBar(
                        actionsPadding: const EdgeInsets.only(
                          right: AppSpacing.s,
                        ),
                        title: Text(l10n.intensiveListenAppBarTitle),
                        centerTitle: true,
                        leading: IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: mediaReady
                              ? _handleExit
                              : _handleMediaStartupExit,
                        ),
                        actions: [
                          if (mediaReady) ...[
                            // AI 助手入口：打开前暂停自动推进（同设置按钮的处理）。
                            SentenceChatButton(
                              target: SentenceChatTarget(
                                text: currentSentence?.text ?? '',
                                audioItemId: widget.audioItemId,
                                sentenceIndex: currentSentence?.index,
                              ),
                              onBeforeOpen: () {
                                // 结束查词，避免选区操作条和词典面板留在 AI 助教弹窗后面。
                                _dictPanelHostKey.currentState?.closeIfOpen();
                                if (playerState.annotationState != null) {
                                  player.onAnnotationUserInteraction();
                                } else {
                                  player.enterWaitingForUserInBlindMode();
                                }
                              },
                            ),
                            IconButton(
                              icon: const Icon(Icons.tune),
                              onPressed: () {
                                if (playerState.annotationState != null) {
                                  player.onAnnotationUserInteraction();
                                } else {
                                  player.enterWaitingForUserInBlindMode();
                                }
                                showIntensiveListenSettingsSheet(
                                  context: context,
                                );
                              },
                            ),
                          ],
                        ],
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
                                PracticeProgressBar(
                                  current: playerState.currentSentenceIndex + 1,
                                  total: playerState.totalSentences,
                                  elapsed: currentSentence?.startTime,
                                  remaining:
                                      currentSentence == null ||
                                          player.sentences.isEmpty
                                      ? null
                                      : player.sentences.last.endTime -
                                            currentSentence.startTime,
                                  onSeek: (i) => ref
                                      .read(
                                        intensiveListenPlayerProvider.notifier,
                                      )
                                      .goToSentence(i),
                                ),
                                PracticeSentenceInfoRow(
                                  progressText: l10n.intensiveListenProgress(
                                    playerState.currentSentenceIndex + 1,
                                    playerState.totalSentences,
                                  ),
                                  durationText: durationText,
                                  trailing: BookmarkToggleRow(
                                    isDifficult: playerState.difficultSentences
                                        .contains(
                                          playerState.currentSentenceIndex,
                                        ),
                                    isAutoMarked:
                                        playerState.isCurrentSentenceAutoMarked,
                                    onTap: _toggleAndSaveDifficult,
                                  ),
                                ),
                              ],

                              // 主体内容。固定 key：上方进度信息收起时保留分页与输入状态。
                              Expanded(
                                key: const ValueKey('intensive-content'),
                                child: PracticeSentencePager(
                                  controller: _sentencePager,
                                  pageViewKey: const ValueKey(
                                    'intensive-sentence-page-view',
                                  ),
                                  currentIndex:
                                      playerState.currentSentenceIndex,
                                  itemCount: player.sentences.length,
                                  horizontalPadding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.m,
                                  ),
                                  onSentenceSettled: player.goToSentence,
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
                                    // PageView 会同时预建相邻页。讲解态只能属于 provider
                                    // 当前的源句，目标页在横滑期间始终显示盲听内容。
                                    final showAnnotationContent =
                                        isActivePage &&
                                        playerState.isAnnotationMode;
                                    final practiceMode =
                                        playerState.settings.practiceMode;
                                    final lookupOrigin = DictionaryLookupOrigin(
                                      audioItemId: widget.audioItemId,
                                      sentenceIndex: sentence.index,
                                      sentenceText: sentence.text,
                                      sentenceStartMs:
                                          sentence.startTime.inMilliseconds,
                                      sentenceEndMs:
                                          sentence.endTime.inMilliseconds,
                                    );
                                    final content = showAnnotationContent
                                        ? _AnnotationContent(
                                            child: SentenceExplanationView(
                                              text: sentence.text,
                                              aiNotifier: ref.read(
                                                sentenceAiNotifierProvider,
                                              ),
                                              audioItemId: widget.audioItemId,
                                              wordHighlightSource:
                                                  wordHighlightSource,
                                              senseGroupRangePlayback: player
                                                  .senseGroupRangePlayback,
                                              sentenceIndex: sentence.index,
                                              sentenceStartMs: sentence
                                                  .startTime
                                                  .inMilliseconds,
                                              sentenceEndMs: sentence
                                                  .endTime
                                                  .inMilliseconds,
                                              onStopMainPlayer: () {
                                                player
                                                    .interruptAnnotationForSenseGroup();
                                              },
                                              onToolbarButtonTapped: () {
                                                player
                                                    .onAnnotationUserInteraction();
                                              },
                                              enableGuide: false,
                                              onContextMenuRequested:
                                                  (position) => unawaited(
                                                    _showSentenceContextMenu(
                                                      sentence,
                                                      sentenceIndex,
                                                      position,
                                                    ),
                                                  ),
                                            ),
                                          )
                                        : practiceMode.isDictation
                                        ? DictationPracticeView(
                                            sessionId: widget.audioItemId,
                                            exerciseKey: (
                                              sentenceIndex: sentenceIndex,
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
                                            lookupOrigin: lookupOrigin,
                                            onAnswerChanged:
                                                player.markStudyActivity,
                                            onChecked: player
                                                .enterWaitingForUserInBlindMode,
                                            onNext: _handleNext,
                                            onUnclear: _handleUnclear,
                                            onBeforeLookup: player
                                                .enterWaitingForUserInBlindMode,
                                          )
                                        : PracticeNormalModeView(
                                            l10n: l10n,
                                            theme: theme,
                                            isTextRevealed:
                                                isActivePage &&
                                                playerState.isTextRevealed,
                                            horizontalPadding: EdgeInsets.zero,
                                            showHiddenTextPlaceholderLines:
                                                !playerState.hasVideo ||
                                                !presentation
                                                    .visualTrackVisible,
                                            // 底部收藏按钮仅随当前状态显示；取消收藏后由顶部入口重新收藏。
                                            alwaysShowToggleButton: false,
                                            showBookmarkRow: false,
                                            isDifficult: playerState
                                                .difficultSentences
                                                .contains(sentenceIndex),
                                            onPeekToggle: () {
                                              player
                                                  .enterWaitingForUserInBlindMode();
                                              player.setTextRevealed(
                                                !playerState.isTextRevealed,
                                              );
                                            },
                                            onToggleMark:
                                                _toggleAndSaveDifficult,
                                            onUnclear: () => _handleUnclear(),
                                            sentenceText: sentence.text,
                                            wordHighlightBinding:
                                                wordHighlightBinding,
                                            lookupOrigin: lookupOrigin,
                                            onBeforeLookup: () => player
                                                .enterWaitingForUserInBlindMode(),
                                            onContextMenuRequested:
                                                (position) => unawaited(
                                                  _showSentenceContextMenu(
                                                    sentence,
                                                    sentenceIndex,
                                                    position,
                                                  ),
                                                ),
                                          );
                                    return KeyedSubtree(
                                      key: ValueKey(
                                        'intensive-sentence-mode-$sentenceIndex-'
                                        '${showAnnotationContent
                                            ? 'annotation'
                                            : practiceMode.isDictation
                                            ? practiceMode.name
                                            : 'blind'}',
                                      ),
                                      child: Column(
                                        children: [Expanded(child: content)],
                                      ),
                                    );
                                  },
                                ),
                              ),

                              Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.m,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    PracticePlaybackFooter(
                                      canGoPrev:
                                          playerState.currentSentenceIndex > 0,
                                      isLast:
                                          playerState.currentSentenceIndex >=
                                          playerState.totalSentences - 1,
                                      centerIcon: _buildFooterCenterIcon(
                                        playerState,
                                      ),
                                      centerRing: _buildCenterCountdownRing(
                                        playerState,
                                      ),
                                      onPrevious: _handlePrevious,
                                      onNext: _handleNext,
                                      onCenter: _handleCenter,
                                      studyElapsed: () => player.elapsed,
                                      isManualMode:
                                          playerState.settings.isManualMode,
                                      // 听写不受控制模式影响，改为显示练习模式。
                                      modeLabel:
                                          playerState
                                              .settings
                                              .practiceMode
                                              .isDictation
                                          ? playerState.settings.practiceMode
                                                .label(l10n)
                                          : null,
                                      playCountText: formatPracticePlayCount(
                                        l10n,
                                        currentCount:
                                            playerState.currentPlayCount,
                                        totalCount:
                                            playerState.settings.repeatCount,
                                      ),
                                      statusSuffixText: _formatSpeed(
                                        playerState.settings.playbackSpeed,
                                      ),
                                      playbackSpeed: showPlaybackSpeedButton
                                          ? playerState.settings.playbackSpeed
                                          : null,
                                      onPlaybackSpeedChanged:
                                          showPlaybackSpeedButton
                                          ? _handlePlaybackSpeedSelected
                                          : null,
                                      trailingControl:
                                          SentencePracticeModeButton(
                                            mode: playerState
                                                .settings
                                                .practiceMode,
                                            onChanged:
                                                _handlePracticeModeSelected,
                                          ),
                                      l10n: l10n,
                                      theme: theme,
                                    ),
                                  ],
                                ),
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

/// 标注模式内容容器，与进度区共享左右边界。
class _AnnotationContent extends StatelessWidget {
  final Widget child;

  const _AnnotationContent({required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(children: [Expanded(child: child)]);
  }
}

PlaybackToggleIcon _buildFooterCenterIcon(IntensiveListenState playerState) {
  return _isIntensiveMainPlaybackActive(playerState)
      ? PlaybackToggleIcon.pause
      : PlaybackToggleIcon.play;
}

/// 自动循环间隙（讲解循环遍间 / 盲听句间）。手动模式不自动推进，不属于此类。
bool _isAutoLoopInterval(IntensiveListenState state) =>
    state.isPauseBetweenPlays && !state.settings.isManualMode;

/// 自动循环间隙：主播放按钮外围的环形倒计时。
Widget? _buildCenterCountdownRing(IntensiveListenState playerState) {
  if (!_isAutoLoopInterval(playerState)) return null;
  return PlaybackCountdownRing(
    total: playerState.pauseDuration,
    isPaused: playerState.isCountdownPaused,
    isFastForward: playerState.isCountdownFastForward,
  );
}

bool _isIntensiveMainPlaybackActive(IntensiveListenState state) {
  // 讲解循环的遍间间隙由 provider 维护 isPlaying；盲听的自动间隙同样显示暂停图标。
  if (state.isAnnotationMode) return state.isPlaying;
  if (_isAutoLoopInterval(state)) return true;
  return state.isPlaying &&
      !state.isPauseBetweenPlays &&
      !state.isPauseBetweenSentences;
}

extension on _IntensiveListenPlayerScreenState {
  void _handlePrevious() {
    final playerState = ref.read(intensiveListenPlayerProvider);
    if (playerState.currentSentenceIndex <= 0) {
      return;
    }
    final player = ref.read(intensiveListenPlayerProvider.notifier);
    final targetIndex = playerState.currentSentenceIndex - 1;
    unawaited(
      _sentencePager.animateAndCommit(
        targetIndex,
        commit: () => player.goToSentence(targetIndex),
      ),
    );
  }

  void _handleNext() {
    final playerState = ref.read(intensiveListenPlayerProvider);
    final player = ref.read(intensiveListenPlayerProvider.notifier);
    final isLast =
        playerState.currentSentenceIndex >= playerState.totalSentences - 1;
    if (isLast) {
      player.stopPlayback();
      unawaited(_handleCompleted());
      return;
    }
    final targetIndex = playerState.currentSentenceIndex + 1;
    unawaited(
      _sentencePager.animateAndCommit(
        targetIndex,
        commit: () => player.goToSentence(targetIndex),
      ),
    );
  }

  /// 速度按钮选定新速度后应用。
  ///
  /// 走与设置面板滑块相同的 `updateSettings` 链路，速度变化由 `ref.listen` 应用到引擎；
  /// 不改变播放 / 暂停状态。
  void _handlePlaybackSpeedSelected(double speed) {
    final currentSettings = ref.read(intensiveListenPlayerProvider).settings;
    ref
        .read(intensiveListenPlayerProvider.notifier)
        .updateSettings(currentSettings.copyWith(playbackSpeed: speed));
  }

  /// 与设置面板共用同一份设置，持久化与同步由 `updateSettings` 负责。
  void _handlePracticeModeSelected(SentencePracticeMode mode) {
    // 查词会话绑定在当前内容上，切换模式后原内容会被替换。
    _dictPanelHostKey.currentState?.closeIfOpen();
    final currentSettings = ref.read(intensiveListenPlayerProvider).settings;
    showPracticeModeSwitchHint(
      context,
      previous: currentSettings.practiceMode,
      selected: mode,
    );
    ref
        .read(intensiveListenPlayerProvider.notifier)
        .updateSettings(currentSettings.copyWith(practiceMode: mode));
  }

  void _handleCenter() {
    final playerState = ref.read(intensiveListenPlayerProvider);
    final player = ref.read(intensiveListenPlayerProvider.notifier);
    AppLogger.log(
      'IntensivePlayPause',
      'isPlaying=${playerState.isPlaying} '
          'isPauseBetweenPlays=${playerState.isPauseBetweenPlays} '
          'isAnnotationMode=${playerState.isAnnotationMode}',
    );
    if (playerState.isPlaying) {
      unawaited(player.pause());
      return;
    }
    // 盲听自动间隙：点击即停止自动推进，进入等待用户。
    if (_isAutoLoopInterval(playerState) && !playerState.isAnnotationMode) {
      player.enterWaitingForUserInBlindMode();
      return;
    }
    if (playerState.isPauseBetweenPlays) {
      unawaited(player.replayDuringCountdown());
      return;
    }
    if (playerState.isAnnotationMode) {
      if (player.hasPausedPlaybackPosition) {
        unawaited(player.resume());
      } else {
        unawaited(player.replayInAnnotationMode());
      }
      return;
    }
    unawaited(player.resume());
  }
}

/// 统一显示速度标签：始终保留一位小数。
String _formatSpeed(double speed) => formatPlaybackSpeedLabel(speed);
