/// 学习会话层 Provider
///
/// 管理学习模式状态（盲听、精听、复述、难句补练），音视频统一由 MediaEngine 播放。
/// 负责进入/退出学习模式，以及媒体会话的加载与释放。
library;

import 'dart:async';
import 'dart:math' show min;

import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../analytics/analytics_providers.dart';
import '../../analytics/audio_event_params.dart';
import '../../analytics/models/event_names.dart';
import '../../database/enums.dart';
import '../../models/blind_listen_settings.dart';
import '../../models/difficult_practice_settings.dart';
import '../../models/intensive_listen_settings.dart';
import '../../models/learning_progress.dart';
import '../../models/audio_item.dart';
import '../../models/media_load_result.dart';
import '../../models/retell_settings.dart';
import '../../models/sentence.dart';
import '../../database/providers.dart';
import '../daily_study_time_provider.dart';
import '../../utils/breakpoint_validity.dart';
import '../../services/learned_vocabulary_tracker.dart';
import '../learned_vocabulary_tracker_provider.dart';
import '../study_stats_provider.dart';
import '../study_duration_provider.dart';
import '../../services/app_logger.dart';
import '../learning_progress_provider.dart';
import '../retell_prefs_provider.dart';
import '../../models/stage_settings_overrides.dart';
import '../../utils/playback_speed_default.dart';
import '../speech/speech_recording_controller.dart';
import '../retell_recording_controller_provider.dart';
import '../listening_practice/bookmark_manager.dart';
import '../media_engine/media_engine_provider.dart';
import '../media_engine/media_sense_group_range_playback.dart';
import 'blind_listen_player_provider.dart';
import 'paragraph_playback_driver.dart';
import 'intensive_listen_player_provider.dart';
import 'intensive_listen_playback_driver.dart';
import 'retell_player_provider.dart';
import 'review_difficult_practice_provider.dart';
import '../settings_provider.dart';
import '../sentence_playback_ranges_resolver.dart';

part 'learning_session_provider.g.dart';

/// 学习模式类型
enum LearningMode {
  /// 全文盲听
  blindListen,

  /// 逐句精听
  intensiveListen,

  /// 段落复述
  retell,

  /// 复习难句补练
  reviewDifficultPractice,
}

/// 学习会话状态
class LearningSessionState {
  /// 当前学习模式（null = 自由收听）
  final LearningMode? learningMode;

  /// 本遍盲听是否已播放完成
  final bool blindListenCompleted;

  /// 当前盲听遍数（从 1 开始，表示正在听第几遍）
  final int blindListenPassCount;

  /// 当前学习的音频 ID
  final String? audioItemId;

  /// 是否为自由练习模式（已完成步骤的单独练习，不计入遍数、不弹完成对话框）
  final bool isFreePlay;

  /// 目标盲听遍数（暂时硬编码，后续由 AI 决定）
  final int targetBlindListenPasses;

  /// 自由练习时用户点击的目标大阶段（用于"补做跳过的复述"语义）。
  ///
  /// 仅 [isFreePlay] == true 且从过去阶段的复述卡片进入时设置。
  /// 自由练习完成时若该 (stage, subStage) 还未在 completedKeys 内，则写入
  /// stage_completions（[LearningProgressNotifier.recordCompletionIfNew]）
  /// 让 UI 把"跳过"卡切到 ✅。
  final LearningStage? catchUpStage;

  /// 自由练习时用户点击的目标子步骤（与 [catchUpStage] 配套）。
  final SubStageType? catchUpSubStage;

  /// 逐句精听「仅收藏」范围下的全文句子总数；null 表示练习全文。
  ///
  /// 仅收藏时不读写句子断点（下标与全文不一致），难度仍按全文句数计算。
  final int? savedScopeFullTextCount;

  const LearningSessionState({
    this.learningMode,
    this.blindListenCompleted = false,
    this.blindListenPassCount = 0,
    this.audioItemId,
    this.isFreePlay = false,
    this.targetBlindListenPasses = 1,
    this.catchUpStage,
    this.catchUpSubStage,
    this.savedScopeFullTextCount,
  });

  /// 是否处于学习模式中
  bool get isInLearningMode => learningMode != null;

  /// 是否还有剩余遍数未完成
  ///
  /// `blindListenPassCount` 表示"正在听第几遍"，完成后才 +1，
  /// 所以用 `<` 比较：正在听的这一遍还没达到目标时返回 true。
  bool get hasRemainingPasses => blindListenPassCount < targetBlindListenPasses;

  LearningSessionState copyWith({
    LearningMode? learningMode,
    bool? blindListenCompleted,
    int? blindListenPassCount,
    String? audioItemId,
    bool? isFreePlay,
    int? targetBlindListenPasses,
    LearningStage? catchUpStage,
    SubStageType? catchUpSubStage,
    int? savedScopeFullTextCount,
    bool clearSavedScope = false,
    bool clearLearningMode = false,
    bool clearAudioItemId = false,
    bool clearCatchUp = false,
  }) {
    return LearningSessionState(
      learningMode: clearLearningMode
          ? null
          : (learningMode ?? this.learningMode),
      blindListenCompleted: blindListenCompleted ?? this.blindListenCompleted,
      blindListenPassCount: blindListenPassCount ?? this.blindListenPassCount,
      audioItemId: clearAudioItemId ? null : (audioItemId ?? this.audioItemId),
      isFreePlay: isFreePlay ?? this.isFreePlay,
      targetBlindListenPasses:
          targetBlindListenPasses ?? this.targetBlindListenPasses,
      catchUpStage: clearCatchUp ? null : (catchUpStage ?? this.catchUpStage),
      catchUpSubStage: clearCatchUp
          ? null
          : (catchUpSubStage ?? this.catchUpSubStage),
      savedScopeFullTextCount: clearSavedScope
          ? null
          : (savedScopeFullTextCount ?? this.savedScopeFullTextCount),
    );
  }
}

