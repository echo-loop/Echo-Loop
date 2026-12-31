/// 精听专用播放器 Provider
///
/// 逐句练习部分复用 [SentencePracticeFlowEngine]，
/// “看不懂后”的详情部分使用精听专用 annotation phase 状态机。
library;

import 'dart:async';

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../analytics/analytics_providers.dart';
import '../../analytics/audio_event_params.dart';
import '../../analytics/models/event_names.dart';
import '../../database/providers.dart';
import '../../features/dictation/domain/sentence_practice_mode.dart';
import '../../models/intensive_listen_settings.dart';
import '../../models/sentence.dart';
import '../../models/sense_group_range_playback.dart';
import '../../models/study_stage.dart';
import '../../models/sentence_playback_result.dart';
import '../../services/app_logger.dart';
import '../../services/study_session_timer.dart';
import '../../services/study_time_service.dart';
import '../../utils/sense_group_timing.dart';
import '../media_engine/media_engine_provider.dart';
import '../sentence_practice_flow/sentence_practice_flow_engine.dart';
import '../sentence_practice_flow/sentence_practice_flow_phase.dart';
import '../sentence_practice_flow/sentence_practice_flow_state.dart';
import '../intensive_annotation/intensive_annotation_phase.dart';
import '../intensive_annotation/intensive_annotation_state.dart';
import '../intensive_listen_prefs_provider.dart';
import '../learning_progress_provider.dart';
import '../learning_settings_provider.dart';
import '../settings_provider.dart';
import 'countdown_controller.dart';
import 'learning_session_provider.dart';
import 'intensive_listen_playback_driver.dart';
import '../../models/sentence_playback_ranges.dart';

part 'intensive_listen_player_provider.g.dart';

/// 计算停顿时长（纯函数）
Duration calculatePauseDuration(
  Duration sentenceDuration,
  IntensiveListenSettings settings,
) {
  switch (settings.pauseMode) {
    case PauseMode.smart:
      final ms = 1000 + (sentenceDuration.inMilliseconds * 0.6).round();
      return Duration(milliseconds: ms.clamp(2000, 20000));
    case PauseMode.fixed:
      return Duration(seconds: settings.fixedPauseSeconds);
    case PauseMode.multiplier:
      final ms = (sentenceDuration.inMilliseconds * settings.pauseMultiplier)
          .round();
      return Duration(milliseconds: ms);
  }
}

/// 精听播放器状态
class IntensiveListenState {
  final int currentSentenceIndex;
  final int totalSentences;
  final int currentPlayCount;
  final IntensiveListenSettings settings;
  final bool isPlaying;
  final bool isPauseBetweenPlays;
  final bool isPauseBetweenSentences;
  final Duration pauseRemaining;
  final Duration pauseDuration;
  final bool isAnnotationMode;
  final bool isTextRevealed;
  final Set<int> difficultSentences;
  final bool isCurrentSentenceAutoMarked;
  final bool isCountdownPaused;
  final bool isCountdownFastForward;
  final bool stepFinished;
  final int? playingSenseGroupIndex;
  final Set<int> playedSenseGroupIndices;

  /// 当前材料是否有视频画面；音频和视频都通过 MediaEngine 播放。
  final bool hasVideo;
  final SentencePracticeFlowState? sentenceFlowState;
  final IntensiveAnnotationState? annotationState;

  const IntensiveListenState({
    this.currentSentenceIndex = 0,
    this.totalSentences = 0,
    this.currentPlayCount = 1,
    this.settings = const IntensiveListenSettings(),
    this.isPlaying = false,
    this.isPauseBetweenPlays = false,
    this.isPauseBetweenSentences = false,
    this.pauseRemaining = Duration.zero,
    this.pauseDuration = Duration.zero,
    this.isAnnotationMode = false,
    this.isTextRevealed = false,
    this.difficultSentences = const {},
    this.isCurrentSentenceAutoMarked = false,
    this.isCountdownPaused = false,
    this.isCountdownFastForward = false,
    this.stepFinished = false,
    this.playingSenseGroupIndex,
    this.playedSenseGroupIndices = const {},
    this.hasVideo = false,
    this.sentenceFlowState,
    this.annotationState,
  });

  static const _sentinel = Object();

  bool get isManualMode => settings.isManualMode;

  IntensiveListenState copyWith({
    int? currentSentenceIndex,
    int? totalSentences,
    int? currentPlayCount,
    IntensiveListenSettings? settings,
    bool? isPlaying,
    bool? isPauseBetweenPlays,
    bool? isPauseBetweenSentences,
    Duration? pauseRemaining,
    Duration? pauseDuration,
    bool? isAnnotationMode,
    bool? isTextRevealed,
    Set<int>? difficultSentences,
    bool? isCurrentSentenceAutoMarked,
    bool? isCountdownPaused,
    bool? isCountdownFastForward,
    bool? stepFinished,
    Object? playingSenseGroupIndex = _sentinel,
    Set<int>? playedSenseGroupIndices,
    bool? hasVideo,
    Object? sentenceFlowState = _sentinel,
    Object? annotationState = _sentinel,
  }) {
    return IntensiveListenState(
      currentSentenceIndex: currentSentenceIndex ?? this.currentSentenceIndex,
      totalSentences: totalSentences ?? this.totalSentences,
      currentPlayCount: currentPlayCount ?? this.currentPlayCount,
      settings: settings ?? this.settings,
      isPlaying: isPlaying ?? this.isPlaying,
      isPauseBetweenPlays: isPauseBetweenPlays ?? this.isPauseBetweenPlays,
      isPauseBetweenSentences:
          isPauseBetweenSentences ?? this.isPauseBetweenSentences,
      pauseRemaining: pauseRemaining ?? this.pauseRemaining,
      pauseDuration: pauseDuration ?? this.pauseDuration,
      isAnnotationMode: isAnnotationMode ?? this.isAnnotationMode,
      isTextRevealed: isTextRevealed ?? this.isTextRevealed,
      difficultSentences: difficultSentences ?? this.difficultSentences,
      isCurrentSentenceAutoMarked:
          isCurrentSentenceAutoMarked ?? this.isCurrentSentenceAutoMarked,
      isCountdownPaused: isCountdownPaused ?? this.isCountdownPaused,
      isCountdownFastForward:
          isCountdownFastForward ?? this.isCountdownFastForward,
      stepFinished: stepFinished ?? this.stepFinished,
      playingSenseGroupIndex: playingSenseGroupIndex == _sentinel
          ? this.playingSenseGroupIndex
          : playingSenseGroupIndex as int?,
      playedSenseGroupIndices:
          playedSenseGroupIndices ?? this.playedSenseGroupIndices,
      hasVideo: hasVideo ?? this.hasVideo,
      sentenceFlowState: sentenceFlowState == _sentinel
          ? this.sentenceFlowState
          : sentenceFlowState as SentencePracticeFlowState?,
      annotationState: annotationState == _sentinel
          ? this.annotationState
          : annotationState as IntensiveAnnotationState?,
    );
  }
}

