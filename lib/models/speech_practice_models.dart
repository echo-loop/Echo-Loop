/// 跟读录音练习的数据模型。
library;

import 'dart:typed_data';

import '../features/subscription/models/ai_quota_rejection.dart';

/// 权限状态。
enum SpeechPracticePermissionStatus {
  /// 尚未请求。
  notDetermined,

  /// 已授权。
  granted,

  /// 用户拒绝。
  denied,

  /// 系统限制。
  restricted,
}

/// 录音识别结果状态。
enum SpeechPracticeAttemptStatus {
  /// 初始空状态。
  idle,

  /// 正在录音。
  recording,

  /// 已停止录音，正在等待 final transcript。
  awaitingFinal,

  /// 匹配通过。
  passed,

  /// 有英文识别结果，但不足 50%。
  belowThreshold,

  /// 未检测到英语。
  noEnglishDetected,

  /// 权限被拒绝。
  permissionDenied,

  /// 平台能力不可用。
  unavailable,

  /// 其他错误。
  error,

  /// 云端识别所需的共享 AI 积分不足，录音已保存。
  quotaExceeded,

  /// 云端识别需要登录（后端 401），录音已保存。
  authRequired,
}

extension SpeechPracticeAttemptStatusX on SpeechPracticeAttemptStatus {
  /// 是否属于“识别失败”。
  ///
  /// 识别失败才允许回退到「录音」badge；评估成功但 transcript 为空时，
  /// 仍然应显示评级 badge。
  bool get isRecognitionFailure =>
      this == SpeechPracticeAttemptStatus.noEnglishDetected ||
      this == SpeechPracticeAttemptStatus.permissionDenied ||
      this == SpeechPracticeAttemptStatus.unavailable ||
      this == SpeechPracticeAttemptStatus.error ||
      this == SpeechPracticeAttemptStatus.quotaExceeded ||
      this == SpeechPracticeAttemptStatus.authRequired;
}

/// 原生事件类型。
enum SpeechPracticeEventType {
  /// 录音中的中间转录。
  partialTranscriptUpdated,

  /// 检测到用户开始说话。
  speechStarted,

  /// 用户开口后的连续静音时长更新。
  silenceProgress,

  /// 最终转录完成。
  finalTranscriptReady,

  /// 实时 ASR 音频帧。
  realtimeAudioChunk,

  /// 原生录音/识别错误。
  error,
}

/// 权限快照。
class SpeechPracticePermissionState {
  /// 麦克风权限。
  final SpeechPracticePermissionStatus microphone;

  /// 语音识别权限。
  final SpeechPracticePermissionStatus speech;

  const SpeechPracticePermissionState({
    this.microphone = SpeechPracticePermissionStatus.notDetermined,
    this.speech = SpeechPracticePermissionStatus.notDetermined,
  });

  /// 两项权限都已授权。
  bool get isGranted =>
      microphone == SpeechPracticePermissionStatus.granted &&
      speech == SpeechPracticePermissionStatus.granted;

  SpeechPracticePermissionState copyWith({
    SpeechPracticePermissionStatus? microphone,
    SpeechPracticePermissionStatus? speech,
  }) {
    return SpeechPracticePermissionState(
      microphone: microphone ?? this.microphone,
      speech: speech ?? this.speech,
    );
  }
}

/// 转录文本片段。
class SpeechTranscriptSegment {
  /// 原始显示文本。
  final String text;

  /// 当前片段是否命中目标词。
  final bool isMatched;

  const SpeechTranscriptSegment({required this.text, required this.isMatched});
}

/// 原生识别事件。
class SpeechPracticeEvent {
  /// 事件类型。
  final SpeechPracticeEventType type;

  /// 当前句子的业务标识。
  final String promptId;

  /// 事件转录文本。
  final String? transcript;

  /// 错误码。
  final String? errorCode;

  /// 错误消息。
  final String? errorMessage;

  /// 开口后的连续静音时长。
  final Duration? silenceDuration;

  /// 实时 ASR 音频帧，格式为 16 kHz mono PCM S16LE。
  final Uint8List? audioChunk;

  const SpeechPracticeEvent({
    required this.type,
    required this.promptId,
    this.transcript,
    this.errorCode,
    this.errorMessage,
    this.silenceDuration,
    this.audioChunk,
  });
}

/// 停止录音后的返回值。
class SpeechPracticeStopResult {
  /// 临时录音文件路径。
  final String? filePath;

  /// 原生录音诊断摘要；不包含录音内容。
  final String? diagnostics;

  const SpeechPracticeStopResult({this.filePath, this.diagnostics});
}

/// 文本比对结果。
class SpeechMatchResult {
  /// 结果状态。
  final SpeechPracticeAttemptStatus status;

  /// 最终识别文本。
  final String finalTranscript;

  /// 匹配分值，范围 0~1。
  final double score;

  /// 命中的目标 token 数。
  final int matchedTokenCount;

  /// 目标 token 总数。
  final int totalTargetTokenCount;

  /// 识别出的英文 token 数。
  final int recognizedEnglishTokenCount;

  /// Transcript 富文本高亮片段。
  final List<SpeechTranscriptSegment> transcriptSegments;

  /// 原文富文本高亮片段。
  final List<SpeechTranscriptSegment> referenceSegments;

