/// 跟读录音控制器 provider。
///
/// 独立于复述的 [RetellRecordingController]，专为跟读/难句补练/收藏复习设计。
/// 使用 [RecordingService] 管理录音生命周期，录音结束后自动释放麦克风。
/// 评估仅用覆盖率（[SpeechTranscriptMatcher]），不使用 embedding 相似度。
///
/// 状态机：idle → awaitingSpeech → speaking → [processing →] idle。
/// 有 ASR 时经过 processing（评估转录），无 ASR 时直接 speaking → idle（仅存录音）。
///
/// 自动模式录音流程：
/// 1. startRecording → awaitingSpeech，启动 60s 等待开口计时器
/// 2. 检测到语音 → speaking，取消等待计时器，启动最大录音时长计时器
/// 3. 双通道检测结束：
///    - 通道 1：声学静音（silenceDuration）+ [SpeechPracticeCompletionHeuristic]
///    - 通道 2：转录停滞（liveTranscript 停止更新）
///    - 兜底：绝对静音超时（5s）
///    - 兜底：最大录音时长
/// 4. 自动停止 → processing → 评估 → idle
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/providers/auth_providers.dart';
import '../../features/subscription/models/ai_quota_rejection.dart';
import '../../features/subscription/models/premium_feature.dart';
import '../../features/subscription/providers/ai_quota_limit_provider.dart';
import '../../features/subscription/providers/subscription_controller.dart';
import '../../features/subscription/providers/subscription_identity.dart';
import '../../features/subscription/state/entitlement_state.dart';

import '../../models/speech_practice_models.dart';
import '../../services/app_logger.dart';
import '../../services/recording_service.dart';
import '../../services/speech_completion_detector.dart';
import '../../services/speech_practice_matcher.dart';
import '../../services/speech_practice_platform.dart';
import '../learning_settings_provider.dart';
import '../../services/listen_repeat_rating_transcriber.dart';
import '../../services/listen_repeat_transcription_client.dart';
import '../../services/realtime_asr_client.dart';
import '../../services/speech_vad_pipeline.dart';

/// 等待开口最大时长
const _awaitingSpeechTimeout = Duration(seconds: 60);

/// 默认静音兜底阈值（无转录时）
const _defaultSilenceThreshold = Duration(seconds: 5);

/// 默认最大录音时长
const _defaultMaxRecordingDuration = Duration(seconds: 30);

/// 手动模式录音兜底上限（startRecording 时立即启动，检测到语音后按句长/段长重算）
const _manualModeInitialMax = Duration(seconds: 300);

/// 手动模式倍率（检测到语音后：max(300s, 5 × 自动模式时长)）
const _manualModeMultiplier = 5;

/// 跟读回合阶段
enum SpeechRecordingPhase { idle, awaitingSpeech, speaking, processing }

/// 跟读回合状态
class SpeechRecordingState {
  final SpeechRecordingPhase phase;
  final String? promptId;
  final String? referenceText;

  /// 当前录音评估结果
  final SpeechPracticeAttempt? currentAttempt;

  /// 实时转录
  final String? liveTranscript;

  /// 是否检测到语音
  final bool hasDetectedSpeech;

  /// 当前静音时长
  final Duration silenceDuration;

  /// 权限状态
  final SpeechPracticePermissionState permissions;

  const SpeechRecordingState({
    this.phase = SpeechRecordingPhase.idle,
    this.promptId,
    this.referenceText,
    this.currentAttempt,
    this.liveTranscript,
    this.hasDetectedSpeech = false,
    this.silenceDuration = Duration.zero,
    this.permissions = const SpeechPracticePermissionState(),
  });

  bool get isActive => phase != SpeechRecordingPhase.idle;

  /// 是否正在录制指定 promptId
  bool isRecordingPrompt(String id) =>
      promptId == id &&
      (phase == SpeechRecordingPhase.awaitingSpeech ||
          phase == SpeechRecordingPhase.speaking);

  SpeechRecordingState copyWith({
    SpeechRecordingPhase? phase,
    String? promptId,
    bool clearPromptId = false,
    String? referenceText,
    bool clearReferenceText = false,
    SpeechPracticeAttempt? currentAttempt,
    bool clearCurrentAttempt = false,
    String? liveTranscript,
    bool clearLiveTranscript = false,
    bool? hasDetectedSpeech,
    Duration? silenceDuration,
    SpeechPracticePermissionState? permissions,
  }) {
    return SpeechRecordingState(
      phase: phase ?? this.phase,
      promptId: clearPromptId ? null : (promptId ?? this.promptId),
      referenceText: clearReferenceText
          ? null
          : (referenceText ?? this.referenceText),
      currentAttempt: clearCurrentAttempt
          ? null
          : (currentAttempt ?? this.currentAttempt),
      liveTranscript: clearLiveTranscript
          ? null
          : (liveTranscript ?? this.liveTranscript),
      hasDetectedSpeech: hasDetectedSpeech ?? this.hasDetectedSpeech,
      silenceDuration: silenceDuration ?? this.silenceDuration,
      permissions: permissions ?? this.permissions,
    );
  }
}

/// 句子级静音检测启发式。
///
/// 根据实时转录与参考句的匹配程度，计算所需静音等待时长。
class SpeechPracticeCompletionHeuristic {
  const SpeechPracticeCompletionHeuristic();

  /// 根据实时转录与参考句的匹配程度，计算所需静音等待时长。
  ///
  /// 委托给 [speech_completion_detector.dart] 中的独立检测器：
  /// A. [detectTailMatch] — 连续尾部匹配 + 唯一 → 1s
  /// B. [detectOverallMatchRate] — 全句匹配率 → 1-3s
  /// C. [detectTailHitCount] — 末尾 5 词命中数 → 1-5s
  ///
  /// 三条规则取最小值，无规则触发时返回兜底阈值。
  Duration computeSilenceThreshold({
    required String referenceText,
    required String partialTranscript,
    Duration? voicedDuration,
    Duration? referenceDuration,
  }) {
    return computeSilenceThresholdDetailed(
      referenceText: referenceText,
      partialTranscript: partialTranscript,
      voicedDuration: voicedDuration,
      referenceDuration: referenceDuration,
    ).threshold!;
  }