@Riverpod(keepAlive: true)
class IntensiveListenPlayer extends _$IntensiveListenPlayer {
  SentencePlaybackRanges _playbackRanges =
      const SentencePlaybackRanges.disabled();

  List<Sentence> _sentences = [];
  late SentencePracticeFlowEngine _sentenceEngine;
  final CountdownController _annotationCountdown = CountdownController();
  late IntensiveListenPlaybackDriver _playbackDriver;
  late StudyTimeService _studyTimeService;
  SenseGroupRangePlayback? _senseGroupRangePlayback;
  StudySessionTimer? _studySessionTimer;
  Future<void>? _disposePlayerInFlight;

  int _annotationSessionId = -1;
  bool _refreshSentenceConfigWhenWaiting = false;
  bool _annotationWaitAfterCurrentPlayback = false;
  Duration? _sentenceResumePosition;
  Duration? _annotationResumePosition;
  int? _annotationResumePlayCount;

  /// 标识当前讲解页整句重播会话，避免把区间试听误认为整句播放。
  int? _annotationSentencePlaybackSessionId;

  /// 当前会话的偏好槽位(子阶段×轮次);🔧 面板改动按此槽位持久化。
  /// 逐句精听=`intensiveListen:firstLearn`、难句跟读=`listenAndRepeat:firstLearn`。
  String? _settingsSlot;

  SentencePracticeFlowEngine _createSentenceEngine() {
    return SentencePracticeFlowEngine(
      onStateChanged: _onSentenceFlowStateChanged,
      callbacks: SentencePracticeFlowCallbacks(
        pauseAudio: _playbackDriver.pause,
        playSentence: _playSentenceForFlow,
        resumeSentence: _resumeSentenceForFlow,
      ),
      logTag: 'IntensiveSentence',
    );
  }

  @override
  IntensiveListenState build() {
    _studyTimeService = ref.read(studyTimeServiceProvider);
    _playbackDriver = MediaSentencePlaybackDriver(
      ref.read(mediaEngineProvider.notifier),
    );
    _sentenceEngine = _createSentenceEngine();

    // 页面状态变化（自动推进、快捷键操作等）都算学习活动，空闲时长从最后一次变化起算。
    listenSelf((previous, next) => markStudyActivity());
    ref.onDispose(() {
      _sentenceEngine.dispose();
      _annotationCountdown.cancel();
      _annotationSessionId = -1;
      unawaited(_disposeStudySessionTimer());
    });
    return const IntensiveListenState();
  }

  Future<void> initialize(
    List<Sentence> sentences, {
    int startIndex = 0,
    IntensiveListenSettings settings = const IntensiveListenSettings(),
    String? settingsSlot,
    IntensiveListenPlaybackDriver? playbackDriver,
    SenseGroupRangePlayback? senseGroupRangePlayback,
    bool hasVideo = false,
    SentencePlaybackRanges playbackRanges =
        const SentencePlaybackRanges.disabled(),
  }) async {
    await _disposeStudySessionTimer();
    _playbackDriver =
        playbackDriver ??
        MediaSentencePlaybackDriver(ref.read(mediaEngineProvider.notifier));
    _senseGroupRangePlayback = senseGroupRangePlayback;
    _playbackRanges = playbackRanges;
    _settingsSlot = settingsSlot;
    _sentenceEngine.dispose();
    _sentenceEngine = _createSentenceEngine();
    _cleanupAnnotationSession();

    _sentences = sentences.map((s) => s.copyWith()).toList();
    final safeIndex = _sentences.isEmpty
        ? 0
        : startIndex.clamp(0, _sentences.length - 1);
    final preBookmarked = <int>{
      for (final (i, s) in _sentences.indexed)
        if (s.isBookmarked) i,
    };

    // [settings] 已由调用方从 intensiveListenPrefs.resolve(smartSpeed) 得出
    // (默认 + 用户记忆覆盖),这里直接 seed,不再有第二份覆盖通道。
    state = IntensiveListenState(
      currentSentenceIndex: safeIndex,
      totalSentences: _sentences.length,
      difficultSentences: preBookmarked,
      settings: settings,
      hasVideo: hasVideo,
    );
    final timer = StudySessionTimer(
      studyTimeService: _studyTimeService,
      stage: StudyStage.intensiveListen,
      activityGate: ref.read(studyActivityGateProvider),
      // 自动流程在后台（含桌面窗口失焦或被遮挡）仍会继续播放，播放期间照常计时。
      allowBackgroundPlayback: true,
      idleTimeout: const Duration(minutes: 2),
      hasOngoingActivity: _hasOngoingStudyActivity,
      isMediaPlaying: _isStudyMediaPlaying,
      logScope: 'IntensiveListenTimer',
    );
    _studySessionTimer = timer;
    timer.start();
    _prepareSentenceFlow(startIndex: safeIndex);

    // 锁屏控制：每任务绑定一次（回调为稳定的 notifier 方法），整段任务期间锁屏
    // 上一句/下一句始终可用；避免「按活跃 phase 条件 bind」在等待/切换瞬间留下
    // 空窗导致切句失灵。会话活跃度（保活 + 图标）由 setSessionActive 单独维护。
    _playbackDriver.bindLockScreen(
      onPlay: resume,
      onPause: pause,
      onNext: goToNext,
      onPrevious: goToPrevious,
    );

    AppLogger.log(
      'IntensivePlayer',
      'event=initialized itemId=${ref.read(learningSessionProvider).audioItemId} '
          'mediaType=${hasVideo ? 'video' : 'audio'} totalSentences=${_sentences.length} '
          'startIndex=$safeIndex speed=${settings.playbackSpeed} '
          'repeatCount=${settings.repeatCount} manual=${settings.isManualMode} '
          'practiceMode=${settings.practiceMode.name} '
          'blankRatio=${settings.blankRatioPercent}',
    );

    ref.read(analyticsServiceProvider).track(Events.intensiveListenStart, {
      ...ref.audioEventParams(ref.read(learningSessionProvider).audioItemId),
      EventParams.totalSentences: _sentences.length,
    });
  }

