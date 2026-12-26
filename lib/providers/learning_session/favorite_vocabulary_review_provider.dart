/// 收藏词汇闪卡复习状态与控制器。
///
/// 会话状态机复用通用调度引擎 `ScheduledFlashcardController<FlashcardItem>`
/// （`lib/features/scheduled_flashcard/`），机制与 `BookmarkReview`
/// （收藏句复习）完全一致；区别只在于：
/// - 正面重播调用的是词汇收藏列表同款的 `textPlaybackProvider`
///   （CDN 单词音频优先，回退 TTS），不是收藏句用的前台音频引擎；
/// - 背面复用调度器的评分预览，并支持来源句原音区间与 TTS 兜底播放。
/// 所有播放操作都用 generation 隔离，切卡、翻面和退出后，旧异步回调不能恢复
/// 播放或污染状态。
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../database/providers.dart';
import '../../features/auth/providers/auth_providers.dart';
import '../../features/media_readiness/media_readiness_provider.dart';
import '../../features/memory_scheduler/domain/memory_rating.dart';
import '../../features/memory_scheduler/domain/memory_scheduler_results.dart';
import '../../features/memory_scheduler/providers/memory_scheduler_providers.dart';
import '../../config/ai_prewarm_config.dart';
import '../../features/scheduled_flashcard/application/flashcard_auto_advance.dart';
import '../../features/scheduled_flashcard/application/scheduled_flashcard_controller.dart';
import '../../features/scheduled_flashcard/domain/scheduled_flashcard.dart';
import '../../features/scheduled_flashcard/domain/review_session_summary.dart';
import '../../models/flashcard_item.dart';
import '../../models/favorite_review_settings.dart';
import '../../models/study_stage.dart';
import '../../services/app_logger.dart';
import '../../services/pronunciation/local_audio_clip_player.dart';
import '../../services/study_session_timer.dart';
import '../favorite_review_settings_provider.dart';
import '../favorite_vocabulary_lifecycle_provider.dart';
import '../pronunciation/pronunciation_providers.dart';
import '../short_audio_player_provider.dart';
import 'favorite_vocabulary_deck_source.dart';
import '../../services/pronunciation/source_sentence_player.dart';

part 'favorite_vocabulary_review_provider.g.dart';

enum FavoriteVocabularyReviewFace { front, back }

enum FavoriteVocabularyReviewPlaybackState { idle, loading, playing, failed }

/// 来源句素材尚未下载、无法播放原声的一次性通知。
///
/// 按实例区分：同一素材再次播放时创建新实例，页面才会再次提示。
class SourceDownloadNotice {
  SourceDownloadNotice(this.audioItemId);

  final String audioItemId;
}

@immutable
class FavoriteVocabularyReviewState {
  const FavoriteVocabularyReviewState({
    this.currentCard,
    this.initialTotal = 0,
    this.remainingCount = 0,
    this.face = FavoriteVocabularyReviewFace.front,
    this.wordPlaybackState = FavoriteVocabularyReviewPlaybackState.idle,
    this.sourcePlaybackState = FavoriteVocabularyReviewPlaybackState.idle,
    this.isRemoving = false,
    this.mediaError,
    this.sourceDownloadNotice,
    this.removeError,
    this.preview,
    this.isSubmittingRating = false,
    this.reviewedCount = 0,
    this.completionSummary,
    this.upcomingCards = const [],
    this.autoAdvance = FlashcardAutoAdvanceState.idle,
  });

  final FlashcardItem? currentCard;

  /// 自动模式的倒计时与用户接管状态；手动模式下始终为 idle。
  final FlashcardAutoAdvanceState autoAdvance;

  /// 当前卡之后即将展示的卡片，供页面提前预热 AI 内容。
  final List<FlashcardItem> upcomingCards;
  final int initialTotal;
  final int remainingCount;
  final FavoriteVocabularyReviewFace face;
  final FavoriteVocabularyReviewPlaybackState wordPlaybackState;
  final FavoriteVocabularyReviewPlaybackState sourcePlaybackState;
  final bool isRemoving;
  final String? mediaError;

  /// 最近一次因素材未下载而没有播放来源句的通知，由页面负责提示。
  final SourceDownloadNotice? sourceDownloadNotice;
  final String? removeError;
  final MemoryRatingPreviewSet? preview;
  final bool isSubmittingRating;
  final int reviewedCount;
  final ReviewSessionSummary? completionSummary;