  const SpeechMatchResult({
    required this.status,
    required this.finalTranscript,
    required this.score,
    required this.matchedTokenCount,
    required this.totalTargetTokenCount,
    required this.recognizedEnglishTokenCount,
    required this.transcriptSegments,
    required this.referenceSegments,
  });
}

/// 单句录音尝试。
class SpeechPracticeAttempt {
  /// 当前句子的业务标识。
  final String promptId;

  /// 临时录音文件路径。
  final String? filePath;

  /// 当前状态。
  final SpeechPracticeAttemptStatus status;

  /// 录音中的中间转录。
  final String? liveTranscript;

  /// 最终转录。
  final String? finalTranscript;

  /// 最终匹配分值，范围 0~1。
  final double? score;

  /// 命中的目标 token 数。
  final int matchedTokenCount;

  /// 目标 token 总数。
  final int totalTargetTokenCount;

  /// 最终转录高亮片段。
  final List<SpeechTranscriptSegment> transcriptSegments;

  /// 原文高亮片段。
  final List<SpeechTranscriptSegment> referenceSegments;

  /// 当前尝试的底层错误原文，仅供诊断；界面按 [status] 显示本地化文案。
  final String? errorMessage;
  final AiQuotaRejection? quotaRejection;

  /// 是否已检测到用户开口。
  final bool hasDetectedSpeech;

  /// 用户开口后的连续静音时长。
  final Duration silenceDuration;

  const SpeechPracticeAttempt({
    required this.promptId,
    this.filePath,
    this.status = SpeechPracticeAttemptStatus.idle,
    this.liveTranscript,
    this.finalTranscript,
    this.score,
    this.matchedTokenCount = 0,
    this.totalTargetTokenCount = 0,
    this.transcriptSegments = const [],
    this.referenceSegments = const [],
    this.errorMessage,
    this.quotaRejection,
    this.hasDetectedSpeech = false,
    this.silenceDuration = Duration.zero,
  });

  /// 是否已有录音文件。
  bool get hasRecording {
    final currentFilePath = filePath;
    return currentFilePath != null && currentFilePath.isNotEmpty;
  }

  /// 是否是最终反馈态。
  bool get hasFinalFeedback =>
      status == SpeechPracticeAttemptStatus.passed ||
      status == SpeechPracticeAttemptStatus.belowThreshold ||
      status == SpeechPracticeAttemptStatus.noEnglishDetected ||
      status == SpeechPracticeAttemptStatus.permissionDenied ||
      status == SpeechPracticeAttemptStatus.unavailable ||
      status == SpeechPracticeAttemptStatus.error ||
      status == SpeechPracticeAttemptStatus.quotaExceeded ||
      status == SpeechPracticeAttemptStatus.authRequired;

  /// 是否属于“识别失败”。
  bool get isRecognitionFailure => status.isRecognitionFailure;

  SpeechPracticeAttempt copyWith({
    String? filePath,
    bool clearFilePath = false,
    SpeechPracticeAttemptStatus? status,
    String? liveTranscript,
    bool clearLiveTranscript = false,
    String? finalTranscript,
    bool clearFinalTranscript = false,
    double? score,
    bool clearScore = false,
    int? matchedTokenCount,
    int? totalTargetTokenCount,
    List<SpeechTranscriptSegment>? transcriptSegments,
    bool clearTranscriptSegments = false,
    List<SpeechTranscriptSegment>? referenceSegments,
    bool clearReferenceSegments = false,
    String? errorMessage,
    bool clearErrorMessage = false,
    AiQuotaRejection? quotaRejection,
    bool clearQuotaRejection = false,
    bool? hasDetectedSpeech,
    bool clearDetectedSpeech = false,
    Duration? silenceDuration,
    bool clearSilenceDuration = false,
  }) {
    return SpeechPracticeAttempt(
      promptId: promptId,
      filePath: clearFilePath ? null : (filePath ?? this.filePath),
      status: status ?? this.status,
      liveTranscript: clearLiveTranscript
          ? null
          : (liveTranscript ?? this.liveTranscript),
      finalTranscript: clearFinalTranscript
          ? null
          : (finalTranscript ?? this.finalTranscript),
      score: clearScore ? null : (score ?? this.score),
      matchedTokenCount: matchedTokenCount ?? this.matchedTokenCount,
      totalTargetTokenCount:
          totalTargetTokenCount ?? this.totalTargetTokenCount,
      transcriptSegments: clearTranscriptSegments
          ? const []
          : (transcriptSegments ?? this.transcriptSegments),
      referenceSegments: clearReferenceSegments
          ? const []
          : (referenceSegments ?? this.referenceSegments),
      errorMessage: clearErrorMessage
          ? null
          : (errorMessage ?? this.errorMessage),
      quotaRejection: clearQuotaRejection
          ? null
          : (quotaRejection ?? this.quotaRejection),
      hasDetectedSpeech: clearDetectedSpeech
          ? false
          : (hasDetectedSpeech ?? this.hasDetectedSpeech),
      silenceDuration: clearSilenceDuration
          ? Duration.zero
          : (silenceDuration ?? this.silenceDuration),
    );
  }
}

/// Silero 的采样时间轴，包含首尾缓冲，结束位置不包含在内。
typedef SpeechTrimRange = ({int startMs, int endMs, int inputMs});