  /// 将设置中的速度同步到当前会话实际使用的播放链路。
  Future<void> applyPlaybackSpeed(double speed) {
    AppLogger.log(
      'IntensivePlayer',
      'event=speed-update speed=$speed sentenceIndex=${state.currentSentenceIndex}',
    );
    return _playbackDriver.setSpeed(speed);
  }

  Sentence? get currentSentence =>
      _sentences.isNotEmpty && state.currentSentenceIndex < _sentences.length
      ? _sentences[state.currentSentenceIndex]
      : null;

  List<Sentence> get sentences => List.unmodifiable(_sentences);

  int get currentIndex => state.currentSentenceIndex;

  Future<void> startPlaying() async {
    if (_sentences.isEmpty) {
      AppLogger.log(
        'IntensivePlayer',
        'event=start-ignored reason=no-sentences',
      );
      return;
    }
    AppLogger.log(
      'IntensivePlayer',
      'event=start-request sentenceIndex=${state.currentSentenceIndex} '
          'totalSentences=${state.totalSentences}',
    );
    await _startSentenceFlow();
  }

  Future<void> pause() async {
    AppLogger.log(
      'IntensivePlayer',
      'event=pause-request sentenceIndex=${state.currentSentenceIndex} '
          'isPlaying=${state.isPlaying} annotation=${state.annotationState != null}',
    );
    if (state.annotationState != null) {
      _annotationResumePosition = null;
      _annotationResumePlayCount = null;
      final sentence = currentSentence;
      final position = _playbackDriver.currentPosition;
      // 循环间隙无声音，不记录续播位置，续播从下一遍开头开始。
      if (state.isPlaying &&
          state.annotationState?.phase is! WaitingAnnotationInterval &&
          _isAnnotationLoopActive &&
          sentence != null &&
          _playbackRanges.contains(sentence, position)) {
        final resumeFromSentenceStart = ref
            .read(appSettingsProvider)
            .resumeFromSentenceStartEnabled;
        _annotationResumePosition = resumeFromSentenceStart
            ? sentence.startTime
            : position;
        _annotationResumePlayCount = state.currentPlayCount;
      }
      _cleanupAnnotationSession();
      _setAnnotationPhase(const WaitingAnnotationUser());
      return;
    }

    _sentenceResumePosition = null;
    final sentence = currentSentence;
    final position = _playbackDriver.currentPosition;
    AppLogger.log(
      'PlayGap',
      'event=pause-position source=intensiveListen gap=${_playbackRanges.isEnabled ? 'on' : 'off'} '
          'positionMs=${position.inMilliseconds} '
          'sentenceIndex=${sentence?.index ?? 'none'} '
          'inRange=${sentence != null && _playbackRanges.contains(sentence, position)}',
    );
    if (sentence != null && _playbackRanges.contains(sentence, position)) {
      final resumeFromSentenceStart = ref
          .read(appSettingsProvider)
          .resumeFromSentenceStartEnabled;
      _sentenceResumePosition = resumeFromSentenceStart
          ? sentence.startTime
          : position;
    }
    _sentenceEngine.enterWaitingForUser();
    state = state.copyWith(
      isPlaying: false,
      isPauseBetweenPlays: false,
      isPauseBetweenSentences: false,
      isCountdownPaused: false,
      isCountdownFastForward: false,
    );
  }

  Future<void> resume() async {
    AppLogger.log(
      'IntensivePlayer',
      'event=resume-request sentenceIndex=${state.currentSentenceIndex} '
          'annotation=${state.annotationState != null}',
    );
    if (state.annotationState != null) {
      final resumePosition = _annotationResumePosition;
      if (resumePosition == null) return;
      final resumePlayCount = _annotationResumePlayCount;
      _annotationResumePosition = null;
      _annotationResumePlayCount = null;
      await _startInlineAnnotationReplay(
        repeatCount: _annotationReplayRepeatCount,
        startAt: resumePosition,
        startingPlayCount: resumePlayCount,
      );
      return;
    }
    final resumePosition = _sentenceResumePosition;
    _sentenceResumePosition = null;
    if (resumePosition != null) {
      await _sentenceEngine.resumeCurrentSentence(resumePosition);
    } else {
      await _sentenceEngine.replayCurrentSentence();
    }
  }

  /// 当前播放模式自己的暂停位置，避免跨模式的旧检查点误导播放按钮分支。
  bool get hasPausedPlaybackPosition => state.annotationState != null
      ? _annotationResumePosition != null
      : _sentenceResumePosition != null;

  Future<void> goToNext() async => goToSentence(state.currentSentenceIndex + 1);

  /// 切换到上一句；停顿期间也按当前句索引导航，不重播当前句。
  Future<void> goToPrevious() async {
    await goToSentence(state.currentSentenceIndex - 1);
  }

  /// 跳转到指定句子（0-based）。
  ///
  /// 供进度条拖动跳转使用：越界自动 clamp，目标与当前相同时直接返回，
  /// 避免冗余的 flow 重启。
  Future<void> goToSentence(int index) async {
    if (state.totalSentences <= 0) {
      AppLogger.log(
        'IntensivePlayer',
        'event=navigate-ignored targetIndex=$index reason=no-sentences',
      );
      return;
    }
    final target = index.clamp(0, state.totalSentences - 1);
    if (target == state.currentSentenceIndex) {
      AppLogger.log(
        'IntensivePlayer',
        'event=navigate-ignored targetIndex=$target reason=already-current',
      );
      return;
    }
    AppLogger.log(
      'IntensivePlayer',
      'event=navigate-request fromIndex=${state.currentSentenceIndex} '
          'toIndex=$target totalSentences=${state.totalSentences}',
    );
    await _goToSentence(target);
  }