  /// 与 [computeSilenceThreshold] 逻辑一致，额外返回触发原因（用于调试日志）。
  ///
  /// 四条规则取最小值：
  /// D. [detectRemainingByPosition] — 剩余词数估算阈值
  /// A. [detectTailMatch] — 连续尾部匹配 + 唯一 → 1s
  /// B. [detectOverallMatchRate] — 全句匹配率 → 1-3s
  /// C. [detectTailHitCount] — 末尾 5 词命中数 → 1-5s
  ///
  /// 无规则触发时，兜底阈值根据有声时长比例动态计算（需传入
  /// [voicedDuration] 和 [referenceDuration]），否则固定 5s。
  DetectionResult computeSilenceThresholdDetailed({
    required String referenceText,
    required String partialTranscript,
    Duration? voicedDuration,
    Duration? referenceDuration,
  }) {
    final ctx = buildMatchContext(
      referenceText: referenceText,
      partialTranscript: partialTranscript,
    );

    // 计算动态兜底阈值
    final fallback = (voicedDuration != null && referenceDuration != null)
        ? computeDynamicFallback(
            voicedDuration: voicedDuration,
            referenceDuration: referenceDuration,
            matchRate: ctx.matchRate,
          )
        : _defaultSilenceThreshold;

    if (!ctx.hasMatch) {
      return DetectionResult(
        threshold: fallback,
        description: '无匹配, 兜底${fallback.inSeconds}s',
      );
    }

    return combineDetections(
      [
        detectRemainingByPosition(ctx), // D
        detectTailMatch(ctx), // A
        detectOverallMatchRate(ctx), // B
        detectTailHitCount(ctx), // C
      ],
      ctx,
      fallback: fallback,
    );
  }
}

final speechPracticeCompletionHeuristicProvider =
    Provider<SpeechPracticeCompletionHeuristic>((ref) {
      return const SpeechPracticeCompletionHeuristic();
    });

// ============================================================
// SpeechRecordingController — 跟读专用录音控制器
// ============================================================

/// 跟读录音控制器 provider
final speechRecordingControllerProvider =
    NotifierProvider<SpeechRecordingController, SpeechRecordingState>(
      SpeechRecordingController.new,
    );

/// 跟读录音控制器。
///
/// 使用 [RecordingService] 管理录音，[SpeechTranscriptMatcher] 做评估。
/// 录音结束后自动释放麦克风，无需调用方管理引擎生命周期。
///
/// 与 [RetellRecordingController] 的区别：
/// - 状态机含 awaitingSpeech / speaking 两个子阶段
/// - 静音检测用 [SpeechPracticeCompletionHeuristic]（句子级启发式）
/// - 评估仅用覆盖率，不使用 embedding 相似度
class SpeechRecordingController extends Notifier<SpeechRecordingState> {
  // ── 服务 ──
  RecordingService? _recordingService;
  void Function(Duration duration)? _recordingCompletionHandler;
  StreamSubscription<SpeechPracticeEvent>? _eventSub;
  int _roundGeneration = 0;
  Future<void> _cleanupTail = Future<void>.value();

  // ── 计时器 ──
  Timer? _awaitingSpeechTimer;
  Timer? _maxDurationTimer;
  Timer? _transcriptStaleTimer;

  // ── 内部状态 ──
  bool _isStopping = false;
  bool _hasDetectedSpeech = false;
  String? _lastKnownTranscript;

  /// 首次检测到语音的时间（用于计算有效说话时长）
  DateTime? _speechStartTime;
  String? _cachedReferenceText;
  String? _lastSilenceLogDesc;

  /// 原句音频时长（用于有声时长比例兜底）
  Duration? _referenceDuration;

  /// 累计有声时长（silenceMs == 0 区间的加总）
  Duration _voicedDuration = Duration.zero;

  /// 上一次有声事件的时间戳（用于累加有声时长）
  DateTime? _lastVoicedTimestamp;

  // ── 配置 ──
  bool _isManualMode = false;

  /// 本回合转录是否交给云端；开始录音时取设置快照，录音中途切换不影响当前回合。
  RealtimeAsrCaptureSession? _realtimeCapture;
  AiQuotaRejection? _realtimeQuotaRejection;
  StreamSubscription<String>? _realtimeTranscriptSub;
  SpeechVadPipeline? _vadPipeline;
  StreamSubscription<SpeechPracticeEvent>? _vadEventSub;

  /// 自动模式最大录音时长（检测到语音后启动）
  Duration _maxRecordingDuration = _defaultMaxRecordingDuration;

  @override
  SpeechRecordingState build() {
    final lifecycleListener = AppLifecycleListener(
      onStateChange: _handleAppLifecycleChange,
    );
    ref.onDispose(() {
      lifecycleListener.dispose();
      _cancelAllTimers();
      ++_roundGeneration;
      _eventSub?.cancel();
      unawaited(_closeRealtimeAsr());
      final service = _recordingService;
      if (service != null) unawaited(service.dispose());
    });
    return const SpeechRecordingState();
  }

  // ========== 配置方法 ==========

  /// 设置录音完成回调，供新学习统计链路接收有效输出时长。
  ///
  /// 回调只会在录音正常停止且有效时长大于零时触发；取消录音不会触发。
  void setRecordingCompletionHandler(
    void Function(Duration duration)? handler,
  ) {
    _recordingCompletionHandler = handler;
  }

  /// 设置手动控制模式
  void setManualMode(bool value) {
    _isManualMode = value;
  }

  /// 设置最大录音时长（默认 30s，仅自动模式；手动模式固定 60s）
  void setMaxRecordingDuration(Duration value) {
    _maxRecordingDuration = value;
  }

  // ========== 录音控制 ==========