  double get progress =>
      initialTotal == 0 ? 0 : (initialTotal - remainingCount) / initialTotal;

  FavoriteVocabularyReviewState copyWith({
    FlashcardItem? currentCard,
    bool clearCurrentCard = false,
    int? initialTotal,
    int? remainingCount,
    FavoriteVocabularyReviewFace? face,
    FavoriteVocabularyReviewPlaybackState? wordPlaybackState,
    FavoriteVocabularyReviewPlaybackState? sourcePlaybackState,
    bool? isRemoving,
    String? mediaError,
    bool clearMediaError = false,
    SourceDownloadNotice? sourceDownloadNotice,
    String? removeError,
    bool clearRemoveError = false,
    MemoryRatingPreviewSet? preview,
    bool clearPreview = false,
    bool? isSubmittingRating,
    int? reviewedCount,
    ReviewSessionSummary? completionSummary,
    bool clearCompletionSummary = false,
    List<FlashcardItem>? upcomingCards,
    FlashcardAutoAdvanceState? autoAdvance,
  }) => FavoriteVocabularyReviewState(
    currentCard: clearCurrentCard ? null : currentCard ?? this.currentCard,
    initialTotal: initialTotal ?? this.initialTotal,
    remainingCount: remainingCount ?? this.remainingCount,
    face: face ?? this.face,
    wordPlaybackState: wordPlaybackState ?? this.wordPlaybackState,
    sourcePlaybackState: sourcePlaybackState ?? this.sourcePlaybackState,
    isRemoving: isRemoving ?? this.isRemoving,
    mediaError: clearMediaError ? null : mediaError ?? this.mediaError,
    sourceDownloadNotice: sourceDownloadNotice ?? this.sourceDownloadNotice,
    removeError: clearRemoveError ? null : removeError ?? this.removeError,
    preview: clearPreview ? null : preview ?? this.preview,
    isSubmittingRating: isSubmittingRating ?? this.isSubmittingRating,
    reviewedCount: reviewedCount ?? this.reviewedCount,
    completionSummary: clearCompletionSummary
        ? null
        : completionSummary ?? this.completionSummary,
    upcomingCards: upcomingCards ?? this.upcomingCards,
    autoAdvance: autoAdvance ?? this.autoAdvance,
  );
}

@Riverpod(keepAlive: true)
class FavoriteVocabularyReview extends _$FavoriteVocabularyReview {
  /// 来源句播放标识；同时用于区分本页播放与卡面上的例句朗读。
  static const _sourcePlaybackKey = 'favorite-vocabulary-review-source';

  int _generation = 0;
  bool _hasSourcePlayback = false;
  late final AppLifecycleListener _lifecycleListener;
  StudySessionTimer? _studySessionTimer;
  ScheduledFlashcardController<FlashcardItem>? _controller;
  bool _hasSession = false;
  int _orderGeneration = 0;
  ReviewSessionSummary _summary = const ReviewSessionSummary();
  Future<void>? _disposeSessionInFlight;

  late final FlashcardAutoAdvance _autoAdvance;

  /// 应用退到后台时不启动自动推进倒计时，回到前台再按当前卡面重新计时。
  bool _isAppInBackground = false;

  /// 当前收藏词汇复习会话的前台有效时长。
  Duration get elapsed => _studySessionTimer?.elapsed ?? Duration.zero;

  /// 标记用户仍在收藏词汇复习页面活动，让页面级计时器恢复前台计时。
  void markStudyActivity() => _studySessionTimer?.markActivity();