  void enterAnnotationMode() {
    if (state.annotationState != null) return;

    // 进入讲解页后，盲听断点不再代表讲解回放的暂停位置。
    _clearPlaybackResumePositions();
    _sentenceEngine.stopSession();
    _cleanupAnnotationSession();
    _playbackDriver.pause();

    // 「听不太懂」自动收藏受学习设置控制；关闭时只进入讲解，不改收藏状态。
    // 持久化靠对比 difficultSentences 完成，因此不加入即不写库。
    final autoSaveEnabled = ref
        .read(learningSettingsProvider)
        .autoSaveOnUnclear;
    final newDifficult = Set<int>.from(state.difficultSentences);
    final wasAlreadyDifficult = newDifficult.contains(
      state.currentSentenceIndex,
    );
    final shouldAutoSave = autoSaveEnabled && !wasAlreadyDifficult;
    if (shouldAutoSave) {
      newDifficult.add(state.currentSentenceIndex);
    }

    state = state.copyWith(
      difficultSentences: newDifficult,
      isCurrentSentenceAutoMarked: shouldAutoSave,
      isTextRevealed: false,
      playingSenseGroupIndex: null,
      playedSenseGroupIndices: const {},
    );
    _setAnnotationPhase(const InspectingAnnotation());
  }

  /// 逐句练习页用户接管流程。
  void enterWaitingForUserInSentenceFlow() {
    if (state.annotationState != null) return;
    _sentenceEngine.enterWaitingForUser(afterCurrentPrompt: true);
  }

  /// 详情模式下用户接管流程。
  void onAnnotationUserInteraction() {
    if (state.annotationState == null) return;

    if (state.playingSenseGroupIndex != null) {
      stopSenseGroupPlayback();
      _setAnnotationPhase(const WaitingAnnotationUser());
      return;
    }

    // 讲解会话正在播放句子（含主播放重听）时，只登记「播完后等待」，不改播放态；
    // 否则 isPlaying 会先被置 false，而底层句子仍在播放，按钮图标与声音不一致。
    final phase = state.annotationState!.phase;
    // 循环间隙期间 isPlaying 为 true 但没有句子在播，应走下方间隙分支取消倒计时。
    final isAnnotationSentencePlaying =
        state.isPlaying &&
        phase is! WaitingAnnotationInterval &&
        _isAnnotationLoopActive;
    if (isAnnotationSentencePlaying) {
      _annotationWaitAfterCurrentPlayback = true;
      AppLogger.log('IntensiveAnnotation', '-> WaitingForUser (after replay)');
      return;
    }
    if (phase is WaitingAnnotationInterval) {
      _annotationCountdown.cancel();
      _setAnnotationPhase(const WaitingAnnotationUser());
      return;
    }
    _setAnnotationPhase(const WaitingAnnotationUser());
  }

  /// 点击意群 badge 时调用：立即停止句子播放，让位给意群试听。
  ///
  /// 与 [onAnnotationUserInteraction] 不同，这里不能「播完后再等待」：意群区间会
  /// 抢占同一音频引擎，句子根本播不完，等待标志会残留到下一次播放。
  void interruptAnnotationForSenseGroup() {
    if (state.annotationState == null) return;

    stopSenseGroupPlayback();
    _cleanupAnnotationSession();
    _setAnnotationPhase(const WaitingAnnotationUser());
  }

  Future<void> replayInAnnotationMode() async {
    _annotationResumePosition = null;
    _annotationResumePlayCount = null;
    if (state.annotationState == null) return;
    await _startInlineAnnotationReplay(
      repeatCount: _annotationReplayRepeatCount,
    );
  }

  void toggleDifficultSentence({int? sentenceIndex}) {
    final idx = sentenceIndex ?? state.currentSentenceIndex;
    if (idx < 0 || idx >= state.totalSentences) return;
    final newSet = Set<int>.from(state.difficultSentences);
    if (newSet.contains(idx)) {
      newSet.remove(idx);
    } else {
      newSet.add(idx);
    }
    state = state.copyWith(
      difficultSentences: newSet,
      isCurrentSentenceAutoMarked: false,
    );
  }

  Future<void> playSenseGroup(
    Duration start,
    Duration end,
    int groupIndex,
  ) async {
    if (state.annotationState == null) return;
    _annotationResumePosition = null;
    _annotationResumePlayCount = null;
    _annotationSentencePlaybackSessionId = null;
    final playbackDriver = _playbackDriver;
    _annotationSessionId = playbackDriver.newSession();
    final annotationSessionId = _annotationSessionId;
    _annotationCountdown.cancel();

    final played = Set<int>.from(state.playedSenseGroupIndices)
      ..add(groupIndex);
    state = state.copyWith(
      playingSenseGroupIndex: groupIndex,
      playedSenseGroupIndices: played,
      isPlaying: true,
    );

    await playbackDriver.setSpeed(state.settings.playbackSpeed);
    await playbackDriver.playRangeOnce(start, end, annotationSessionId);
    if (!playbackDriver.isActiveSession(annotationSessionId)) return;

    state = state.copyWith(playingSenseGroupIndex: null, isPlaying: false);
  }

  /// 讲解页意群试听使用的区间播放器，由精听入口按当前媒体引擎注入。
  SenseGroupRangePlayback? get senseGroupRangePlayback =>
      _senseGroupRangePlayback;

  void stopSenseGroupPlayback() {
    if (state.playingSenseGroupIndex == null) return;
    _cleanupAnnotationSession();
    state = state.copyWith(playingSenseGroupIndex: null, isPlaying: false);
  }