/// 学习会话 Provider
///
/// 作为播放器之上的学习流程控制层：进入时加载媒体并初始化对应任务的播放器，
/// 退出时释放播放器与媒体会话。
@Riverpod(keepAlive: true)
class LearningSession extends _$LearningSession {
  /// 盲听进入流程 generation；取消、重试或退出会使旧结果失效。
  int _blindListenEntryGeneration = 0;

  /// 视频精听进入流程 generation；退出或重试会使旧异步结果失效。
  int _intensiveListenEntryGeneration = 0;

  /// 复述媒体进入流程 generation；取消、重试或退出会使旧异步结果失效。
  int _retellEntryGeneration = 0;

  /// 难句补练进入流程 generation；音视频共用同一媒体会话入口。
  int _reviewDifficultEntryGeneration = 0;

  @override
  LearningSessionState build() {
    return const LearningSessionState();
  }

  /// 上报 session_start 事件
  void _trackSessionStart() {
    final analytics = ref.read(analyticsServiceProvider);
    analytics.track(Events.learningStart, {
      ...ref.audioEventParams(state.audioItemId),
      if (state.learningMode != null)
        EventParams.stage: state.learningMode!.name,
      EventParams.isFreePractice: state.isFreePlay ? 1 : 0,
    });
  }

  /// 上报 session_end 事件
  void _trackSessionEnd({int? durationMs}) {
    final analytics = ref.read(analyticsServiceProvider);
    analytics.track(Events.learningEnd, {
      ...ref.audioEventParams(state.audioItemId),
      if (state.learningMode != null)
        EventParams.stage: state.learningMode!.name,
      EventParams.durationMs: durationMs ?? 0,
      EventParams.isFreePractice: state.isFreePlay ? 1 : 0,
    });
  }

  /// 测试环境可能未注入数据库，此时跳过词形统计即可。
  LearnedVocabularyTracker? _readLearnedVocabularyTracker() {
    try {
      return ref.read(learnedVocabularyTrackerProvider);
    } on Exception catch (e) {
      AppLogger.log('Session', '⚠ vocabTracker 不可用（测试环境？）: $e');
      return null;
    }
  }

  /// 尽量在退出时落掉待写入的词形统计。
  Future<void> _flushLearnedVocabulary() async {
    final tracker = _readLearnedVocabularyTracker();
    if (tracker == null) return;
    await tracker.flush();
  }

  /// 设置自由练习"补做"目标 (stage, subStage)。
  ///
  /// 自由练习完成时，若该 (stage, subStage) 之前被跳过，则写入 stage_completions
  /// 并回收跳过状态（见 [LearningProgressNotifier.recordCompletionIfNew]）。
  /// 复述走 [enterRetellMode] 的 catchUp 参数；其余任务（盲听/精听/跟读/难句补练）
  /// 由各自由练习入口在进入后调用本方法显式设置，传 null 清除。
  void setCatchUp(LearningStage? stage, SubStageType? subStage) {
    state = state.copyWith(
      catchUpStage: stage,
      catchUpSubStage: subStage,
      clearCatchUp: stage == null,
    );
  }

  /// 若当前会话设置了自由练习"补做"目标，则将其记为完成。
  ///
  /// 幂等：已完成则 no-op；之前被跳过则回收为完成（清除跳过标记）。
  /// 由各自由练习播放器在完成退出时调用。
  Future<void> recordCatchUpCompletionIfAny(String audioItemId) async {
    final stage = state.catchUpStage;
    final subStage = state.catchUpSubStage;
    if (stage == null || subStage == null) return;
    await ref
        .read(learningProgressProvider.notifier)
        .recordCompletionIfNew(audioItemId, stage, subStage);
  }