  @override
  FavoriteVocabularyReviewState build() {
    _autoAdvance = FlashcardAutoAdvance(
      onChanged: (autoAdvance) {
        if (ref.mounted) state = state.copyWith(autoAdvance: autoAdvance);
      },
      onElapsed: _handleAutoAdvanceElapsed,
      log: (message) => AppLogger.log('FavoriteVocabularyReview', message),
    );
    ref.listen(favoriteReviewSettingsProvider, (previous, next) {
      if (previous != null && previous.order != next.order) {
        unawaited(_applyReviewOrder(next));
      }
      if (previous != null && previous.isAutoAdvance && !next.isAutoAdvance) {
        _autoAdvance.reset();
      }
    });
    // 用户朗读 AI 查词例句等非本页发起的内容时，当前卡面交给用户，避免自动评分打断朗读。
    ref.listen(textPlaybackProvider, (previous, next) {
      final playingKey = next.playingKey;
      if (!_hasSession ||
          playingKey == null ||
          playingKey == _sourcePlaybackKey ||
          playingKey == state.currentCard?.dbKey) {
        return;
      }
      takeOverAutoAdvance('example-speech');
    });
    final playback = ref.read(textPlaybackProvider.notifier);
    _lifecycleListener = AppLifecycleListener(
      onStateChange: (value) {
        if (value == AppLifecycleState.paused ||
            value == AppLifecycleState.hidden ||
            value == AppLifecycleState.detached) {
          _isAppInBackground = true;
          _autoAdvance.cancel('app-background');
          unawaited(interruptPlayback());
        } else if (value == AppLifecycleState.resumed && _isAppInBackground) {
          _isAppInBackground = false;
          _maybeStartAutoAdvance();
        }
      },
    );
    ref.onDispose(() {
      _generation++;
      _autoAdvance.dispose();
      _lifecycleListener.dispose();
      _controller?.dispose();
      unawaited(playback.stop());
      unawaited(_studySessionTimer?.dispose());
    });
    return const FavoriteVocabularyReviewState();
  }

  /// 建立只含 FSRS 到期收藏词汇（单词 + 意群）的本次复习快照。
  Future<void> initialize() async {
    // 上次会话的收尾会清空 controller 与状态；等它结束再建新会话，避免退出后
    // 立即重新打开时新会话被旧收尾清掉。
    await _disposeSessionInFlight;
    await _studySessionTimer?.dispose();
    _studySessionTimer = null;
    _summary = const ReviewSessionSummary();
    _generation++;
    _autoAdvance.reset();
    unawaited(ref.read(textPlaybackProvider.notifier).stop());

    _controller?.dispose();
    _hasSession = true;
    _orderGeneration++;
    final scheduler = ref.read(memorySchedulerProvider);
    final reviewSettings = ref.read(favoriteReviewSettingsProvider);
    final controller = ScheduledFlashcardController<FlashcardItem>(
      deckSource: FavoriteVocabularyDeckSource(
        favoriteReviewDao: ref.read(favoriteReviewDaoProvider),
        scheduler: scheduler,
        settings: reviewSettings,
      ),
      ratingPort: MemorySchedulerFlashcardRatingPort(scheduler),
      operationIdGenerator: ref.read(memoryIdGeneratorProvider),
      retryPolicy: favoriteReviewRetryPolicy(reviewSettings),
      logger: (message) => AppLogger.log('FavoriteVocabularyReview', message),
    );
    _controller = controller;
    AppLogger.log(
      'FavoriteVocabularyReview',
      'load.start source=memory_schedules providerGeneration=$_generation',
    );
    await controller.load();
    if (!identical(_controller, controller)) return;
    final completionSummary =
        controller.state.phase == ScheduledFlashcardPhase.completed
        ? _summary.complete(elapsed: Duration.zero, reviewedCount: 0)
        : null;
    state = _stateFromController(
      controller,
      completionSummary: completionSummary,
    );
    if (completionSummary != null) return;
    // 每次新建复习快照都创建新的计时会话，避免复用已停止的 timer。
    final timer = StudySessionTimer(
      studyTimeService: ref.read(studyTimeServiceProvider),
      stage: StudyStage.savedVocabularyReview,
      activityGate: ref.read(studyActivityGateProvider),
      idleTimeout: const Duration(minutes: 2),
      logScope: 'SavedVocabularyReviewTimer',
    );
    _studySessionTimer = timer;
    timer.start();
  }