  Future<void> playAllSenseGroups(List<SenseGroupTiming> timings) async {
    if (state.annotationState == null || timings.isEmpty) return;
    _annotationResumePosition = null;
    _annotationResumePlayCount = null;
    _annotationSentencePlaybackSessionId = null;
    final playbackDriver = _playbackDriver;
    _annotationSessionId = playbackDriver.newSession();
    final annotationSessionId = _annotationSessionId;
    _annotationCountdown.cancel();

    state = state.copyWith(isPlaying: true);
    await playbackDriver.setSpeed(state.settings.playbackSpeed);
    for (var i = 0; i < timings.length; i++) {
      if (!playbackDriver.isActiveSession(annotationSessionId)) return;

      final timing = timings[i];
      final played = Set<int>.from(state.playedSenseGroupIndices)..add(i);
      state = state.copyWith(
        playingSenseGroupIndex: i,
        playedSenseGroupIndices: played,
      );

      await playbackDriver.playRangeOnce(
        timing.start,
        timing.end,
        annotationSessionId,
      );
      if (!playbackDriver.isActiveSession(annotationSessionId)) return;

      if (i < timings.length - 1) {
        state = state.copyWith(playingSenseGroupIndex: null);
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }

    if (!playbackDriver.isActiveSession(annotationSessionId)) return;
    state = state.copyWith(playingSenseGroupIndex: null, isPlaying: false);
  }

  void setTextRevealed(bool revealed) {
    state = state.copyWith(isTextRevealed: revealed);
  }

  void pauseCountdown() {
    if (state.annotationState != null) {
      final phase = state.annotationState?.phase;
      if (phase is WaitingAnnotationInterval) {
        _annotationCountdown.pause();
        _setAnnotationPhase(phase.copyWith(isPaused: true));
      }
      return;
    }
    _sentenceEngine.pauseInterval();
  }

  void resumeCountdown() {
    if (state.annotationState != null) {
      final phase = state.annotationState?.phase;
      if (phase is WaitingAnnotationInterval) {
        _annotationCountdown.resume();
        _setAnnotationPhase(phase.copyWith(isPaused: false));
      }
      return;
    }
    _sentenceEngine.resumeInterval();
  }

  void toggleCountdownFastForward() {
    if (state.annotationState != null) {
      final phase = state.annotationState?.phase;
      if (phase is! WaitingAnnotationInterval) return;
      final isFF = !state.isCountdownFastForward;
      if (isFF) {
        _annotationCountdown.fastForward();
      } else {
        _annotationCountdown.setSpeed(1.0);
      }
      if (phase.isPaused) {
        _annotationCountdown.resume();
      }
      state = state.copyWith(
        isCountdownFastForward: isFF,
        isCountdownPaused: false,
      );
      return;
    }

    final isFF = !state.isCountdownFastForward;
    if (isFF) {
      _sentenceEngine.fastForwardInterval();
    } else {
      _sentenceEngine.setIntervalSpeed(1.0);
    }
    if (state.isCountdownPaused) {
      _sentenceEngine.resumeInterval();
    }
    state = state.copyWith(
      isCountdownFastForward: isFF,
      isCountdownPaused: false,
    );
  }

  /// 倒计时中点击播放，仅用于盲听。
  ///
  /// 讲解循环间隙的 isPlaying 为 true，点击会走 [pause]，不会到达这里。
  Future<void> replayDuringCountdown() async {
    if (state.annotationState != null) return;

    await _sentenceEngine.replayCurrentSentence();
  }

  /// 把 🔧 面板的改动持久化到用户偏好(与入口弹窗同一份 store)。
  ///
  /// 只把相对旧设置**真正变化**的字段写进偏好:每个面板交互只改一个字段,
  /// 故只会把该字段从「未设(用默认)」变成具体值,不冻结未碰过的智能默认。
  void _persistChangedPrefs(
    IntensiveListenSettings oldSettings,
    IntensiveListenSettings newSettings,
  ) {
    final slot = _settingsSlot;
    if (slot == null) return;
    persistIntensiveSettingsDiff(
      ref.read(intensiveListenPrefsProvider.notifier),
      slot,
      oldSettings,
      newSettings,
    );
  }

  void updateSettings(IntensiveListenSettings newSettings) {
    _persistChangedPrefs(state.settings, newSettings);
    var clampedPlayCount = state.currentPlayCount;
    if (clampedPlayCount > newSettings.repeatCount) {
      clampedPlayCount = newSettings.repeatCount;
    }

    final oldSettings = state.settings;
    state = state.copyWith(
      settings: newSettings,
      currentPlayCount: clampedPlayCount,
    );

    if (newSettings.blankRatioPercent != oldSettings.blankRatioPercent) {
      AppLogger.log(
        'IntensivePlayer',
        'event=blank-ratio-changed from=${oldSettings.blankRatioPercent} '
            'to=${newSettings.blankRatioPercent}',
      );
    }
    if (newSettings.practiceMode != oldSettings.practiceMode) {
      _handlePracticeModeChanged(from: oldSettings.practiceMode);
    }

    if (state.annotationState != null) {
      return;
    }

    if (_sentenceEngine.willEnterWaitingAfterCurrentPrompt) {
      _refreshSentenceConfigWhenWaiting = true;
      return;
    }

    if (state.sentenceFlowState?.phase is SentencePracticeWaitingForUser) {
      unawaited(_refreshSentenceFlowWaitingState());
      return;
    }

    final modeChanged = newSettings.isManualMode != oldSettings.isManualMode;
    final repeatChanged = newSettings.repeatCount != oldSettings.repeatCount;
    if (modeChanged || repeatChanged) {
      _sentenceEngine.stopSession();
      unawaited(_startSentenceFlow());
    }
  }

  /// 切换练习模式后调整当前句：正在播放时不打断，也不主动开始播放。
  void _handlePracticeModeChanged({required SentencePracticeMode from}) {
    final mode = state.settings.practiceMode;
    final phase = state.sentenceFlowState?.phase;
    final wasInAnnotation = state.annotationState != null;
    AppLogger.log(
      'IntensivePlayer',
      'event=practice-mode-changed from=${from.name} to=${mode.name} '
          'sentenceIndex=${state.currentSentenceIndex} '
          'annotation=$wasInAnnotation phase=${phase.runtimeType}',
    );
    // 偷看状态不能带入新模式，否则切回盲听时字幕直接可见。
    state = state.copyWith(isTextRevealed: false);

    if (wasInAnnotation) {
      // 讲解页没有作答区，回到当前句的练习界面才能看到所选模式。
      _clearPlaybackResumePositions();
      _cleanupAnnotationSession();
      state = state.copyWith(
        currentPlayCount: 1,
        annotationState: null,
        isAnnotationMode: false,
        playingSenseGroupIndex: null,
        playedSenseGroupIndices: const {},
      );
      unawaited(_startSentenceFlow(autoplay: false));
      return;
    }
    // 句间倒计时结束会切到下一句，听写需要留在当前句。
    if (mode.isDictation &&
        phase is SentencePracticeWaitingInterval &&
        phase.isBetweenSentences) {
      _sentenceEngine.enterWaitingForUser();
    }
  }

  void stopPlayback() {
    AppLogger.log(
      'IntensivePlayer',
      'event=stop sentenceIndex=${state.currentSentenceIndex} '
          'isStepFinished=${state.stepFinished}',
    );
    _clearPlaybackResumePositions();
    _sentenceEngine.stopSession();
    _cleanupAnnotationSession();
    state = state.copyWith(
      isPlaying: false,
      isPauseBetweenPlays: false,
      isPauseBetweenSentences: false,
      isAnnotationMode: false,
      isCountdownPaused: false,
      isCountdownFastForward: false,
      stepFinished: false,
      sentenceFlowState: null,
      annotationState: null,
      playingSenseGroupIndex: null,
      playedSenseGroupIndices: const {},
    );
  }

  Future<void> resetToStart() async {
    _clearPlaybackResumePositions();
    _sentenceEngine.stopSession();
    _cleanupAnnotationSession();
    state = state.copyWith(
      currentSentenceIndex: 0,
      currentPlayCount: 1,
      isPlaying: false,
      isPauseBetweenPlays: false,
      isPauseBetweenSentences: false,
      isAnnotationMode: false,
      isTextRevealed: false,
      isCurrentSentenceAutoMarked: false,
      isCountdownPaused: false,
      isCountdownFastForward: false,
      stepFinished: false,
      sentenceFlowState: null,
      annotationState: null,
      playingSenseGroupIndex: null,
      playedSenseGroupIndices: const {},
    );
    await _startSentenceFlow();
  }

  /// 标记逐句精听页面仍有用户活动，使页面级学习计时器恢复计时。
  void markStudyActivity() => _studySessionTimer?.markActivity();

  /// 暂停完成弹窗期间的页面学习计时。
  void pauseStudySession() => _studySessionTimer?.pause();

  /// 恢复完成弹窗关闭或重新练习后的页面学习计时。
  void resumeStudySession() => _studySessionTimer?.resume();

  /// 媒体是否实际在播放；后台只在播放期间累计学习时长。
  bool _isStudyMediaPlaying() => ref.mounted && state.isPlaying;

  /// 页面是否仍在自动播放或句间倒计时；自动流程不需要手势，空闲判断不能截断它。
  bool _hasOngoingStudyActivity() {
    if (!ref.mounted) return false;
    final current = state;
    return current.isPlaying ||
        ((current.isPauseBetweenPlays || current.isPauseBetweenSentences) &&
            !current.isCountdownPaused);
  }

  /// 逐句精听页面累计的有效学习时长，供退出埋点复用。
  Duration get elapsed => _studySessionTimer?.elapsed ?? Duration.zero;

  /// 结束逐句精听页面会话并刷写最终统计；重复调用共享同一次收尾操作。
  Future<void> disposePlayer() {
    final inFlight = _disposePlayerInFlight;
    if (inFlight != null) return inFlight;

    late final Future<void> tracked;
    tracked = _disposePlayerInternal().whenComplete(() {
      if (identical(_disposePlayerInFlight, tracked)) {
        _disposePlayerInFlight = null;
      }
    });
    _disposePlayerInFlight = tracked;
    return tracked;
  }

  Future<void> _disposePlayerInternal() async {
    AppLogger.log(
      'IntensivePlayer',
      'disposePlayer: begin sentences=${_sentences.length} '
          'annotationSessionId=$_annotationSessionId',
    );
    try {
      await _playbackDriver.invalidateSession();
    } catch (error, stackTrace) {
      AppLogger.log(
        'StudyExit',
        'intensive playback invalidation failed error=$error\n$stackTrace',
      );
    }
    _playbackDriver.unbindLockScreen();
    _sentenceEngine.stopSession();
    _cleanupAnnotationSession();

    final timer = _studySessionTimer;
    _studySessionTimer = null;
    try {
      await timer?.dispose();
    } catch (error, stackTrace) {
      // 统计刷写失败不能阻断播放器、媒体链路和页面状态的清理。
      AppLogger.log(
        'StudyExit',
        'intensive timer flush failed error=$error\n$stackTrace',
      );
    }

    _sentences = [];
    state = const IntensiveListenState();
    AppLogger.log('IntensivePlayer', 'disposePlayer: complete');
  }

  Future<void> _disposeStudySessionTimer() async {
    final timer = _studySessionTimer;
    _studySessionTimer = null;
    if (timer == null) return;
    try {
      await timer.dispose();
    } catch (error, stackTrace) {
      AppLogger.log(
        'StudyExit',
        'intensive timer reset flush failed error=$error\n$stackTrace',
      );
    }
  }

  /// 仅在句子真实播放完成后记录输入时长、词数和词形。
  void _recordCompletedSentencePlayback(Sentence sentence) {
    _studyTimeService.submitSentencePlayback(
      duration: sentence.duration,
      text: sentence.text,
      stage: StudyStage.intensiveListen,
    );
  }

  void _prepareSentenceFlow({int? startIndex}) {
    _sentenceEngine.prepare(
      sentences: _sentences,
      startIndex: startIndex ?? state.currentSentenceIndex,
      config: SentencePracticeFlowConfig(
        getRepeatCount: (_) => state.settings.repeatCount,
        getRepeatIntervalDuration: (sentence) =>
            calculatePauseDuration(sentence.duration, state.settings),
        getSentenceIntervalDuration: (sentence) =>
            calculatePauseDuration(sentence.duration, state.settings),
        waitsForUserToAdvance: () => state.settings.waitsForUserToAdvance,
      ),
    );
  }

  Future<void> _startSentenceFlow({bool autoplay = true}) async {
    if (_sentences.isEmpty) return;
    _prepareSentenceFlow();
    if (autoplay) {
      await _sentenceEngine.startPlaying();
      return;
    }
    await _sentenceEngine.restartCurrentSentence(autoplay: false);
  }

  Future<void> _refreshSentenceFlowWaitingState() async {
    if (_sentences.isEmpty) return;
    _prepareSentenceFlow(startIndex: state.currentSentenceIndex);
    await _sentenceEngine.restartCurrentSentence(autoplay: false);
  }

  void _onSentenceFlowStateChanged(SentencePracticeFlowState flowState) {
    final phase = flowState.phase;
    final interval = phase is SentencePracticeWaitingInterval ? phase : null;
    final previousFlow = state.sentenceFlowState;
    final previousPhase = previousFlow?.phase;
    final sentenceChanged =
        flowState.sentenceIndex != state.currentSentenceIndex;

    if (phase is SentencePracticeWaitingInterval &&
        (previousPhase is! SentencePracticeWaitingInterval ||
            previousFlow?.sentenceIndex != flowState.sentenceIndex ||
            previousFlow?.repeatIndex != flowState.repeatIndex ||
            previousPhase.isPaused != phase.isPaused ||
            previousPhase.isBetweenSentences != phase.isBetweenSentences)) {
      AppLogger.log(
        'IntensivePlayer',
        'event=wait-start sentenceIndex=${flowState.sentenceIndex} '
            'repeatIndex=${flowState.repeatIndex} '
            'kind=${phase.isBetweenSentences ? 'sentence' : 'repeat'} '
            'durationMs=${phase.total.inMilliseconds} paused=${phase.isPaused}',
      );
    } else if (phase is SentencePracticeWaitingForUser &&
        previousPhase is! SentencePracticeWaitingForUser) {
      AppLogger.log(
        'IntensivePlayer',
        'event=wait-user sentenceIndex=${flowState.sentenceIndex} '
            'reason=${phase.reason}',
      );
    } else if (phase is SentencePracticeSessionCompleted &&
        previousPhase is! SentencePracticeSessionCompleted) {
      AppLogger.log(
        'IntensivePlayer',
        'event=completed totalSentences=${state.totalSentences} '
            'difficultCount=${state.difficultSentences.length}',
      );
    }

    state = state.copyWith(
      sentenceFlowState: flowState,
      currentSentenceIndex: flowState.sentenceIndex,
      currentPlayCount: flowState.repeatIndex + 1,
      isPlaying: phase is SentencePracticePlayingPrompt,
      isPauseBetweenPlays: interval != null,
      isPauseBetweenSentences: interval?.isBetweenSentences ?? false,
      pauseDuration: interval?.total ?? Duration.zero,
      pauseRemaining: interval?.remaining ?? Duration.zero,
      isCountdownPaused: interval?.isPaused ?? false,
      isCountdownFastForward: interval == null
          ? false
          : state.isCountdownFastForward,
      isAnnotationMode: false,
      annotationState: null,
      isTextRevealed: sentenceChanged ? false : state.isTextRevealed,
      stepFinished: phase is SentencePracticeSessionCompleted,
      playingSenseGroupIndex: null,
      playedSenseGroupIndices: const {},
    );

    // 会话活跃度：播放中或停顿倒计时即活跃 → 保活（iOS 静音轨）+ 锁屏图标显示「播放中」；
    // 等待用户/完成时不活跃 → 停保活、图标转暂停。回调槽已在 initialize 绑定一次，此处不再动。
    final active =
        phase is SentencePracticePlayingPrompt ||
        phase is SentencePracticeWaitingInterval;
    _playbackDriver.setSessionActive(active);

    // 句间停顿倒计时期间冻结锁屏进度条：保活会话仍活跃（图标显示播放中），但音频不
    // 前进，进度条应停在句尾而非按 playbackRate 继续外推（见 §7.16，与全文盲听同源）。
    // 实际播放（SentencePracticePlayingPrompt）时解冻，进度随播放前进。
    _playbackDriver.setProgressFrozen(interval != null);

    if (phase is SentencePracticeWaitingForUser &&
        _refreshSentenceConfigWhenWaiting) {
      _refreshSentenceConfigWhenWaiting = false;
      unawaited(_refreshSentenceFlowWaitingState());
      return;
    }

    if (phase is SentencePracticeSessionCompleted) {
      ref.read(analyticsServiceProvider).track(Events.intensiveListenComplete, {
        ...ref.audioEventParams(ref.read(learningSessionProvider).audioItemId),
        EventParams.totalSentences: state.totalSentences,
        EventParams.difficultCount: state.difficultSentences.length,
      });
    }
  }

  Future<SentencePlaybackResult> _playSentenceForFlow(
    Sentence sentence,
    int flowToken,
  ) async {
    if (sentence.duration <= Duration.zero) {
      AppLogger.log(
        'IntensivePlayer',
        'event=sentence-rejected flowToken=$flowToken '
            'sentenceIndex=${sentence.index} reason=invalid-duration',
      );
      return SentencePlaybackResult.failed;
    }
    _persistCurrentSentenceIndexAsync();
    final playbackDriver = _playbackDriver;
    final playbackSessionId = playbackDriver.newSession();
    await playbackDriver.setSpeed(state.settings.playbackSpeed);
    AppLogger.log(
      'IntensivePlayer',
      'event=sentence-flow-binding '
          'itemId=${ref.read(learningSessionProvider).audioItemId} '
          'flowToken=$flowToken playbackSessionId=$playbackSessionId '
          'sentenceIndex=${sentence.index}',
    );
    final result = await playbackDriver.playSentence(
      sentence,
      playbackSessionId,
    );
    if (result == SentencePlaybackResult.completed) {
      _recordCompletedSentencePlayback(sentence);
    }
    return result;
  }

  Future<SentencePlaybackResult> _resumeSentenceForFlow(
    Sentence sentence,
    int flowToken,
    Duration startAt,
  ) async {
    if (sentence.duration <= Duration.zero) {
      return SentencePlaybackResult.failed;
    }
    final playbackDriver = _playbackDriver;
    final sessionId = playbackDriver.newSession();
    await playbackDriver.setSpeed(state.settings.playbackSpeed);
    final result = await playbackDriver.playSentence(
      sentence,
      sessionId,
      startAt: startAt,
    );
    if (result == SentencePlaybackResult.completed) {
      _recordCompletedSentencePlayback(sentence);
    }
    return result;
  }

  Future<void> _goToSentence(int sentenceIndex) async {
    _clearPlaybackResumePositions();
    _sentenceEngine.stopSession();
    _cleanupAnnotationSession();

    state = state.copyWith(
      currentSentenceIndex: sentenceIndex,
      currentPlayCount: 1,
      isTextRevealed: false,
      isPauseBetweenPlays: false,
      isPauseBetweenSentences: false,
      isAnnotationMode: false,
      isCurrentSentenceAutoMarked: false,
      isCountdownPaused: false,
      isCountdownFastForward: false,
      sentenceFlowState: null,
      annotationState: null,
      playingSenseGroupIndex: null,
      playedSenseGroupIndices: const {},
      stepFinished: false,
    );

    await _startSentenceFlow();
  }

  /// 讲解页按指定次数播放当前句，播完后停留在讲解页等待用户操作。
  Future<void> _startInlineAnnotationReplay({
    required int repeatCount,
    Duration? startAt,
    int? startingPlayCount,
  }) async {
    final sentence = currentSentence;
    if (sentence == null || sentence.duration <= Duration.zero) return;

    stopSenseGroupPlayback();
    _cleanupAnnotationSession();
    _annotationWaitAfterCurrentPlayback = false;
    final playbackDriver = _playbackDriver;
    _annotationSessionId = playbackDriver.newSession();
    final annotationSessionId = _annotationSessionId;
    _annotationSentencePlaybackSessionId = annotationSessionId;
    // 设置速度是异步的，播放态须先于它置位，否则快速连续点击时第二次点击会被当作“播放”而重新开始。
    state = state.copyWith(isPlaying: true);

    try {
      await playbackDriver.setSpeed(state.settings.playbackSpeed);
      var playCount = startingPlayCount ?? 1;
      var firstPlayback = true;
      while (repeatCount == 0 || playCount <= repeatCount) {
        if (_annotationSessionId != annotationSessionId ||
            !playbackDriver.isActiveSession(annotationSessionId)) {
          _clearPlayingIfCurrentAnnotationSession(annotationSessionId);
          return;
        }

        state = state.copyWith(currentPlayCount: playCount);
        _setAnnotationPhase(const InspectingAnnotation());
        state = state.copyWith(isPlaying: true);
        final result = await playbackDriver.playSentence(
          sentence,
          annotationSessionId,
          startAt: firstPlayback ? startAt : null,
        );
        firstPlayback = false;

        // 暂停会立即放弃当前讲解会话。即使底层播放器的取消回调晚到，
        // 旧重播也不能进入倒计时或覆盖等待用户的状态。
        if (result != SentencePlaybackResult.completed ||
            _annotationSessionId != annotationSessionId ||
            !playbackDriver.isActiveSession(annotationSessionId)) {
          _clearPlayingIfCurrentAnnotationSession(annotationSessionId);
          return;
        }

        _recordCompletedSentencePlayback(sentence);
        if (_annotationWaitAfterCurrentPlayback) {
          _annotationWaitAfterCurrentPlayback = false;
          _setAnnotationPhase(const WaitingAnnotationUser());
          return;
        }
        if (repeatCount == 0 || playCount < repeatCount) {
          final pauseDuration = calculatePauseDuration(
            sentence.duration,
            state.settings,
          );
          _setAnnotationPhase(
            WaitingAnnotationInterval(
              remaining: pauseDuration,
              total: pauseDuration,
            ),
          );
          await _annotationCountdown.start(pauseDuration);
          if (_annotationSessionId != annotationSessionId ||
              !playbackDriver.isActiveSession(annotationSessionId) ||
              state.annotationState?.phase is! WaitingAnnotationInterval) {
            return;
          }
        }
        playCount += 1;
      }

      if (_annotationSessionId != annotationSessionId ||
          !playbackDriver.isActiveSession(annotationSessionId)) {
        return;
      }
      _setAnnotationPhase(const InspectingAnnotation());
    } finally {
      if (_annotationSentencePlaybackSessionId == annotationSessionId) {
        _annotationSentencePlaybackSessionId = null;
      }
    }
  }

  /// 返回讲解页播放按钮应使用的循环次数；关闭时固定为一遍。
  int get _annotationReplayRepeatCount =>
      state.settings.annotationReplayUsesRepeatCount
      ? state.settings.repeatCount
      : 1;

  void _persistCurrentSentenceIndexAsync() {
    final session = ref.read(learningSessionProvider);
    final itemId = session.audioItemId;
    if (itemId == null || session.savedScopeFullTextCount != null) return;

    unawaited(
      ref
          .read(learningProgressProvider.notifier)
          .saveIntensiveListenSentenceIndex(
            itemId,
            state.currentSentenceIndex,
            isFreePlay: session.isFreePlay,
          ),
    );
  }

  void _cleanupAnnotationSession() {
    _annotationCountdown.cancel();
    _annotationSessionId = -1;
    _annotationSentencePlaybackSessionId = null;
    _annotationWaitAfterCurrentPlayback = false;
    _playbackDriver.pause();
  }

  void _clearPlaybackResumePositions() {
    _sentenceResumePosition = null;
    _annotationResumePosition = null;
    _annotationResumePlayCount = null;
  }

  /// 仅允许当前讲解播放会话清除播放态。
  ///
  /// 用户在详情重播期间再次点击播放时，旧 session 会异步返回。
  /// 旧 session 已失效并不代表新 session 已停止，因此不能覆盖新会话的
  /// [IntensiveListenState.isPlaying]。
  void _clearPlayingIfCurrentAnnotationSession(int annotationSessionId) {
    if (_annotationSessionId != annotationSessionId) return;
    state = state.copyWith(isPlaying: false);
  }

  /// 讲解循环协程仍在运行（含遍与遍之间的间隙）。
  bool get _isAnnotationLoopActive =>
      _annotationSentencePlaybackSessionId != null &&
      _annotationSentencePlaybackSessionId == _annotationSessionId;

  void _setAnnotationPhase(IntensiveAnnotationPhase phase) {
    final waitingInterval = phase is WaitingAnnotationInterval ? phase : null;
    final isSenseGroupPlaying = state.playingSenseGroupIndex != null;
    // 循环未结束时，间隙仍视为播放中，图标才能对应「暂停循环」。
    final isLoopIntervalActive =
        waitingInterval != null && _isAnnotationLoopActive;

    state = state.copyWith(
      annotationState: IntensiveAnnotationState(phase: phase),
      isAnnotationMode: true,
      isPlaying: isSenseGroupPlaying || isLoopIntervalActive,
      isPauseBetweenPlays: waitingInterval != null,
      isPauseBetweenSentences: waitingInterval != null,
      pauseDuration: waitingInterval?.total ?? Duration.zero,
      pauseRemaining: waitingInterval?.remaining ?? Duration.zero,
      isCountdownPaused: waitingInterval?.isPaused ?? false,
      isCountdownFastForward: waitingInterval == null
          ? false
          : state.isCountdownFastForward,
      sentenceFlowState: null,
      stepFinished: false,
    );
  }
}