  /// 开始录音
  ///
  /// 自动模式：启动 60s 等待开口计时器。
  /// 手动模式：不启动等待计时器。
  /// 两种模式均不立即启动最大录音时长计时器（等检测到语音后启动）。
  Future<void> startRecording({
    required String promptId,
    required String referenceText,
    Duration? referenceDuration,
  }) async {
    final existingService = _recordingService;
    if (state.isRecordingPrompt(promptId) ||
        (existingService?.isRecording ?? false)) {
      AppLogger.log('SpeechRec', '⏭ startRecording 跳过: 已在录音中 ($promptId)');
      return;
    }

    final generation = ++_roundGeneration;
    _cancelAllTimers();
    _isStopping = false;
    _hasDetectedSpeech = false;
    _lastKnownTranscript = null;
    _lastSilenceLogDesc = null;
    _speechStartTime = null;
    _cachedReferenceText = referenceText;
    _realtimeQuotaRejection = null;
    _referenceDuration = referenceDuration;
    _voicedDuration = Duration.zero;
    _lastVoicedTimestamp = null;

    // 先切断旧回合的所有入口，再串行释放其服务；新回合不会与旧服务并存。
    final oldFilePath = state.currentAttempt?.filePath;
    if (oldFilePath != null) {
      ref.read(listenRepeatRatingTranscriberProvider).forget(oldFilePath);
    }
    _recordingService = null;
    final cleanup = _enqueueCleanup(() async {
      await _eventSub?.cancel();
      _eventSub = null;
      if (existingService != null) {
        await existingService.cancelRecording();
        await existingService.dispose();
        if (oldFilePath != null && oldFilePath.isNotEmpty) {
          await existingService.deleteRecording(oldFilePath);
        }
      }
    });

    AppLogger.log('SpeechRec', '┌ startRecording (manual=$_isManualMode)');
    AppLogger.log('SpeechRec', '│ promptId=$promptId');
    state = SpeechRecordingState(
      phase: SpeechRecordingPhase.awaitingSpeech,
      promptId: promptId,
      referenceText: referenceText,
      permissions: state.permissions,
    );

    await cleanup;
    if (generation != _roundGeneration) return;

    if (ref.read(learningSettingsProvider).listenAndRepeatRatingEnabled) {
      await _openRealtimeAsrIfEntitled(generation, promptId);
    }
    if (generation != _roundGeneration) {
      await _closeRealtimeAsr();
      return;
    }
    final backend = ref.read(speechPracticeBackendProvider);
    AppLogger.log(
      'SpeechRec',
      '│ backend=${backend.runtimeType} permissions=${state.permissions.microphone.name}',
    );
    final service = RecordingService(backend);
    _recordingService = service;
    try {
      final vadPipeline = ref.read(speechVadPipelineFactoryProvider)(promptId);
      _vadPipeline = vadPipeline;
      _vadEventSub = vadPipeline.events.listen(
        (event) => _handleRecordingEvent(event, generation, fromVad: true),
      );
      unawaited(
        vadPipeline.start().catchError((Object error, StackTrace stack) {
          AppLogger.log('SpeechRec', 'Silero VAD 启动失败： $error');
        }),
      );
      _eventSub = service.events.listen(
        (event) => _handleRecordingEvent(event, generation),
      );
      await service.startRecording(promptId: promptId, streamAudio: true);
      if (generation != _roundGeneration) {
        await service.cancelRecording();
        return;
      }
      state = state.copyWith(permissions: service.permissions);
    } on SpeechPracticePlatformException catch (error) {
      await _closeRealtimeAsr();
      if (generation != _roundGeneration || error.code == 'cancelled') return;
      AppLogger.log('SpeechRec', '└ 录音启动失败: ${error.code} → idle');
      state = state.copyWith(
        phase: SpeechRecordingPhase.idle,
        currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
          status: _statusFromError(error.code),
          errorMessage: error.message,
        ),
        permissions: service.permissions,
      );
      return;
    } catch (error, stackTrace) {
      await _closeRealtimeAsr();
      if (generation != _roundGeneration) return;
      AppLogger.log('SpeechRec', '└ 录音启动异常: $error\n$stackTrace');
      state = state.copyWith(
        phase: SpeechRecordingPhase.idle,
        currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
          status: SpeechPracticeAttemptStatus.error,
          errorMessage: error.toString(),
        ),
      );
      return;
    }

    if (_isManualMode) {
      // 手动模式：立即启动兜底计时器（用户点击停止前的安全上限）
      AppLogger.log(
        'SpeechRec',
        '│ 手动模式兜底 ${_manualModeInitialMax.inSeconds}s',
      );
      _scheduleMaxDurationTimer(
        promptId: promptId,
        generation: generation,
        maxDuration: _manualModeInitialMax,
      );
    } else {
      // 自动模式：启动 60s 等待开口计时器
      AppLogger.log(
        'SpeechRec',
        '│ 启动 ${_awaitingSpeechTimeout.inSeconds}s 等待开口计时器',
      );
      _scheduleAwaitingSpeechTimer(promptId);
    }

    AppLogger.log('SpeechRec', '└ 录音已开始，等待用户开口...');
  }

  /// 手动停止录音并评估
  Future<void> stopAndEvaluate({required String referenceText}) async {
    final promptId = state.promptId;
    if (promptId == null) return;
    final generation = _roundGeneration;

    AppLogger.log('SpeechRec', '● 手动停止录音');
    _isStopping = true;
    _cancelAllTimers();
    await _doStopAndEvaluate(
      promptId: promptId,
      referenceText: referenceText,
      generation: generation,
    );
  }

  /// 取消当前录音
  Future<void> cancelActiveRecording() async {
    final service = _recordingService;
    final generation = ++_roundGeneration;
    _cancelAllTimers();
    _speechStartTime = null;
    _recordingService = null;
    state = state.copyWith(
      phase: SpeechRecordingPhase.idle,
      clearLiveTranscript: true,
      hasDetectedSpeech: false,
      silenceDuration: Duration.zero,
    );
    await _enqueueCleanup(() async {
      await _eventSub?.cancel();
      _eventSub = null;
      if (service != null) {
        await service.cancelRecording();
        await service.dispose();
      }
    });
    await _closeRealtimeAsr();
    if (generation != _roundGeneration) return;
  }

  // ========== 清理方法 ==========

  /// 清除当前回合状态（保留配置），并删除已完成录音的临时文件。
  Future<void> clearRecording() async {
    AppLogger.log('SpeechRec', '● clearRecording → idle');
    ++_roundGeneration;
    _cancelAllTimers();
    _isStopping = false;
    _hasDetectedSpeech = false;
    _lastKnownTranscript = null;
    final service = _recordingService;
    _recordingService = null;
    // 先读取文件路径，再立即重置状态（避免 await 延迟状态重置导致自动录音触发失败）
    final filePath = state.currentAttempt?.filePath;
    if (filePath != null) {
      ref.read(listenRepeatRatingTranscriberProvider).forget(filePath);
    }
    state = SpeechRecordingState(permissions: state.permissions);
    // 先完成录音服务收尾，再让调用方开始下一次播放。
    await _enqueueCleanup(() async {
      await _eventSub?.cancel();
      _eventSub = null;
      if (service != null) {
        await service.cancelRecording();
        if (filePath != null && filePath.isNotEmpty) {
          await service.deleteRecording(filePath);
        }
        await service.dispose();
      }
    });
    await _closeRealtimeAsr();
  }

  /// 完全重置（页面 dispose 时调用）
  Future<void> fullReset() async {
    await clearRecording();
    await _cleanupTail;
    _isManualMode = false;
    _cachedReferenceText = null;
    _maxRecordingDuration = _defaultMaxRecordingDuration;
  }

  /// 删除指定录音文件
  Future<void> deleteRecording(String filePath) async {
    await _recordingService?.deleteRecording(filePath);
  }

  Future<void> _enqueueCleanup(Future<void> Function() cleanup) async {
    final previous = _cleanupTail;
    final next = () async {
      try {
        await previous;
      } catch (_) {
        // 前一回合的收尾失败不能阻塞后续回合，但必须继续执行本次收尾。
      }
      await cleanup();
    }();
    _cleanupTail = next.catchError((_) {});
    await next;
  }

  // ========== 内部方法 ==========

  /// 停止录音并评估。
  ///
  /// 停止录音 → processing → 等待转录 → 评估 → idle。
  ///
  /// 三个清晰阶段：
  /// 1. stopSession — 立即停止录音
  /// 2. processing — ASR 启用时显示"分析中..."
  /// 3. processing — 等待云端转录并评估
  Future<void> _doStopAndEvaluate({
    required String promptId,
    required String referenceText,
    required int generation,
  }) async {
    final service = _recordingService;
    if (service == null) {
      AppLogger.log('SpeechRec', '✗ 停止录音失败: RecordingService 不存在');
      state = state.copyWith(phase: SpeechRecordingPhase.idle);
      return;
    }
    if (!_isCurrentRound(generation, promptId)) return;
    final backend = ref.read(speechPracticeBackendProvider);
    final ratingEnabled = ref
        .read(learningSettingsProvider)
        .listenAndRepeatRatingEnabled;
    _cancelAllTimers();
    await _eventSub?.cancel();
    _eventSub = null;

    // 记录有效说话时长（开口 → 停止 - 尾部静音）
    final speechStart = _speechStartTime;
    _speechStartTime = null;
    final effectiveDurationMs = speechStart == null
        ? null
        : math.max(
            0,
            DateTime.now().difference(speechStart).inMilliseconds -
                state.silenceDuration.inMilliseconds,
          );

    // ── 阶段 1：停止录音（立即返回）──
    final stopResult = await service.stopSession(
      promptId: promptId,
      effectiveDurationMs: effectiveDurationMs,
    );
    if (!_isCurrentRound(generation, promptId)) {
      await service.cancelRecording();
      return;
    }
    final filePath = stopResult.filePath;
    AppLogger.log('SpeechRec', '│ backend=${backend.runtimeType}');

    if (stopResult.errorCode != null || filePath == null || filePath.isEmpty) {
      await _closeRealtimeAsr();
      AppLogger.log('SpeechRec', '✗ 停止录音失败: ${stopResult.errorCode}');
      state = state.copyWith(
        phase: SpeechRecordingPhase.idle,
        currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
          filePath: filePath,
          status: SpeechPracticeAttemptStatus.unavailable,
        ),
        clearLiveTranscript: true,
        hasDetectedSpeech: false,
        silenceDuration: Duration.zero,
      );
      return;
    }
    _recordCompletionDuration(stopResult.recordedDuration);

    // ── 跟读评级关闭：直接存录音，不等转录 ──
    if (!ratingEnabled) {
      AppLogger.log('SpeechRec', '● 跟读评级关闭，保留录音，跳过转录与评分');
      await service.shutdown();
      await _closeRealtimeAsr();
      if (!_isCurrentRound(generation, promptId)) return;
      state = state.copyWith(
        phase: SpeechRecordingPhase.idle,
        currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
          filePath: filePath,
          status: SpeechPracticeAttemptStatus.unavailable,
        ),
        clearLiveTranscript: true,
        hasDetectedSpeech: false,
        silenceDuration: Duration.zero,
      );
      return;
    }

    // ── 阶段 2：进入 processing（显示"分析中..."）──
    _enterProcessing(promptId);

    await service.shutdown();
    if (!_isCurrentRound(generation, promptId)) return;
    final realtimeAsr = _realtimeCapture;
    if (realtimeAsr != null) {
      try {
        await _vadPipeline?.drain();
        final transcript = await realtimeAsr.finish();
        if (!_isCurrentRound(generation, promptId)) return;
        ref
            .read(listenRepeatRatingTranscriberProvider)
            .cacheTranscript(filePath, transcript);
        await _closeRealtimeAsr();
        AppLogger.log(
          'SpeechRec',
          '实时转录完成 transcriptLen=${transcript.trim().length}',
        );
        _applyTranscript(
          promptId: promptId,
          referenceText: referenceText,
          filePath: filePath,
          transcript: transcript,
        );
        return;
      } on Object catch (error) {
        AppLogger.log('SpeechRec', '实时转录失败，不调用同步 API: $error');
        await _closeRealtimeAsr();
        final quotaRejection = _realtimeQuotaRejection;
        if (quotaRejection != null && _isCurrentRound(generation, promptId)) {
          state = state.copyWith(
            phase: SpeechRecordingPhase.idle,
            currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
              filePath: filePath,
              status: SpeechPracticeAttemptStatus.quotaExceeded,
              quotaRejection: quotaRejection,
            ),
            clearLiveTranscript: true,
            hasDetectedSpeech: false,
            silenceDuration: Duration.zero,
          );
        }
        return;
      }
    } else if (ref.read(subscriptionControllerProvider).status ==
        EntitlementStatus.premium) {
      final quotaRejection = _realtimeQuotaRejection;
      if (quotaRejection != null) {
        state = state.copyWith(
          phase: SpeechRecordingPhase.idle,
          currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
            filePath: filePath,
            status: SpeechPracticeAttemptStatus.quotaExceeded,
            quotaRejection: quotaRejection,
          ),
          clearLiveTranscript: true,
          hasDetectedSpeech: false,
          silenceDuration: Duration.zero,
        );
      }
      return;
    }
    await _evaluateWithCloudTranscript(
      promptId: promptId,
      referenceText: referenceText,
      filePath: filePath,
      generation: generation,
    );
  }

  /// 用云端转录文本做覆盖率评估并写入本回合结果。
  void _applyTranscript({
    required String promptId,
    required String referenceText,
    required String? filePath,
    required String transcript,
  }) {
    final matcher = ref.read(speechTranscriptMatcherProvider);
    final matchResult = matcher.evaluate(
      referenceText: referenceText,
      transcript: transcript,
    );

    final attempt = SpeechPracticeAttempt(promptId: promptId).copyWith(
      filePath: filePath,
      status: matchResult.status,
      finalTranscript: matchResult.finalTranscript,
      score: matchResult.score,
      matchedTokenCount: matchResult.matchedTokenCount,
      totalTargetTokenCount: matchResult.totalTargetTokenCount,
      transcriptSegments: matchResult.transcriptSegments,
      referenceSegments: matchResult.referenceSegments,
    );

    if (attempt.isRecognitionFailure) {
      AppLogger.log(
        'SpeechRec',
        '✗ 识别失败: status=${attempt.status.name}, final="${attempt.finalTranscript ?? ''}"',
      );
    }

    AppLogger.log(
      'SpeechRec',
      '✓ 评估完成: '
          'status=${attempt.status.name}, '
          'score=${attempt.score?.toStringAsFixed(2)}, '
          'matched=${attempt.matchedTokenCount}/${attempt.totalTargetTokenCount}',
    );

    state = state.copyWith(
      phase: SpeechRecordingPhase.idle,
      currentAttempt: attempt,
      clearLiveTranscript: true,
      hasDetectedSpeech: false,
      silenceDuration: Duration.zero,
    );
  }

  /// 云端转录评估：录音上传后端识别，成功后计算覆盖率。
  ///
  /// 失败时保留录音并给出对应状态，由页面引导订阅或登录，不回退到平台实时转录结果。
  Future<void> _evaluateWithCloudTranscript({
    required String promptId,
    required String referenceText,
    required String filePath,
    required int generation,
  }) async {
    try {
      final transcript = await ref
          .read(listenRepeatRatingTranscriberProvider)
          .transcribe(filePath, originalText: referenceText);
      if (!_isCurrentRound(generation, promptId)) return;
      AppLogger.log(
        'SpeechRec',
        '☁ 云端转录完成 transcriptLen=${transcript.trim().length}',
      );
      _applyTranscript(
        promptId: promptId,
        referenceText: referenceText,
        filePath: filePath,
        transcript: transcript,
      );
    } on ListenRepeatTranscriptionException catch (error) {
      if (!_isCurrentRound(generation, promptId)) return;
      AppLogger.log(
        'SpeechRec',
        '✗ 云端转录失败: ${error.failure.name} ${error.message ?? ''}',
      );
      _finishWithCloudFailure(
        promptId: promptId,
        filePath: filePath,
        status: error.failure.attemptStatus,
        errorMessage: error.message,
        quotaRejection: error.quotaRejection,
      );
    } catch (error, stackTrace) {
      // 状态机边界：任何未预期异常都必须落回 idle，否则跟读页会一直停在"分析中"。
      if (!_isCurrentRound(generation, promptId)) return;
      AppLogger.log('SpeechRec', '✗ 云端转录异常: error=$error stack=$stackTrace');
      _finishWithCloudFailure(
        promptId: promptId,
        filePath: filePath,
        status: SpeechPracticeAttemptStatus.error,
        errorMessage: error.toString(),
      );
    }
  }

  /// 云端转录失败时保留录音，回到 idle 并写入失败状态。
  void _finishWithCloudFailure({
    required String promptId,
    required String filePath,
    required SpeechPracticeAttemptStatus status,
    String? errorMessage,
    AiQuotaRejection? quotaRejection,
  }) {
    state = state.copyWith(
      phase: SpeechRecordingPhase.idle,
      currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
        filePath: filePath,
        status: status,
        errorMessage: errorMessage,
        quotaRejection: quotaRejection,
      ),
      clearLiveTranscript: true,
      hasDetectedSpeech: false,
      silenceDuration: Duration.zero,
    );
  }

  void _recordCompletionDuration(Duration duration) {
    if (duration > Duration.zero) {
      _recordingCompletionHandler?.call(duration);
    }
  }

  bool _isCurrentRound(int generation, String promptId) =>
      generation == _roundGeneration && state.promptId == promptId;

  void _enterProcessing(String promptId) {
    if (state.promptId != promptId) return;
    _cancelAllTimers();
    state = state.copyWith(phase: SpeechRecordingPhase.processing);
  }

  // ── 事件处理 ──

  void _handleRecordingEvent(
    SpeechPracticeEvent event,
    int generation, {
    bool fromVad = false,
  }) {
    final promptId = state.promptId;
    if (promptId == null ||
        event.promptId != promptId ||
        !_isCurrentRound(generation, promptId)) {
      return;
    }
    if (_isStopping) return;
    if (state.phase != SpeechRecordingPhase.awaitingSpeech &&
        state.phase != SpeechRecordingPhase.speaking) {
      return;
    }

    if (fromVad && event.type == SpeechPracticeEventType.error) {
      AppLogger.log('SpeechRec', 'Silero VAD 不可用，取消录音');
      _isStopping = true;
      _cancelAllTimers();
      unawaited(_recordingService?.cancelRecording());
      unawaited(_closeRealtimeAsr());
      state = state.copyWith(
        phase: SpeechRecordingPhase.idle,
        currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
          status: SpeechPracticeAttemptStatus.error,
          errorMessage: event.errorMessage,
        ),
      );
      return;
    }

    if (!fromVad) {
      final vadActive = _vadPipeline?.isActive == true;
      if (vadActive &&
          event.type == SpeechPracticeEventType.realtimeAudioChunk &&
          event.audioChunk != null) {
        _vadPipeline?.addPcm(event.audioChunk!);
      }
      if (vadActive &&
          (event.type == SpeechPracticeEventType.speechStarted ||
              event.type == SpeechPracticeEventType.silenceProgress ||
              event.type == SpeechPracticeEventType.realtimeAudioChunk)) {
        return;
      }
    }

    switch (event.type) {
      case SpeechPracticeEventType.realtimeAudioChunk:
        final chunk = event.audioChunk;
        if (chunk != null) _realtimeCapture?.addAudio(chunk);
      case SpeechPracticeEventType.partialTranscriptUpdated:
        _handlePartialTranscript(event, generation);
      case SpeechPracticeEventType.speechStarted:
        _handleSpeechStarted(event, generation);
      case SpeechPracticeEventType.silenceProgress:
        _handleSilenceProgress(event, generation);
      case SpeechPracticeEventType.finalTranscriptReady ||
          SpeechPracticeEventType.error:
        break; // RecordingService 内部处理
    }
  }

  Future<void> _openRealtimeAsrIfEntitled(
    int generation,
    String promptId,
  ) async {
    final accessToken = ref.read(supabaseSessionProvider).value?.accessToken;
    if (accessToken == null || accessToken.isEmpty) return;
    try {
      if (ref.read(subscriptionControllerProvider).status !=
          EntitlementStatus.premium) {
        AppLogger.log(
          'SpeechRec',
          'ASR 路径=synchronous entitlement=free_or_unknown',
        );
        return;
      }
      final cachedQuotaRejection = await ref
          .read(listenRepeatRatingTranscriberProvider)
          .activeQuotaRejection();
      if (cachedQuotaRejection != null) {
        _realtimeQuotaRejection = cachedQuotaRejection;
        AppLogger.log('SpeechRec', '实时 ASR 额度重置前跳过会话申请');
        return;
      }
      final connectionFuture = ref
          .read(realtimeAsrRepositoryProvider)
          .openSession(
            feature: RealtimeAsrFeature.listenRepeat,
            accessToken: accessToken,
          );
      final capture = RealtimeAsrCaptureSession(
        connectionFuture: connectionFuture,
        onFailure: (error) {
          AppLogger.log('SpeechRec', '实时识别失败 code=${error.code}');
          if (!_isCurrentRound(generation, promptId)) return;
          final quotaRejection = error.quotaRejection;
          if (quotaRejection != null) {
            _realtimeQuotaRejection = quotaRejection;
            unawaited(_cacheRealtimeQuotaRejection(quotaRejection));
            return;
          }
          _isStopping = true;
          _cancelAllTimers();
          final service = _recordingService;
          if (service != null) unawaited(service.cancelRecording());
          state = state.copyWith(
            phase: SpeechRecordingPhase.idle,
            currentAttempt: SpeechPracticeAttempt(promptId: promptId).copyWith(
              status: error.quotaRejection == null
                  ? SpeechPracticeAttemptStatus.error
                  : SpeechPracticeAttemptStatus.quotaExceeded,
              errorMessage: error.quotaRejection == null ? error.message : null,
              quotaRejection: error.quotaRejection,
            ),
          );
        },
      );
      _realtimeCapture = capture;
      unawaited(
        capture.ready
            .then((_) {
              if (!_isCurrentRound(generation, promptId)) {
                unawaited(capture.cancel());
                return;
              }
              _realtimeTranscriptSub = capture.transcripts.listen(
                (transcript) {
                  if (!_isCurrentRound(generation, promptId) || _isStopping) {
                    return;
                  }
                  _handlePartialTranscript(
                    SpeechPracticeEvent(
                      type: SpeechPracticeEventType.partialTranscriptUpdated,
                      promptId: promptId,
                      transcript: transcript,
                    ),
                    generation,
                  );
                },
                onError: (Object error) => AppLogger.log(
                  'SpeechRec',
                  '实时转录事件失败: ${error.runtimeType}',
                ),
              );
            })
            .catchError((Object _) {}),
      );
      AppLogger.log('SpeechRec', 'ASR 路径=realtime entitlement=premium');
    } on Object catch (error) {
      AppLogger.log('SpeechRec', '实时会话启动异常: ${error.runtimeType}');
    }
  }

  Future<void> _cacheRealtimeQuotaRejection(AiQuotaRejection rejection) async {
    ref.read(entitlementQuotaDivergenceHandlerProvider)('listenRepeat');
    final resetAt = rejection.resetAt;
    final userId = ref.read(subscriptionIdentityProvider).userId;
    if (resetAt == null || userId == null) return;
    try {
      await ref
          .read(aiQuotaLimitStoreProvider)
          .recordResetAt(
            userId,
            PremiumFeature.aiListenRepeat,
            resetAt,
            reason: rejection.reason,
            plan: rejection.plan,
          );
    } on Object catch (error) {
      AppLogger.log('SpeechRec', '实时识别额度重置时间缓存失败: $error');
    }
  }

  Future<void> _closeRealtimeAsr() async {
    await _vadEventSub?.cancel();
    _vadEventSub = null;
    final vadPipeline = _vadPipeline;
    _vadPipeline = null;
    if (vadPipeline != null) await vadPipeline.dispose();
    await _realtimeTranscriptSub?.cancel();
    _realtimeTranscriptSub = null;
    final capture = _realtimeCapture;
    _realtimeCapture = null;
    if (capture != null) await capture.cancel();
  }

  void _handlePartialTranscript(SpeechPracticeEvent event, int generation) {
    if (!_isCurrentRound(generation, event.promptId)) return;
    final text = (event.transcript ?? '').trim();
    final prevText = state.liveTranscript?.trim() ?? '';
    if (text.isNotEmpty && text != prevText) {
      AppLogger.log('SpeechRec', '📝 live: "$text"');
    }
    state = state.copyWith(
      liveTranscript: text,
      silenceDuration: Duration.zero,
    );

    _checkSpeechAndAutoStop(text, generation);
  }

  void _handleSpeechStarted(SpeechPracticeEvent event, int generation) {
    if (!_isCurrentRound(generation, event.promptId)) return;
    _speechStartTime ??= DateTime.now();
    _lastVoicedTimestamp ??= DateTime.now();
    state = state.copyWith(
      hasDetectedSpeech: true,
      silenceDuration: Duration.zero,
    );

    if (!_hasDetectedSpeech) {
      _handleSpeechDetected(state.promptId!, generation);
    }
  }

  void _handleSilenceProgress(SpeechPracticeEvent event, int generation) {
    if (!_isCurrentRound(generation, event.promptId)) return;
    final silence = event.silenceDuration ?? Duration.zero;
    state = state.copyWith(silenceDuration: silence);

    // 累加有声时长
    _updateVoicedDuration(silence);

    _checkAutoStopOnSilence(silence, generation);
  }

  /// 根据 silenceProgress 事件累加有声时长。
  ///
  /// 短静音（< [_voicedGapThreshold]）被视为语音的一部分，不结算有声段。
  /// 这是因为 VAD 基于 RMS 阈值，说话中的低音段可能被误判为静音。
  ///
  /// - silenceMs == 0：有声，累加时间差。
  /// - silenceMs > 0 但 < 阈值：不操作，等待恢复。
  /// - silenceMs >= 阈值：真正的静音，结算有声段（结束点 = now - silence）。
  static const _voicedGapThreshold = Duration(milliseconds: 500);

  void _updateVoicedDuration(Duration silence) {
    final now = DateTime.now();
    final lastVoiced = _lastVoicedTimestamp;

    if (silence == Duration.zero) {
      // 有声：累加自上次有声时间戳的差值
      if (lastVoiced != null) {
        _voicedDuration += now.difference(lastVoiced);
      }
      _lastVoicedTimestamp = now;
    } else if (silence >= _voicedGapThreshold && lastVoiced != null) {
      // 静音超过阈值：有声段结束于静音开始时刻
      final voicedEnd = now.subtract(silence);
      final diff = voicedEnd.difference(lastVoiced);
      if (diff > Duration.zero) {
        _voicedDuration += diff;
      }
      _lastVoicedTimestamp = null;
    }
    // silence > 0 但 < 阈值：VAD 抖动，不结算，等恢复
  }

  /// 检查语音检测 + 自动停止
  void _checkSpeechAndAutoStop(String liveText, int generation) {
    final promptId = state.promptId;
    if (promptId == null || !_isCurrentRound(generation, promptId)) return;

    final hasVoiceInput = state.hasDetectedSpeech || liveText.isNotEmpty;

    // 首次检测到语音
    if (!_hasDetectedSpeech && hasVoiceInput) {
      _handleSpeechDetected(promptId, generation);
    }

    if (_isManualMode || !_hasDetectedSpeech) return;

    // 转录停滞检测（通道 2）
    if (liveText.isNotEmpty && liveText != _lastKnownTranscript) {
      _lastKnownTranscript = liveText;
      _resetTranscriptStaleTimer(
        promptId: promptId,
        generation: generation,
        referenceText: _cachedReferenceText!,
        transcript: liveText,
      );
    }
  }

  /// 静音时的自动停止检测
  void _checkAutoStopOnSilence(Duration currentSilence, int generation) {
    final promptId = state.promptId;
    if (promptId == null ||
        !_isCurrentRound(generation, promptId) ||
        _isManualMode ||
        !_hasDetectedSpeech) {
      return;
    }

    final liveTranscript = state.liveTranscript?.trim() ?? '';
    final referenceText = _cachedReferenceText;
    if (referenceText == null) return;

    // ── 通道 1：声学静音 + 启发式 ──
    if (currentSilence > Duration.zero && liveTranscript.isNotEmpty) {
      final heuristic = ref.read(speechPracticeCompletionHeuristicProvider);
      final detailed = heuristic.computeSilenceThresholdDetailed(
        referenceText: referenceText,
        partialTranscript: liveTranscript,
        voicedDuration: _voicedDuration,
        referenceDuration: _referenceDuration,
      );
      final required = detailed.threshold!;
      if (detailed.description != _lastSilenceLogDesc) {
        _lastSilenceLogDesc = detailed.description;
        AppLogger.log(
          'SpeechRec',
          '静音阈值 ${required.inMilliseconds}ms | '
              '${detailed.description}',
        );
      }
      if (currentSilence >= required) {
        _stopForEvaluation(
          promptId: promptId,
          generation: generation,
          reason: '用户读完，静音${currentSilence.inMilliseconds}ms',
        );
        return;
      }
    }

    // 静音兜底（无转录时，含无 ASR 场景）
    final refDur = _referenceDuration;
    final fallback = (refDur != null)
        ? computeDynamicFallback(
            voicedDuration: _voicedDuration,
            referenceDuration: refDur,
          )
        : _defaultSilenceThreshold;
    if (currentSilence >= fallback) {
      final ratioDesc = (refDur != null && refDur > Duration.zero)
          ? ', ratio=${(_voicedDuration.inMilliseconds / (refDur.inMilliseconds * 1.1) * 100).toStringAsFixed(0)}%'
          : '';
      _stopForEvaluation(
        promptId: promptId,
        generation: generation,
        reason:
            '静音兜底 ${fallback.inSeconds}s '
            '(有声${_voicedDuration.inMilliseconds}ms, '
            'ref=${refDur?.inMilliseconds ?? 0}ms$ratioDesc)',
      );
    }
  }

  // ── 等待开口计时器 ──

  /// 60s 内未检测到语音 → 取消录音，回到 idle。
  void _scheduleAwaitingSpeechTimer(String promptId) {
    final generation = _roundGeneration;
    _awaitingSpeechTimer?.cancel();
    _awaitingSpeechTimer = Timer(_awaitingSpeechTimeout, () async {
      if (!_isCurrentRound(generation, promptId) ||
          state.phase != SpeechRecordingPhase.awaitingSpeech) {
        return;
      }
      AppLogger.log(
        'SpeechRec',
        '⏰ ${_awaitingSpeechTimeout.inSeconds}s 未检测到语音 → idle',
      );
      await cancelActiveRecording();
    });
  }

  /// 首次检测到语音的处理
  void _handleSpeechDetected(String promptId, int generation) {
    if (!_isCurrentRound(generation, promptId)) return;
    _hasDetectedSpeech = true;
    _awaitingSpeechTimer?.cancel();
    _awaitingSpeechTimer = null;

    // awaitingSpeech → speaking
    if (state.phase == SpeechRecordingPhase.awaitingSpeech) {
      AppLogger.log('SpeechRec', '🎤 检测到语音 → speaking');
      state = state.copyWith(phase: SpeechRecordingPhase.speaking);
    }

    final effectiveMaxDuration = _isManualMode
        ? _computeManualMaxDuration(_maxRecordingDuration)
        : _maxRecordingDuration;

    AppLogger.log(
      'SpeechRec',
      '│ 启动最大录音时长计时器: ${effectiveMaxDuration.inSeconds}s',
    );
    _scheduleMaxDurationTimer(
      promptId: promptId,
      generation: generation,
      maxDuration: effectiveMaxDuration,
    );
  }

  /// 转录停滞定时器：使用 [SpeechPracticeCompletionHeuristic] 计算阈值。
  void _resetTranscriptStaleTimer({
    required String promptId,
    required int generation,
    required String referenceText,
    required String transcript,
  }) {
    _transcriptStaleTimer?.cancel();

    final heuristic = ref.read(speechPracticeCompletionHeuristicProvider);
    final detailed = heuristic.computeSilenceThresholdDetailed(
      referenceText: referenceText,
      partialTranscript: transcript,
      voicedDuration: _voicedDuration,
      referenceDuration: _referenceDuration,
    );
    final threshold = detailed.threshold!;
    AppLogger.log(
      'SpeechRec',
      '转录停滞阈值 ${threshold.inMilliseconds}ms | '
          '${detailed.description}',
    );
    _transcriptStaleTimer = Timer(threshold, () {
      if (!_isCurrentRound(generation, promptId) || _isStopping) return;
      if (state.phase != SpeechRecordingPhase.speaking) return;
      _stopForEvaluation(
        promptId: promptId,
        generation: generation,
        reason: '转录停滞 ${threshold.inMilliseconds}ms',
      );
    });
  }

  // ── 最大录音时长 ──

  /// 手动模式最大录音时长：max(300s, 5 × 自动模式时长)
  static Duration _computeManualMaxDuration(Duration autoMaxDuration) {
    final computed = autoMaxDuration * _manualModeMultiplier;
    return computed > _manualModeInitialMax ? computed : _manualModeInitialMax;
  }

  void _scheduleMaxDurationTimer({
    required String promptId,
    required int generation,
    required Duration maxDuration,
  }) {
    _maxDurationTimer?.cancel();
    _maxDurationTimer = Timer(maxDuration, () {
      if (!_isCurrentRound(generation, promptId)) return;
      if (state.phase == SpeechRecordingPhase.awaitingSpeech ||
          state.phase == SpeechRecordingPhase.speaking) {
        AppLogger.log('SpeechRec', '⏰ 最大录音时长 ${maxDuration.inSeconds}s');
        _stopForEvaluation(
          promptId: promptId,
          generation: generation,
          reason: '最大录音时长',
        );
      }
    });
  }

  // ── 自动停止 ──

  void _stopForEvaluation({
    required String promptId,
    required int generation,
    String reason = '',
  }) {
    if (!_isCurrentRound(generation, promptId)) return;
    AppLogger.log('SpeechRec', '⏹ 自动停止录音 ($reason)');
    _isStopping = true;
    _cancelAllTimers();

    final referenceText = _cachedReferenceText;
    if (referenceText == null) {
      AppLogger.log('SpeechRec', '⚠ 无法获取 referenceText');
      return;
    }

    unawaited(
      _doStopAndEvaluate(
        promptId: promptId,
        referenceText: referenceText,
        generation: generation,
      ),
    );
  }

  // ── 生命周期 ──

  void _handleAppLifecycleChange(AppLifecycleState appState) {
    if (appState == AppLifecycleState.paused ||
        appState == AppLifecycleState.hidden) {
      AppLogger.log('SpeechRec', 'App 进入后台 → idle');
      _cancelAllTimers();
      unawaited(cancelActiveRecording());
      // 保留 currentAttempt（评级 badge）和 permissions
      state = SpeechRecordingState(
        phase: SpeechRecordingPhase.idle,
        permissions: state.permissions,
        currentAttempt: state.currentAttempt,
      );
    }
  }

  void _cancelAllTimers() {
    _awaitingSpeechTimer?.cancel();
    _awaitingSpeechTimer = null;
    _maxDurationTimer?.cancel();
    _maxDurationTimer = null;
    _transcriptStaleTimer?.cancel();
    _transcriptStaleTimer = null;
  }

  /// 判断错误码对应的 attempt 状态。
  SpeechPracticeAttemptStatus _statusFromError(String? code) {
    return switch (code) {
      'permissionDenied' => SpeechPracticeAttemptStatus.permissionDenied,
      'notAvailable' => SpeechPracticeAttemptStatus.unavailable,
      'noSpeech' => SpeechPracticeAttemptStatus.noEnglishDetected,
      _ => SpeechPracticeAttemptStatus.error,
    };
  }
}