  /// 设置面板切换顺序后，只重新排列当前会话尚未处理的词汇与意群。
  Future<void> _applyReviewOrder(FavoriteReviewSettings settings) async {
    final controller = _controller;
    if (!_hasSession || controller == null) return;
    final generation = ++_orderGeneration;
    AppLogger.log(
      'FavoriteVocabularyReview',
      'reorder.load.start order=${settings.order} '
          'source=memory_schedules generation=$generation',
    );
    try {
      final scheduler = ref.read(memorySchedulerProvider);
      final loadStopwatch = Stopwatch()..start();
      final orderedDeck = await FavoriteVocabularyDeckSource(
        favoriteReviewDao: ref.read(favoriteReviewDaoProvider),
        scheduler: scheduler,
        settings: settings,
      ).loadForReordering();
      if (generation != _orderGeneration ||
          !identical(_controller, controller)) {
        AppLogger.log(
          'FavoriteVocabularyReview',
          'reorder.load.discarded generation=$generation '
              'activeGeneration=$_orderGeneration',
        );
        return;
      }
      AppLogger.log(
        'FavoriteVocabularyReview',
        'reorder.load.success order=${settings.order} '
            'deckCount=${orderedDeck.length} '
            'elapsedMs=${loadStopwatch.elapsedMilliseconds} '
            'first=${orderedDeck.isEmpty ? 'none' : orderedDeck.first.subject.subjectId}',
      );
      if (controller.reorderPending(orderedDeck)) {
        _autoAdvance.cancel('reorder');
        state = _stateFromController(controller);
      } else {
        // 首卡未变时保留当前翻面等状态，只同步重排后的后续卡片。
        state = state.copyWith(upcomingCards: _upcomingCards(controller));
      }
    } catch (error) {
      AppLogger.log(
        'FavoriteVocabularyReview',
        'reorder.load.error order=${settings.order} '
            'generation=$generation error=$error',
      );
    }
  }

  /// 仅在共享偏好开启时自动播放正面；手动重播不受该偏好影响。
  /// 自动模式下不自动播放时直接开始翻面倒计时。
  Future<void> startCurrentCard() async {
    if (ref.read(favoriteReviewSettingsProvider).autoPlayFront) {
      await replayCurrent();
    } else {
      _maybeStartAutoAdvance();
    }
  }

  /// 立即废弃旧播放，重新朗读当前词汇（CDN 单词音频优先，回退 TTS）。
  ///
  /// 自动模式下重播会先停止倒计时，播放结束（含用户停止）后重新计时；
  /// 播放失败或被其它播放抢占时不计时。
  Future<void> replayCurrent() async {
    final card = state.currentCard;
    if (card == null) return;
    _autoAdvance.cancel('replay');
    final generation = ++_generation;
    final player = ref.read(textPlaybackProvider.notifier);
    await player.stop();
    if (!_isCurrent(generation, card)) return;
    markStudyActivity();
    state = state.copyWith(
      wordPlaybackState: FavoriteVocabularyReviewPlaybackState.loading,
      sourcePlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
      clearMediaError: true,
    );
    try {
      if (!_isCurrent(generation, card)) return;
      state = state.copyWith(
        wordPlaybackState: FavoriteVocabularyReviewPlaybackState.playing,
      );
      final stopwatch = Stopwatch()..start();
      // 与查词弹窗和收藏词汇列表共用同一默认朗读入口：多发音时播稳定排序后的第一条。
      try {
        final result = await player.speakWithResult(
          card.displayText,
          key: card.dbKey,
        );
        if (!_isCurrent(generation, card)) return;
        switch (result) {
          case AudioPlaybackResult.completed:
            _recordCompletedVocabularyPlayback(
              text: card.displayText,
              duration: stopwatch.elapsed,
            );
            state = state.copyWith(
              wordPlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
            );
            _maybeStartAutoAdvance();
          case AudioPlaybackResult.cancelled:
            // 用户停止会先使 generation 失效；走到这里是被其它播放抢占，不能自动推进。
            _logPlaybackPreempted('word', card);
            state = state.copyWith(
              wordPlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
            );
          case AudioPlaybackResult.failed:
            state = state.copyWith(
              wordPlaybackState: FavoriteVocabularyReviewPlaybackState.failed,
              mediaError: 'audio_unavailable',
            );
        }
      } finally {
        stopwatch.stop();
      }
    } catch (error, stackTrace) {
      if (!_isCurrent(generation, card)) return;
      AppLogger.log(
        'FavoriteVocabularyReview',
        'playback failed error=$error\n$stackTrace',
      );
      state = state.copyWith(
        wordPlaybackState: FavoriteVocabularyReviewPlaybackState.failed,
        mediaError: 'audio_unavailable',
      );
    }
  }