  /// 进入音频或视频盲听，共用 MediaEngine 媒体加载与段落播放链路。
  ///
  /// 页面通过 [MediaLearningStartup] 管理加载状态；此处负责媒体会话所有权、
  /// 断点与收藏快照，以及盲听播放器初始化。
  Future<MediaLoadResult> enterBlindListenMode(
    AudioItem mediaItem, {
    required List<List<Sentence>> paragraphs,
    BlindListenSettings settings = const BlindListenSettings(),
    LearningStage? stage,
    bool isFreePlay = false,
  }) async {
    final generation = ++_blindListenEntryGeneration;
    bool isCurrentGeneration() => generation == _blindListenEntryGeneration;
    final mediaEngine = ref.read(mediaEngineProvider.notifier);
    final mediaType = mediaItem.isVideo ? 'video' : 'audio';
    AppLogger.log(
      'BlindListen',
      'event=entry-start generation=$generation itemId=${mediaItem.id} '
          'mediaType=$mediaType source=${isFreePlay ? 'free-practice' : 'planned'} '
          'paragraphCount=${paragraphs.length} speed=${settings.playbackSpeed}',
    );

    final progress = await ref
        .read(learningProgressProvider.notifier)
        .getLatestOrEnsureProgress(mediaItem.id);
    if (!isCurrentGeneration()) return MediaLoadResult.cancelled;
    final bookmarkedIndices = await BookmarkManager.loadBookmarks(
      mediaItem.id,
      dao: ref.read(bookmarkDaoProvider),
    );
    if (!isCurrentGeneration()) return MediaLoadResult.cancelled;
    final sessionParagraphs = BookmarkManager.createParagraphBookmarkSnapshot(
      paragraphs,
      bookmarkedIndices,
    );

    // MediaEngine 是跨学习入口共享的。每次进入先取得独立会话所有权，旧请求
    // 迟到时只能释放仍归自己所有的链路，不能关闭后一次进入已加载的媒体。
    final mediaSessionId = mediaEngine.newSession();
    bool ownsMediaSession() => mediaEngine.isActiveSession(mediaSessionId);
    Duration? duration;
    try {
      duration = await mediaEngine.loadMedia(mediaItem, settings.playbackSpeed);
    } catch (error, stackTrace) {
      AppLogger.log(
        'BlindListen',
        'event=entry-failed generation=$generation stage=media-load '
            'itemId=${mediaItem.id} error=$error\n$stackTrace',
      );
      await _cleanupBlindListenEntry(
        mediaEngine: mediaEngine,
        generation: generation,
        itemId: mediaItem.id,
        stage: 'media-load',
        releaseMediaSession: ownsMediaSession(),
      );
      return MediaLoadResult.failure;
    }
    if (!isCurrentGeneration() || !ownsMediaSession()) {
      if (ownsMediaSession()) {
        await _releaseMediaSessionSafely(
          mediaEngine,
          scope: 'BlindListen',
          reason: 'stale-entry-after-media-load',
          itemId: mediaItem.id,
          generation: generation,
        );
      }
      return MediaLoadResult.cancelled;
    }
    if (duration == null) {
      AppLogger.log(
        'BlindListen',
        'event=entry-failed generation=$generation stage=media-load '
            'itemId=${mediaItem.id} error='
            '${mediaEngine.state.errorMessage ?? 'duration-unavailable'}',
      );
      await _cleanupBlindListenEntry(
        mediaEngine: mediaEngine,
        generation: generation,
        itemId: mediaItem.id,
        stage: 'media-load',
        releaseMediaSession: ownsMediaSession(),
      );
      return MediaLoadResult.failure;
    }
    try {
      await mediaEngine.setSubtitleTrackData(null);
    } catch (error, stackTrace) {
      AppLogger.log(
        'BlindListen',
        'event=entry-failed generation=$generation stage=subtitle-setup '
            'itemId=${mediaItem.id} error=$error\n$stackTrace',
      );
      await _cleanupBlindListenEntry(
        mediaEngine: mediaEngine,
        generation: generation,
        itemId: mediaItem.id,
        stage: 'subtitle-setup',
        releaseMediaSession: ownsMediaSession(),
      );
      return MediaLoadResult.failure;
    }
    if (!isCurrentGeneration() || !ownsMediaSession()) {
      if (ownsMediaSession()) {
        await _releaseMediaSessionSafely(
          mediaEngine,
          scope: 'BlindListen',
          reason: 'stale-entry-after-subtitle-setup',
          itemId: mediaItem.id,
          generation: generation,
        );
      }
      return MediaLoadResult.cancelled;
    }

    int? startSentenceIndex;
    if (isFreePlay && isBreakpointValid(progress.freePlayBreakpointSavedAt)) {
      startSentenceIndex = progress.freePlayBlindListenSentenceIndex;
    } else if (!isFreePlay &&
        isBreakpointValid(progress.newLearningBreakpointSavedAt)) {
      startSentenceIndex = progress.blindListenSentenceIndex;
    }
    var startParagraphIndex = 0;
    var startSentenceLocalIndex = 0;
    if (startSentenceIndex != null) {
      for (
        var paragraphIndex = 0;
        paragraphIndex < sessionParagraphs.length;
        paragraphIndex++
      ) {
        final localIndex = sessionParagraphs[paragraphIndex].indexWhere(
          (sentence) => sentence.index == startSentenceIndex,
        );
        if (localIndex >= 0) {
          startParagraphIndex = paragraphIndex;
          startSentenceLocalIndex = localIndex;
          break;
        }
      }
    }

    state = state.copyWith(
      learningMode: LearningMode.blindListen,
      blindListenCompleted: false,
      blindListenPassCount: progress.blindListenPassCount + 1,
      audioItemId: mediaItem.id,
      isFreePlay: isFreePlay,
    );

    try {
      await ref
          .read(blindListenPlayerProvider.notifier)
          .initializeParagraphs(
            sessionParagraphs,
            settings,
            playbackRanges: resolveSentencePlaybackRanges(
              settings: ref.read(appSettingsProvider),
              mediaType: mediaItem.mediaType,
              itemId: mediaItem.id,
              sentences: sessionParagraphs
                  .expand((paragraph) => paragraph)
                  .toList(),
              source: 'blindListen',
            ),
            startParagraphIndex: startParagraphIndex,
            startSentenceLocalIndex: startSentenceLocalIndex,
            settingsSlot: stageSlotKey(StageSettingsSlots.blindListen, stage),
            playbackDriver: MediaParagraphPlaybackDriver(mediaEngine),
          );
    } catch (error, stackTrace) {
      AppLogger.log(
        'BlindListen',
        'event=entry-failed generation=$generation stage=player-initialize '
            'itemId=${mediaItem.id} error=$error\n$stackTrace',
      );
      if (isCurrentGeneration() &&
          ownsMediaSession() &&
          state.learningMode == LearningMode.blindListen &&
          state.audioItemId == mediaItem.id) {
        await exitLearningMode();
      } else {
        await _cleanupBlindListenEntry(
          mediaEngine: mediaEngine,
          generation: generation,
          itemId: mediaItem.id,
          stage: 'player-initialize',
          releaseMediaSession: ownsMediaSession(),
        );
      }
      return MediaLoadResult.failure;
    }

    if (!isCurrentGeneration() || !ownsMediaSession()) {
      if (ownsMediaSession() &&
          state.learningMode == LearningMode.blindListen &&
          state.audioItemId == mediaItem.id) {
        await exitLearningMode();
      } else if (ownsMediaSession()) {
        await _releaseMediaSessionSafely(
          mediaEngine,
          scope: 'BlindListen',
          reason: 'stale-entry-after-player-initialize',
          itemId: mediaItem.id,
          generation: generation,
        );
      }
      return MediaLoadResult.cancelled;
    }
    _trackSessionStart();
    AppLogger.log(
      'BlindListen',
      'event=entry-ready generation=$generation itemId=${mediaItem.id} '
          'mediaType=$mediaType source=${isFreePlay ? 'free-practice' : 'planned'} '
          'mediaSessionId=$mediaSessionId paragraphCount=${sessionParagraphs.length} '
          'sentenceCount=${sessionParagraphs.fold<int>(0, (count, p) => count + p.length)} '
          'startParagraph=$startParagraphIndex startSentence=$startSentenceLocalIndex',
    );
    return MediaLoadResult.ready;
  }

  /// 盲听准备失败时释放仍归本次流程所有的媒体会话。
  Future<void> _cleanupBlindListenEntry({
    required MediaEngine mediaEngine,
    required int generation,
    required String itemId,
    required String stage,
    required bool releaseMediaSession,
  }) async {
    if (!releaseMediaSession) return;
    await _releaseMediaSessionSafely(
      mediaEngine,
      scope: 'BlindListen',
      reason: 'entry-failed-$stage',
      itemId: itemId,
      generation: generation,
    );
  }

  /// 媒体释放失败时记录错误并继续执行所属学习会话的其他清理步骤。
  Future<void> _releaseMediaSessionSafely(
    MediaEngine mediaEngine, {
    required String scope,
    required String reason,
    required String itemId,
    required int? generation,
  }) async {
    try {
      await mediaEngine.releaseFromScreen();
    } catch (error, stackTrace) {
      AppLogger.log(
        scope,
        'event=media-release-failed generation=$generation itemId=$itemId '
        'reason=$reason error=$error\n$stackTrace',
      );
    }
  }

  /// 取消盲听媒体加载，或退出已建立的盲听媒体会话。
  Future<void> cancelBlindListenEntry() async {
    _blindListenEntryGeneration += 1;
    if (state.learningMode == LearningMode.blindListen) {
      await exitLearningMode();
    }
  }

  /// 再听一遍：重置到第一段，递增遍数
  Future<void> replayBlindListen() async {
    state = state.copyWith(
      blindListenCompleted: false,
      blindListenPassCount: state.blindListenPassCount + 1,
    );

    final blindPlayer = ref.read(blindListenPlayerProvider.notifier);
    await blindPlayer.restart();
  }