  Future<void> toggleCurrentPlayback() async {
    final playbackState = state.wordPlaybackState;
    if (playbackState == FavoriteVocabularyReviewPlaybackState.loading ||
        playbackState == FavoriteVocabularyReviewPlaybackState.playing) {
      await interruptPlayback();
      // 用户停止播放也算本面播放结束，自动模式下开始倒计时。
      _maybeStartAutoAdvance();
      return;
    }
    await replayCurrent();
  }

  /// 翻到背面后预取三档评分结果，评分语义与收藏句保持一致。
  Future<void> revealBack() async {
    final controller = _controller;
    final card = state.currentCard;
    if (controller == null ||
        card == null ||
        state.face != FavoriteVocabularyReviewFace.front) {
      return;
    }
    // 每张卡的正反面各自独立判断自动 / 接管：翻到背面时清除正面的接管状态。
    _autoAdvance.reset();
    await interruptPlayback();
    controller.revealAnswer();
    state = state.copyWith(
      face: FavoriteVocabularyReviewFace.back,
      clearPreview: true,
    );
    await controller.preview();
    if (!identical(_controller, controller)) return;
    if (state.currentCard == card &&
        state.face == FavoriteVocabularyReviewFace.back) {
      state = state.copyWith(preview: controller.state.preview);
      // 没有可播的来源句（未登录或无来源句）时，自动模式直接开始倒计时。
      if (ref.read(favoriteReviewSettingsProvider).autoPlayBack &&
          _canPlaySourceSentence()) {
        unawaited(playSourceSentence());
      } else {
        _maybeStartAutoAdvance();
      }
    }
  }

  /// 背面的来源句播放前提：已登录且当前卡有来源句。
  bool _canPlaySourceSentence() {
    final sentenceText = state.currentCard?.sentenceText;
    return ref.read(isAuthenticatedProvider) &&
        state.face == FavoriteVocabularyReviewFace.back &&
        sentenceText != null &&
        sentenceText.trim().isNotEmpty;
  }

  /// 按收藏词汇列表同一契约播放来源句：原音区间优先，不可用时回退 TTS；
  /// 有原声区间但素材尚未下载时不播放，只通知页面提示下载，自动模式照常开始倒计时。
  ///
  /// 自动模式下播放结束（含用户停止）后开始「听懂了」倒计时；
  /// 播放失败或被其它播放抢占时不计时。
  Future<void> playSourceSentence() async {
    if (!_canPlaySourceSentence()) return;
    final card = state.currentCard!;
    final sentenceText = card.sentenceText!;
    _autoAdvance.cancel('replay-source');
    final generation = ++_generation;
    await interruptPlayback();
    if (!_isCurrent(generation + 1, card)) return;
    final audioItemId = card.audioItemId;
    if (audioItemId != null &&
        SourceSentencePlayer.hasOriginalRange(
          card.sentenceStartMs,
          card.sentenceEndMs,
        ) &&
        ref.read(mediaReadinessProvider(audioItemId)).isAwaitingDownload) {
      AppLogger.log(
        'FavoriteVocabularyReview',
        'source playback skipped reason=awaiting-download item=$audioItemId',
      );
      state = state.copyWith(
        sourceDownloadNotice: SourceDownloadNotice(audioItemId),
        clearMediaError: true,
      );
      _maybeStartAutoAdvance();
      return;
    }
    final player = SourceSentencePlayer(
      audioItemDao: ref.read(audioItemDaoProvider),
      audioClipPlayer: ref.read(shortAudioPlayerProvider),
      isPlaybackCurrent: () => _isCurrent(generation + 1, card),
      speak: (text, key) => ref
          .read(textPlaybackProvider.notifier)
          .speakWithResult(text, key: key),
    );
    var hasPlaybackEnded = false;
    try {
      _hasSourcePlayback = true;
      markStudyActivity();
      state = state.copyWith(
        wordPlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
        sourcePlaybackState: FavoriteVocabularyReviewPlaybackState.playing,
        clearMediaError: true,
      );
      final stopwatch = Stopwatch()..start();
      try {
        final result = await player.play(
          audioItemId: card.audioItemId,
          sentenceText: sentenceText,
          sentenceStartMs: card.sentenceStartMs,
          sentenceEndMs: card.sentenceEndMs,
          playbackKey: _sourcePlaybackKey,
        );
        if (_isCurrent(generation + 1, card)) {
          switch (result) {
            case AudioPlaybackResult.completed:
              _recordCompletedVocabularyPlayback(
                text: sentenceText,
                duration: stopwatch.elapsed,
              );
              hasPlaybackEnded = true;
            case AudioPlaybackResult.cancelled:
              // 与单词播放一致：被其它播放抢占不算播完，不开始倒计时。
              _logPlaybackPreempted('source', card);
            case AudioPlaybackResult.failed:
              state = state.copyWith(mediaError: 'audio_unavailable');
          }
        }
      } finally {
        stopwatch.stop();
      }
    } catch (error, stackTrace) {
      AppLogger.log(
        'FavoriteVocabularyReview',
        'source playback failed error=$error\n$stackTrace',
      );
    } finally {
      if (_isCurrent(generation + 1, card)) {
        _hasSourcePlayback = false;
        state = state.copyWith(
          sourcePlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
        );
        if (hasPlaybackEnded) _maybeStartAutoAdvance();
      }
    }
  }

  void _logPlaybackPreempted(String target, FlashcardItem card) =>
      AppLogger.log(
        'FavoriteVocabularyReview',
        'play preempted target=$target card=${card.memorySubjectId}',
      );

  /// 切换当前来源句播放；播放中再次点击会停止，空闲时从头播放。
  Future<void> toggleSourcePlayback() async {
    final playbackState = state.sourcePlaybackState;
    if (playbackState == FavoriteVocabularyReviewPlaybackState.loading ||
        playbackState == FavoriteVocabularyReviewPlaybackState.playing) {
      await interruptPlayback();
      // 用户停止播放也算本面播放结束，自动模式下开始倒计时。
      _maybeStartAutoAdvance();
      return;
    }
    await playSourceSentence();
  }

  /// 提交评分前先中断单词、来源句和 TTS 播放，避免最后一张卡进入完成页后
  /// 仍有共享播放器继续运行；成功后推进队列，失败保留当前背面以便重试。
  Future<void> selectRating(MemoryRating rating) async {
    final controller = _controller;
    final card = state.currentCard;
    if (controller == null ||
        card == null ||
        state.face != FavoriteVocabularyReviewFace.back ||
        state.isSubmittingRating ||
        state.preview == null) {
      return;
    }
    _autoAdvance.cancel('rating');
    state = state.copyWith(isSubmittingRating: true);
    // 评分是当前卡片生命周期的终点，不能依赖下一张卡的自动播放间接停止旧媒体。
    try {
      await interruptPlayback();
    } catch (error, stackTrace) {
      AppLogger.log(
        'FavoriteVocabularyReview',
        'interrupt playback before rating failed error=$error\n$stackTrace',
      );
      state = state.copyWith(isSubmittingRating: false);
      return;
    }
    if (!identical(_controller, controller) ||
        !identical(state.currentCard, card) ||
        state.face != FavoriteVocabularyReviewFace.back) {
      return;
    }
    final submitted = await controller.submitRating(rating);
    if (!identical(_controller, controller)) return;
    if (submitted) {
      // 进入下一张卡：清除上一张卡的用户接管，恢复自动推进。
      _autoAdvance.reset();
      final subjectId = card.memorySubjectId;
      if (subjectId != null) {
        _summary = _summary.recordRating(subjectId: subjectId, rating: rating);
      }
      final completionSummary = _completionSummaryIfFinished(controller);
      state = _stateFromController(
        controller,
        completionSummary: completionSummary,
      );
      if (controller.state.current != null) unawaited(startCurrentCard());
    } else {
      AppLogger.log(
        'FavoriteVocabularyReview',
        'rating submission failed error=${controller.state.error}',
      );
      // 评分失败时停在背面交给用户重试，避免自动评分反复失败。
      _autoAdvance.takeOver('rating-failed');
      if (!identical(controller.state.current?.content, card)) {
        state = _stateFromController(
          controller,
          completionSummary: _completionSummaryIfFinished(controller),
        );
      } else {
        state = state.copyWith(
          isSubmittingRating: false,
          preview: controller.state.preview,
          clearPreview: controller.state.preview == null,
        );
      }
    }
  }