  /// 进入音频或视频逐句精听模式。
  ///
  /// 两种材料共用 MediaEngine；页面管理加载反馈，代际与媒体 session 同时
  /// 校验，避免取消或较早的加载结果影响后续精听会话。
  Future<MediaLoadResult> enterIntensiveListenMode(
    AudioItem mediaItem,
    List<Sentence> sentences, {
    bool isFreePlay = false,
    IntensiveListenSettings settings = const IntensiveListenSettings(),
    String? settingsSlot,
    IntensiveListenScope scope = IntensiveListenScope.fullText,
  }) async {
    final generation = ++_intensiveListenEntryGeneration;
    bool isCurrentGeneration() => generation == _intensiveListenEntryGeneration;
    final mediaType = mediaItem.isVideo ? 'video' : 'audio';
    AppLogger.log(
      'IntensiveListen',
      'event=entry-start generation=$generation itemId=${mediaItem.id} '
          'mediaType=$mediaType source=${isFreePlay ? 'free-practice' : 'planned'} '
          'sentenceCount=${sentences.length} speed=${settings.playbackSpeed} '
          'scope=${scope.name}',
    );

    final progressNotifier = ref.read(learningProgressProvider.notifier);
    final progress = await progressNotifier.getLatestOrEnsureProgress(
      mediaItem.id,
    );
    if (!isCurrentGeneration()) {
      AppLogger.log(
        'IntensiveListen',
        'event=entry-cancelled generation=$generation stage=progress '
            'currentGeneration=$_intensiveListenEntryGeneration',
      );
      return MediaLoadResult.cancelled;
    }
    final bookmarkedIndices = await BookmarkManager.loadBookmarks(
      mediaItem.id,
      dao: ref.read(bookmarkDaoProvider),
    );
    if (!isCurrentGeneration()) {
      AppLogger.log(
        'IntensiveListen',
        'event=entry-cancelled generation=$generation stage=bookmarks '
            'currentGeneration=$_intensiveListenEntryGeneration',
      );
      return MediaLoadResult.cancelled;
    }
    final savedOnly = scope == IntensiveListenScope.savedOnly;
    final snapshot = BookmarkManager.createSentenceBookmarkSnapshot(
      sentences,
      bookmarkedIndices,
    );
    final sessionSentences = savedOnly
        ? snapshot.where((sentence) => sentence.isBookmarked).toList()
        : snapshot;

    var startIndex = 0;
    if (!savedOnly) {
      if (isFreePlay && isBreakpointValid(progress.freePlayBreakpointSavedAt)) {
        startIndex = progress.freePlayIntensiveListenSentenceIndex ?? 0;
      } else if (!isFreePlay &&
          isBreakpointValid(progress.newLearningBreakpointSavedAt)) {
        startIndex = progress.intensiveListenSentenceIndex ?? 0;
      }
    }
    AppLogger.log(
      'IntensiveListen',
      'event=breakpoint-selected itemId=${mediaItem.id} source='
          '${isFreePlay ? 'free-practice' : 'planned'} startIndex=$startIndex '
          'bookmarkCount=${bookmarkedIndices.length}',
    );

    final mediaEngine = ref.read(mediaEngineProvider.notifier);
    final mediaSessionId = mediaEngine.newSession();
    bool ownsMediaSession() => mediaEngine.isActiveSession(mediaSessionId);
    final mediaLoadTimer = Stopwatch()..start();
    AppLogger.log(
      'IntensiveListen',
      'event=media-load-start generation=$generation itemId=${mediaItem.id} '
          'mediaType=$mediaType mediaSessionId=$mediaSessionId',
    );
    final duration = await mediaEngine.loadMedia(
      mediaItem,
      settings.playbackSpeed,
    );
    if (!isCurrentGeneration() || !ownsMediaSession()) {
      final ownsSession = ownsMediaSession();
      AppLogger.log(
        'IntensiveListen',
        'event=entry-cancelled generation=$generation stage=media-load '
            'reason=${isCurrentGeneration() ? 'media-session-replaced' : 'superseded'} '
            'mediaSessionId=$mediaSessionId ownsSession=$ownsSession '
            'elapsedMs=${mediaLoadTimer.elapsedMilliseconds}',
      );
      if (ownsSession) await mediaEngine.releaseFromScreen();
      return MediaLoadResult.cancelled;
    }
    if (duration == null) {
      final error = mediaEngine.state.errorMessage ?? 'duration-unavailable';
      AppLogger.log(
        'IntensiveListen',
        'event=entry-failed generation=$generation stage=media-load '
            'itemId=${mediaItem.id} mediaType=$mediaType '
            'mediaSessionId=$mediaSessionId elapsedMs='
            '${mediaLoadTimer.elapsedMilliseconds} error=$error',
      );
      await mediaEngine.releaseFromScreen();
      return MediaLoadResult.failure;
    }

    // 学习页视频字幕默认关闭；视频画面宿主在用户点 CC 后再按需读取 SRT。
    await mediaEngine.setSubtitleTrackData(null);
    if (!isCurrentGeneration() || !ownsMediaSession()) {
      final ownsSession = ownsMediaSession();
      AppLogger.log(
        'IntensiveListen',
        'event=entry-cancelled generation=$generation stage=subtitle-setup '
            'reason=${isCurrentGeneration() ? 'media-session-replaced' : 'superseded'} '
            'mediaSessionId=$mediaSessionId ownsSession=$ownsSession',
      );
      if (ownsSession) await mediaEngine.releaseFromScreen();
      return MediaLoadResult.cancelled;
    }

    state = state.copyWith(
      learningMode: LearningMode.intensiveListen,
      audioItemId: mediaItem.id,
      isFreePlay: isFreePlay,
      savedScopeFullTextCount: savedOnly ? sentences.length : null,
      clearSavedScope: !savedOnly,
    );

    final playbackRanges = resolveSentencePlaybackRanges(
      settings: ref.read(appSettingsProvider),
      mediaType: mediaItem.mediaType,
      itemId: mediaItem.id,
      sentences: sentences,
      source: 'intensiveListen',
    );
    final intensivePlayer = ref.read(intensiveListenPlayerProvider.notifier);
    await intensivePlayer.initialize(
      sessionSentences,
      startIndex: startIndex,
      settings: settings,
      settingsSlot: settingsSlot,
      playbackDriver: MediaSentencePlaybackDriver(
        mediaEngine,
        ranges: playbackRanges,
      ),
      playbackRanges: playbackRanges,
      senseGroupRangePlayback: MediaSenseGroupRangePlayback(
        engine: mediaEngine,
        playbackSpeed: () =>
            ref.read(intensiveListenPlayerProvider).settings.playbackSpeed,
      ),
      hasVideo: mediaItem.isVideo,
    );
    if (!isCurrentGeneration()) {
      AppLogger.log(
        'IntensiveListen',
        'event=entry-cancelled generation=$generation stage=player-initialize '
            'itemId=${mediaItem.id} currentGeneration=$_intensiveListenEntryGeneration '
            'ownsMediaSession=${ownsMediaSession()}',
      );
      if (ownsMediaSession() &&
          state.learningMode == LearningMode.intensiveListen &&
          state.audioItemId == mediaItem.id) {
        await exitLearningMode();
      }
      return MediaLoadResult.cancelled;
    }

    _trackSessionStart();
    AppLogger.log(
      'IntensiveListen',
      'event=entry-ready generation=$generation itemId=${mediaItem.id} '
          'mediaType=$mediaType source=${isFreePlay ? 'free-practice' : 'planned'} '
          'mediaSessionId=$mediaSessionId requestedStartIndex=$startIndex '
          'resolvedStartIndex=${intensivePlayer.currentIndex} '
          'sentenceCount=${sentences.length} durationMs=${duration.inMilliseconds} '
          'loadElapsedMs=${mediaLoadTimer.elapsedMilliseconds}',
    );
    AppLogger.log(
      'Session',
      '🎧 enterIntensiveListenMode: targetId=${mediaItem.id}, '
          'video=${mediaItem.isVideo} sentences=${sentences.length}',
    );
    return MediaLoadResult.ready;
  }

  /// 取消当前精听进入流程。
  ///
  /// 加载尚未完成时只使 generation 失效，由原协程在下一异步边界释放媒体；若
  /// 会话已完成写入，则复用正常退出路径立即释放播放器和学习状态。
  Future<void> cancelIntensiveListenEntry() async {
    _intensiveListenEntryGeneration += 1;
    AppLogger.log(
      'IntensiveListen',
      'event=cancel-request generation=$_intensiveListenEntryGeneration '
          'mode=${state.learningMode} '
          'itemId=${state.audioItemId}',
    );
    if (state.learningMode == LearningMode.intensiveListen) {
      await exitLearningMode();
    }
  }

  /// 进入音频或视频段落复述，共用 MediaEngine 媒体会话与段落播放器。
  ///
  /// 媒体加载完成后才提交学习状态；取消、重试或其他媒体会话接管时，
  /// 旧请求只释放自己仍持有的媒体会话。
  Future<MediaLoadResult> enterRetellMode(
    AudioItem mediaItem,
    List<List<Sentence>> paragraphs, {
    bool isFreePlay = false,
    LearningStage? catchUpStage,
    SubStageType? catchUpSubStage,
  }) async {
    final generation = ++_retellEntryGeneration;
    bool isCurrentGeneration() => generation == _retellEntryGeneration;
    final mediaEngine = ref.read(mediaEngineProvider.notifier);
    var mediaSessionId = 0;
    var hasMediaSession = false;
    bool ownsMediaSession() =>
        hasMediaSession && mediaEngine.isActiveSession(mediaSessionId);

    Future<void> releaseOwnedMediaSession(String reason) async {
      if (!ownsMediaSession()) return;
      await _releaseMediaSessionSafely(
        mediaEngine,
        scope: 'Retell',
        reason: reason,
        itemId: mediaItem.id,
        generation: generation,
      );
    }

    AppLogger.log(
      'Retell',
      'event=entry-start generation=$generation itemId=${mediaItem.id} '
          'mediaType=${mediaItem.isVideo ? 'video' : 'audio'} '
          'source=${isFreePlay ? 'free-practice' : 'planned'} '
          'paragraphCount=${paragraphs.length}',
    );

    try {
      final progress = await ref
          .read(learningProgressProvider.notifier)
          .getLatestOrEnsureProgress(mediaItem.id);
      if (!isCurrentGeneration()) return MediaLoadResult.cancelled;
      final bookmarkedIndices = await BookmarkManager.loadBookmarks(
        mediaItem.id,
        dao: ref.read(bookmarkDaoProvider),
      );
      if (!isCurrentGeneration()) return MediaLoadResult.cancelled;
      final sessionParagraphs = BookmarkManager.createParagraphBookmarkSnapshot(
        paragraphs,
        bookmarkedIndices,
      );
      final effectiveStage = catchUpStage ?? progress.currentStage;
      final resolvedSettings = _resolveRetellSettings(progress, effectiveStage);

      mediaSessionId = mediaEngine.newSession();
      hasMediaSession = true;
      final duration = await mediaEngine.loadMedia(
        mediaItem,
        resolvedSettings.settings.playbackSpeed,
        // 音频复述保留无系统媒体控制的现状；视频复述沿用既有媒体会话行为。
        publishToSystemMediaSession: mediaItem.isVideo,
      );
      if (!isCurrentGeneration() || !ownsMediaSession()) {
        await releaseOwnedMediaSession('stale-entry-after-media-load');
        return MediaLoadResult.cancelled;
      }
      if (duration == null) {
        AppLogger.log(
          'Retell',
          'event=entry-failed generation=$generation stage=media-load '
              'itemId=${mediaItem.id} '
              'error=${mediaEngine.state.errorMessage ?? 'duration-unavailable'}',
        );
        await releaseOwnedMediaSession('entry-failed-media-load');
        return MediaLoadResult.failure;
      }

      await mediaEngine.setSubtitleTrackData(null);
      if (!isCurrentGeneration() || !ownsMediaSession()) {
        await releaseOwnedMediaSession('stale-entry-after-subtitle-setup');
        return MediaLoadResult.cancelled;
      }

      state = state.copyWith(
        learningMode: LearningMode.retell,
        blindListenCompleted: false,
        audioItemId: mediaItem.id,
        isFreePlay: isFreePlay,
        catchUpStage: catchUpStage,
        catchUpSubStage: catchUpSubStage,
        clearCatchUp: catchUpStage == null,
      );

      final retellSentences = sessionParagraphs
          .expand((paragraph) => paragraph)
          .toList();
      _logEnterMode(
        'enterRetellMode',
        mediaItem.id,
        sentenceCount: retellSentences.length,
        firstSentenceText: retellSentences.isNotEmpty
            ? retellSentences.first.text
            : null,
      );
      await ref
          .read(retellPlayerProvider.notifier)
          .initialize(
            sessionParagraphs,
            startSentenceIndex: _retellStartSentenceIndex(progress, isFreePlay),
            playbackRanges: resolveSentencePlaybackRanges(
              settings: ref.read(appSettingsProvider),
              mediaType: mediaItem.mediaType,
              itemId: mediaItem.id,
              sentences: sessionParagraphs
                  .expand((paragraph) => paragraph)
                  .toList(),
              source: 'retell',
            ),
            settings: resolvedSettings.settings,
            settingsSlot: resolvedSettings.slot,
            playbackDriver: MediaParagraphPlaybackDriver(mediaEngine),
          );
      if (!isCurrentGeneration() || !ownsMediaSession()) {
        if (ownsMediaSession() &&
            state.learningMode == LearningMode.retell &&
            state.audioItemId == mediaItem.id) {
          await exitLearningMode();
        } else {
          await releaseOwnedMediaSession('stale-entry-after-player-initialize');
        }
        return MediaLoadResult.cancelled;
      }

      _trackSessionStart();
      AppLogger.log(
        'Retell',
        'event=entry-ready generation=$generation itemId=${mediaItem.id} '
            'mediaType=${mediaItem.isVideo ? 'video' : 'audio'} '
            'source=${isFreePlay ? 'free-practice' : 'planned'} '
            'mediaSessionId=$mediaSessionId '
            'paragraphCount=${sessionParagraphs.length} '
            'sentenceCount=${retellSentences.length}',
      );
      return MediaLoadResult.ready;
    } catch (error, stackTrace) {
      AppLogger.log(
        'Retell',
        'event=entry-failed generation=$generation itemId=${mediaItem.id} '
            'error=$error\n$stackTrace',
      );
      final ownsSession = ownsMediaSession();
      final isActiveRetellSession =
          state.learningMode == LearningMode.retell &&
          state.audioItemId == mediaItem.id;
      if (isCurrentGeneration() && ownsSession && isActiveRetellSession) {
        await exitLearningMode();
      } else {
        await releaseOwnedMediaSession('entry-failed');
      }
      return MediaLoadResult.failure;
    }
  }

  /// 取消尚未完成的复述媒体加载，或退出已建立的复述会话。
  Future<void> cancelRetellEntry() async {
    _retellEntryGeneration += 1;
    if (state.learningMode == LearningMode.retell) {
      await exitLearningMode();
    }
  }