  /// 取消收藏并归档当前调度卡，成功后移除当前卡并进入下一张。
  ///
  /// 此流程与收藏句复习保持一致：先停止媒体，再软删除收藏记录，归档仍 active
  /// 的 FSRS 调度快照，最后由通用控制器推进队列；任一持久化步骤失败均保留当前卡。
  Future<void> removeCurrentVocabulary() async {
    final controller = _controller;
    final card = state.currentCard;
    if (controller == null || card == null || state.isRemoving) return;
    _autoAdvance.cancel('unsave');
    await interruptPlayback();
    state = state.copyWith(isRemoving: true, clearRemoveError: true);
    try {
      switch (card) {
        case FlashcardWordItem():
          await ref
              .read(favoriteVocabularyLifecycleProvider)
              .removeWord(card.dbKey);
        case FlashcardPhraseItem():
          await ref
              .read(favoriteVocabularyLifecycleProvider)
              .removeSenseGroup(card.dbKey);
      }
      if (!identical(_controller, controller)) return;
      controller.removeCurrent();
      _autoAdvance.reset();
      state = _stateFromController(
        controller,
        completionSummary: _completionSummaryIfFinished(controller),
      );
      if (controller.state.current != null) unawaited(startCurrentCard());
    } catch (error, stackTrace) {
      AppLogger.log(
        'FavoriteVocabularyReview',
        'unsave failed error=$error\n$stackTrace',
      );
      state = state.copyWith(isRemoving: false, removeError: 'unsave_failed');
    }
  }

  /// 用户在当前卡面上做了需要思考的操作（查词、AI 查词、打开设置等），
  /// 本面不再自动推进，翻面或进入下一张卡后恢复。手动模式下不影响任何流程。
  void takeOverAutoAdvance(String reason) {
    if (!ref.read(favoriteReviewSettingsProvider).isAutoAdvance) return;
    _autoAdvance.takeOver(reason);
  }

  /// 自动模式下，当前卡面播放空闲时开始倒计时：正面到点查看答案，背面到点选择「听懂了」。
  ///
  /// 播放失败、提交中、用户接管、已有倒计时或应用在后台时不启动。
  void _maybeStartAutoAdvance() {
    final settings = ref.read(favoriteReviewSettingsProvider);
    if (!settings.isAutoAdvance ||
        !_hasSession ||
        _isAppInBackground ||
        _autoAdvance.isCountingDown) {
      return;
    }
    final current = state;
    if (current.currentCard == null ||
        current.completionSummary != null ||
        current.isRemoving ||
        current.isSubmittingRating ||
        current.wordPlaybackState !=
            FavoriteVocabularyReviewPlaybackState.idle ||
        current.sourcePlaybackState !=
            FavoriteVocabularyReviewPlaybackState.idle) {
      return;
    }
    final action = switch (current.face) {
      FavoriteVocabularyReviewFace.front =>
        FlashcardAutoAdvanceAction.revealAnswer,
      FavoriteVocabularyReviewFace.back =>
        current.preview == null ? null : FlashcardAutoAdvanceAction.rateGood,
    };
    if (action == null) return;
    _autoAdvance.start(action, settings.autoAdvanceDelay);
  }

  /// 倒计时结束：自动推进视为学习活动，避免无触摸时计时器判定空闲。
  void _handleAutoAdvanceElapsed(FlashcardAutoAdvanceAction action) {
    if (!ref.mounted) return;
    markStudyActivity();
    switch (action) {
      case FlashcardAutoAdvanceAction.revealAnswer:
        unawaited(revealBack());
      case FlashcardAutoAdvanceAction.rateGood:
        unawaited(selectRating(MemoryRating.good));
    }
  }

  Future<void> interruptPlayback() async {
    _generation++;
    if (state.wordPlaybackState != FavoriteVocabularyReviewPlaybackState.idle ||
        state.sourcePlaybackState !=
            FavoriteVocabularyReviewPlaybackState.idle) {
      state = state.copyWith(
        wordPlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
        sourcePlaybackState: FavoriteVocabularyReviewPlaybackState.idle,
      );
    }
    await ref.read(textPlaybackProvider.notifier).stop();
    if (_hasSourcePlayback) {
      _hasSourcePlayback = false;
      await ref.read(shortAudioPlayerProvider).stop();
    }
  }