  int? _retellStartSentenceIndex(LearningProgress progress, bool isFreePlay) {
    if (isFreePlay && isBreakpointValid(progress.freePlayBreakpointSavedAt)) {
      return progress.freePlayRetellSentenceIndex;
    }
    if (!isFreePlay &&
        isBreakpointValid(progress.newLearningBreakpointSavedAt)) {
      return progress.retellSentenceIndex;
    }
    return null;
  }

  ({String slot, RetellSettings settings}) _resolveRetellSettings(
    LearningProgress progress,
    LearningStage effectiveStage,
  ) {
    final slot = stageSlotKey(StageSettingsSlots.retell, effectiveStage);
    final settings = ref
        .read(retellPrefsProvider.notifier)
        .resolve(
          slot,
          smartSpeed: defaultPlaybackSpeedFor(
            progress.difficulty,
            effectiveStage,
          ),
          smartRatio: KeywordRatio.forDifficultyAndStage(
            progress.difficulty,
            effectiveStage,
          ),
        );
    return (slot: slot, settings: settings);
  }

  /// 通过共享 MediaEngine 进入音频或视频难句补练。
  Future<MediaLoadResult> enterReviewDifficultPracticeMode(
    AudioItem mediaItem,
    List<Sentence> allSentences, {
    bool isFreePlay = false,
    DifficultPracticeSettings settings = const DifficultPracticeSettings(),
    LearningStage? stage,
  }) async {
    final generation = ++_reviewDifficultEntryGeneration;
    bool isCurrentGeneration() => generation == _reviewDifficultEntryGeneration;
    final audioItemId = mediaItem.id;
    MediaEngine? mediaEngine;
    var mediaLoadStarted = false;
    try {
      final bookmarkDao = ref.read(bookmarkDaoProvider);
      final bookmarkedIndices = await bookmarkDao.getBookmarkedIndices(
        audioItemId,
      );
      if (!isCurrentGeneration()) return MediaLoadResult.cancelled;
      final difficultSentences = allSentences
          .where((sentence) => bookmarkedIndices.contains(sentence.index))
          .map((sentence) => sentence.copyWith(isBookmarked: true))
          .toList();
      final progress = await ref
          .read(learningProgressProvider.notifier)
          .getLatestOrEnsureProgress(audioItemId);
      if (!isCurrentGeneration()) return MediaLoadResult.cancelled;

      var startIndex = 0;
      if (isFreePlay && isBreakpointValid(progress.freePlayBreakpointSavedAt)) {
        startIndex = progress.freePlayDifficultPracticeSentenceIndex ?? 0;
      } else if (!isFreePlay &&
          isBreakpointValid(progress.newLearningBreakpointSavedAt)) {
        startIndex = progress.difficultPracticeSentenceIndex ?? 0;
      }

      final activeMediaEngine = ref.read(mediaEngineProvider.notifier);
      mediaEngine = activeMediaEngine;
      mediaLoadStarted = true;
      final duration = await activeMediaEngine.loadMedia(
        mediaItem,
        settings.playbackSpeed,
      );
      if (!isCurrentGeneration()) {
        await _releaseMediaSessionSafely(
          activeMediaEngine,
          scope: 'Session',
          reason: 'stale-review-difficult-entry',
          itemId: audioItemId,
          generation: generation,
        );
        return MediaLoadResult.cancelled;
      }
      if (duration == null) {
        AppLogger.log(
          'Session',
          'event=review-difficult-load-failed itemId=$audioItemId',
        );
        await _releaseMediaSessionSafely(
          activeMediaEngine,
          scope: 'Session',
          reason: 'review-difficult-load-failure',
          itemId: audioItemId,
          generation: generation,
        );
        return MediaLoadResult.failure;
      }

      await activeMediaEngine.setSubtitleTrackData(null);
      if (!isCurrentGeneration()) {
        await _releaseMediaSessionSafely(
          activeMediaEngine,
          scope: 'Session',
          reason: 'cancelled-review-difficult-entry',
          itemId: audioItemId,
          generation: generation,
        );
        return MediaLoadResult.cancelled;
      }

      state = state.copyWith(
        learningMode: LearningMode.reviewDifficultPractice,
        blindListenCompleted: false,
        audioItemId: audioItemId,
        isFreePlay: isFreePlay,
      );
      final playbackRanges = resolveSentencePlaybackRanges(
        settings: ref.read(appSettingsProvider),
        mediaType: mediaItem.mediaType,
        itemId: mediaItem.id,
        sentences: allSentences,
        source: 'reviewDifficult',
      );
      final player = ref.read(reviewDifficultPracticeProvider.notifier);
      await player.initialize(
        difficultSentences,
        playbackRanges: playbackRanges,
        startIndex: startIndex,
        settings: settings,
        settingsSlot: stageSlotKey(
          StageSettingsSlots.reviewDifficultPractice,
          stage,
        ),
        playbackDriver: MediaSentencePlaybackDriver(
          activeMediaEngine,
          ranges: playbackRanges,
        ),
        senseGroupRangePlayback: MediaSenseGroupRangePlayback(
          engine: activeMediaEngine,
          playbackSpeed: () =>
              ref.read(reviewDifficultPracticeProvider).settings.playbackSpeed,
        ),
        hasVideo: mediaItem.isVideo,
      );
      if (!isCurrentGeneration()) {
        if (state.learningMode == LearningMode.reviewDifficultPractice &&
            state.audioItemId == audioItemId) {
          await exitLearningMode();
        }
        return MediaLoadResult.cancelled;
      }

      _logEnterMode(
        'enterReviewDifficultPracticeMode',
        audioItemId,
        sentenceCount: difficultSentences.length,
        firstSentenceText: difficultSentences.isNotEmpty
            ? difficultSentences.first.text
            : null,
      );
      _trackSessionStart();
      AppLogger.log(
        'Session',
        'review difficult media ready itemId=$audioItemId '
            'sentences=${difficultSentences.length} '
            'hasVideo=${mediaItem.isVideo}',
      );
      return MediaLoadResult.ready;
    } catch (error, stackTrace) {
      AppLogger.log(
        'Session',
        'review difficult media entry failed itemId=$audioItemId '
            'generation=$generation error=$error\n$stackTrace',
      );
      if (isCurrentGeneration()) {
        if (state.learningMode == LearningMode.reviewDifficultPractice &&
            state.audioItemId == audioItemId) {
          await exitLearningMode();
        } else if (mediaLoadStarted && mediaEngine != null) {
          await _releaseMediaSessionSafely(
            mediaEngine,
            scope: 'Session',
            reason: 'review-difficult-entry-error',
            itemId: audioItemId,
            generation: generation,
          );
        }
      }
      rethrow;
    }
  }

  /// 取消难句补练进入；迟到的媒体结果由 generation guard 丢弃。
  Future<void> cancelReviewDifficultPracticeEntry() async {
    _reviewDifficultEntryGeneration += 1;
    AppLogger.log('Session', 'event=review_difficult_startup_cancelled');
    if (state.learningMode == LearningMode.reviewDifficultPractice) {
      await exitLearningMode();
    }
  }

  /// 退出学习模式
  ///
  /// 停止播放、释放任务播放器与媒体会话，并刷新学习统计。没有进行中的会话时不做处理。
  Future<void> exitLearningMode() async {
    final mode = state.learningMode;
    if (mode == null) return;
    final itemId = state.audioItemId;
    final intensivePlayer = mode == LearningMode.intensiveListen
        ? ref.read(intensiveListenPlayerProvider.notifier)
        : null;
    final blindPlayer = mode == LearningMode.blindListen
        ? ref.read(blindListenPlayerProvider.notifier)
        : null;
    final retellPlayer = mode == LearningMode.retell
        ? ref.read(retellPlayerProvider.notifier)
        : null;
    final difficultPracticePlayer = mode == LearningMode.reviewDifficultPractice
        ? ref.read(reviewDifficultPracticeProvider.notifier)
        : null;
    _trackSessionEnd(
      durationMs:
          intensivePlayer?.elapsed.inMilliseconds ??
          blindPlayer?.elapsed.inMilliseconds ??
          retellPlayer?.elapsed.inMilliseconds ??
          difficultPracticePlayer?.elapsed.inMilliseconds,
    );
    AppLogger.log(
      'Session',
      'exitLearningMode: begin mode=$mode '
          'itemId=${state.audioItemId}',
    );
    if (mode == LearningMode.intensiveListen) {
      AppLogger.log(
        'IntensiveListen',
        'event=exit-start itemId=$itemId '
            'mediaType=${intensivePlayer?.state.hasVideo == true ? 'video' : 'audio'} '
            'elapsedMs=${intensivePlayer?.elapsed.inMilliseconds ?? 0}',
      );
    }

    if (mode == LearningMode.retell) {
      _retellEntryGeneration += 1;
    }
    if (mode == LearningMode.blindListen) {
      _blindListenEntryGeneration += 1;
    }
    if (mode == LearningMode.reviewDifficultPractice) {
      _reviewDifficultEntryGeneration += 1;
    }
    if (mode == LearningMode.blindListen) {
      await blindPlayer?.disposePlayer();
    } else if (mode == LearningMode.intensiveListen) {
      // 释放精听播放器资源
      await intensivePlayer?.disposePlayer();
    } else if (mode == LearningMode.retell) {
      // 释放复述播放器资源
      await retellPlayer?.disposePlayer();
    } else if (mode == LearningMode.reviewDifficultPractice) {
      // 释放难句补练播放器资源
      await difficultPracticePlayer?.disposePlayer();
    }

    // 录音控制器属于录音任务本身，音频和视频退出都必须先完整复位。
    if (mode == LearningMode.retell) {
      await ref.read(retellRecordingControllerProvider.notifier).fullReset();
    }
    if (mode == LearningMode.reviewDifficultPractice) {
      await ref.read(speechRecordingControllerProvider.notifier).fullReset();
    }

    AppLogger.log(
      'Session',
      'exitLearningMode: releasing media chain mode=$mode',
    );
    try {
      await _releaseMediaSessionSafely(
        ref.read(mediaEngineProvider.notifier),
        scope: 'Session',
        reason: 'exit-$mode',
        itemId: itemId ?? 'unknown',
        generation: null,
      );
      try {
        await _flushLearnedVocabulary();
      } catch (error, stackTrace) {
        AppLogger.log(
          'Session',
          'event=learned-vocabulary-flush-failed mode=$mode '
              'itemId=${itemId ?? 'unknown'} error=$error\n$stackTrace',
        );
      }
      ref.read(dailyStudyTimeProvider.notifier).refresh();
      ref.invalidate(studyDurationRecordsProvider);
      ref.read(studyStatsProvider.notifier).refresh();
    } finally {
      state = const LearningSessionState();
    }
    if (mode == LearningMode.intensiveListen) {
      AppLogger.log(
        'IntensiveListen',
        'event=exit-complete itemId=${itemId ?? 'unknown'} '
            'mediaChainReleased=true',
      );
    }
    AppLogger.log('Session', 'exitLearningMode: complete mode=$mode');
  }

  /// 记录进入学习模式时的材料与字幕诊断信息。
  void _logEnterMode(
    String mode,
    String audioItemId, {
    required int sentenceCount,
    String? firstSentenceText,
  }) {
    final preview = firstSentenceText == null
        ? 'empty'
        : firstSentenceText.substring(0, min(40, firstSentenceText.length));
    AppLogger.log(
      'Session',
      '🎬 $mode: targetId=$audioItemId, sentences=$sentenceCount, '
          'first="$preview"',
    );
  }
}