  /// 幂等结束复习会话，确保退出路由和页面回调不会重复清理资源或漏刷统计。
  Future<void> disposeSession() {
    if (!ref.mounted) return Future<void>.value();
    final inFlight = _disposeSessionInFlight;
    if (inFlight != null) return inFlight;
    final operation = _disposeSessionImpl();
    late final Future<void> tracked;
    tracked = operation.whenComplete(() {
      if (identical(_disposeSessionInFlight, tracked)) {
        _disposeSessionInFlight = null;
      }
    });
    _disposeSessionInFlight = tracked;
    return tracked;
  }

  Future<void> _disposeSessionImpl() async {
    _orderGeneration++;
    _hasSession = false;
    _autoAdvance.reset();
    try {
      await interruptPlayback();
    } catch (error, stackTrace) {
      AppLogger.log(
        'StudyExit',
        'favorite vocabulary playback cleanup failed error=$error\n$stackTrace',
      );
    }

    final timer = _studySessionTimer;
    try {
      await timer?.stop();
    } catch (error, stackTrace) {
      AppLogger.log(
        'StudyExit',
        'favorite vocabulary timer stop failed error=$error\n$stackTrace',
      );
    }
    try {
      await ref.read(studyTimeServiceProvider).flush();
    } catch (error, stackTrace) {
      AppLogger.log(
        'StudyExit',
        'favorite vocabulary statistics flush failed error=$error\n$stackTrace',
      );
    } finally {
      try {
        await timer?.dispose();
      } catch (error, stackTrace) {
        AppLogger.log(
          'StudyExit',
          'favorite vocabulary timer cleanup failed error=$error\n$stackTrace',
        );
      }
      if (identical(_studySessionTimer, timer)) {
        _studySessionTimer = null;
      }
      _controller?.dispose();
      _controller = null;
      state = const FavoriteVocabularyReviewState();
    }
  }

  /// 将通用会话的当前项和计数映射为页面所需的最小状态。
  FavoriteVocabularyReviewState _stateFromController(
    ScheduledFlashcardController<FlashcardItem> controller, {
    ReviewSessionSummary? completionSummary,
  }) => FavoriteVocabularyReviewState(
    currentCard: controller.state.current?.content,
    initialTotal: controller.state.initialTotal,
    remainingCount: controller.state.remainingCount,
    reviewedCount: controller.state.reviewedCount,
    completionSummary: completionSummary,
    upcomingCards: _upcomingCards(controller),
    autoAdvance: _autoAdvance.state,
  );

  List<FlashcardItem> _upcomingCards(
    ScheduledFlashcardController<FlashcardItem> controller,
  ) => controller
      .upcoming(kAiPrewarmAheadCount)
      .map((card) => card.content)
      .toList(growable: false);

  /// 调度器没有下一张可展示卡时，统一产出本次会话的完成快照。
  ///
  /// 评分结束和取消最后一张收藏词汇都会走这里；取消收藏本身不写入 [_summary]。
  ReviewSessionSummary? _completionSummaryIfFinished(
    ScheduledFlashcardController<FlashcardItem> controller,
  ) {
    if (controller.state.phase != ScheduledFlashcardPhase.completed) {
      return null;
    }
    unawaited(_stopTimerSafely());
    return _summary.complete(
      elapsed: _studySessionTimer?.elapsed ?? Duration.zero,
      reviewedCount: controller.state.reviewedCount,
    );
  }

  bool _isCurrent(int generation, FlashcardItem card) =>
      generation == _generation && identical(state.currentCard, card);

  /// 只有完整朗读才提交输入统计；中断、切卡和退出都不会调用此方法。
  void _recordCompletedVocabularyPlayback({
    required String text,
    required Duration duration,
  }) {
    ref
        .read(studyTimeServiceProvider)
        .submitSentencePlayback(
          duration: duration,
          text: text,
          stage: StudyStage.savedVocabularyReview,
        );
  }

  Future<void> _stopTimerSafely() async {
    try {
      await _studySessionTimer?.stop();
    } catch (error, stackTrace) {
      AppLogger.log(
        'StudyExit',
        'favorite vocabulary timer stop failed error=$error\n$stackTrace',
      );
    }
  }
}
