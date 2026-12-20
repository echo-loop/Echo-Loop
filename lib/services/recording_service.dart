/// 通用录音服务。
///
/// 按需管理录音引擎生命周期：startRecording 自动 warmup + 权限检查 + 开始录音，
/// stopRecording / cancelRecording 完成后自动 shutdown 释放麦克风。
/// 调用方无需关心 warmup/shutdown 时机。
library;

import 'dart:async';
import 'dart:math' as math;

import '../models/speech_practice_models.dart';
import 'app_logger.dart';
import 'speech_vad_pipeline.dart';
import '../services/speech_practice_platform.dart';

/// 录音结果。
class RecordingResult {
  /// 录音文件路径。
  final String? filePath;

  /// 错误码（null 表示成功）。
  final String? errorCode;

  /// 错误消息。
  final String? errorMessage;

  /// 本次录音实际计入统计的时长。
  final Duration recordedDuration;

  const RecordingResult({
    this.filePath,
    this.errorCode,
    this.errorMessage,
    this.recordedDuration = Duration.zero,
  });
}

/// 通用录音服务。
///
/// 封装 [SpeechPracticeBackend] 的录音流程，提供简洁的
/// startRecording / stopRecording / cancelRecording API。
/// 每次录音结束后自动 shutdown 释放麦克风资源。
class RecordingService {
  final SpeechPracticeBackend _backend;

  StreamSubscription<SpeechPracticeEvent>? _eventSub;
  final StreamController<SpeechPracticeEvent> _eventController =
      StreamController<SpeechPracticeEvent>.broadcast();

  /// 权限缓存。
  SpeechPracticePermissionState _permissions =
      const SpeechPracticePermissionState();

  /// 当前录音中的 promptId。
  String? _recordingPromptId;

  /// 当前录音文件路径。
  String? _currentFilePath;

  /// 录音开始时间（用于计算录音时长）
  DateTime? _recordingStartedAt;

  Future<String>? _startOperation;
  bool _cancelRequested = false;
  bool _disposed = false;
  Future<void>? _disposeOperation;

  RecordingService(this._backend);

  /// 当前平台是否支持录音。
  bool get isSupported => _backend.isSupported;

  /// 是否正在录音。
  bool get isRecording => _recordingPromptId != null;

  /// 当前录音的 promptId。
  String? get recordingPromptId => _recordingPromptId;

  /// 当前权限状态。
  SpeechPracticePermissionState get permissions => _permissions;

  /// 原生录音事件流，语音活动事件由 Silero 生成。
  Stream<SpeechPracticeEvent> get events => _eventController.stream;

  /// 确保已获取麦克风权限。
  /// 每次都查询原生层获取实时权限状态，防止用户在系统设置中撤销权限后
  /// 缓存过期导致判断错误。
  Future<bool> ensurePermissions() async {
    if (!_backend.isSupported) return false;

    var perms = await _backend.getPermissionStatus();
    if (!_isCovered(perms)) {
      perms = await _backend.requestPermissions();
    }
    _permissions = perms;
    return _isCovered(perms);
  }

  /// 判断当前权限快照是否覆盖本次录音所需。
  bool _isCovered(SpeechPracticePermissionState perms) {
    return perms.microphone == SpeechPracticePermissionStatus.granted;
  }

  /// 开始录音。
  ///
  /// 自动执行权限检查 → warmup → startSession。
  /// 返回录音文件路径，失败时抛出 [SpeechPracticePlatformException]。
  Future<String> startRecording({
    required String promptId,
    bool streamAudio = false,
  }) async {
    if (_disposed) {
      throw const SpeechPracticePlatformException(
        'disposed',
        'Recording service has been disposed.',
      );
    }
    if (!_backend.isSupported) {
      throw const SpeechPracticePlatformException(
        'notAvailable',
        'Speech practice is unavailable on this platform.',
      );
    }

    // 防重入：快速连点时避免多次 warmup + startSession
    final inFlight = _startOperation;
    if (inFlight != null) return inFlight;
    if (_recordingPromptId != null) {
      final currentFilePath = _currentFilePath;
      if (currentFilePath == null) {
        throw const SpeechPracticePlatformException(
          'invalidState',
          'Recording is active without a file.',
        );
      }
      return currentFilePath;
    }
    _cancelRequested = false;
    final operation = _startRecording(
      promptId: promptId,
      streamAudio: streamAudio,
    );
    _startOperation = operation;
    try {
      return await operation;
    } finally {
      if (identical(_startOperation, operation)) _startOperation = null;
    }
  }

  Future<String> _startRecording({
    required String promptId,
    required bool streamAudio,
  }) async {
    try {
      // 权限检查（必须在 warmup 之前，否则 iOS/macOS 原生 warmup
      // 会把 notDetermined 当作 denied 直接返回错误）。
      final granted = await ensurePermissions();
      if (!granted) {
        throw const SpeechPracticePlatformException(
          'permissionDenied',
          'Microphone permission denied.',
        );
      }

      // warmup 引擎
      await _backend.warmup();
      _throwIfCancelled();

      // 订阅事件流
      _eventSub ??= _backend.events.listen(_handleEvent);

      // 开始录音
      final filePath = await _backend.startSession(
        promptId: promptId,
        streamAudio: streamAudio,
      );
      if (_cancelRequested || _disposed) {
        await _cancelBackendSession(filePath);
        throw const SpeechPracticePlatformException(
          'cancelled',
          'Recording was cancelled before it started.',
        );
      }
      _recordingPromptId = promptId;
      _currentFilePath = filePath;
      _recordingStartedAt = DateTime.now();

      return filePath;
    } catch (e) {
      await _backend.shutdown();
      rethrow;
    }
  }

  void _throwIfCancelled() {
    if (_cancelRequested || _disposed) {
      throw const SpeechPracticePlatformException(
        'cancelled',
        'Recording was cancelled.',
      );
    }
  }

  Future<void> _cancelBackendSession(String filePath) async {
    try {
      await _backend.cancelSession();
      if (filePath.isNotEmpty) await deleteRecording(filePath);
    } finally {
      _recordingPromptId = null;
      _currentFilePath = null;
      _recordingStartedAt = null;
      await _shutdown();
    }
  }

  /// 停止录音并返回文件路径与时长；转录由云端识别服务处理。
  Future<RecordingResult> stopSession({
    required String promptId,
    int? effectiveDurationMs,
    SpeechVadPipeline? vadPipeline,
  }) async {
    AppLogger.log(
      'Recording',
      '┌ stopSession promptId=$promptId '
          'recordingPromptId=$_recordingPromptId '
          'durationMs=${effectiveDurationMs ?? -1}',
    );
    if (_recordingPromptId != promptId) {
      AppLogger.log(
        'Recording',
        '└ stopSession skipped: invalidState '
            'recordingPromptId=$_recordingPromptId expected=$promptId',
      );
      return const RecordingResult(
        errorCode: 'invalidState',
        errorMessage: 'Not recording this prompt.',
      );
    }

    final startedAt = _recordingStartedAt;
    final durationMs =
        effectiveDurationMs ??
        (startedAt == null
            ? 0
            : DateTime.now().difference(startedAt).inMilliseconds);
    AppLogger.log('Recording', '│ backend.stopSession() ...');
    late final SpeechPracticeStopResult stopResult;
    try {
      stopResult = await _backend.stopSession();
    } on Object catch (error, stackTrace) {
      _recordingPromptId = null;
      _recordingStartedAt = null;
      await _shutdown();
      AppLogger.log(
        'Recording',
        '└ stopSession failed error=$error\n$stackTrace',
      );
      return RecordingResult(
        errorCode: 'stopFailed',
        errorMessage: error.toString(),
      );
    }
    final filePath = stopResult.filePath ?? _currentFilePath;
    final diagnostics = stopResult.diagnostics;
    if (diagnostics != null) {
      AppLogger.log('RecordingDiag', 'promptId=$promptId $diagnostics');
    }
    _recordingPromptId = null;
    _recordingStartedAt = null;
    AppLogger.log(
      'Recording',
      '└ stopSession done filePath=${filePath ?? '(null)'}',
    );

    if (vadPipeline != null && filePath != null && filePath.isNotEmpty) {
      await _trimRecording(filePath, vadPipeline);
    }
    final recordedDuration = Duration(milliseconds: math.max(0, durationMs));
    return RecordingResult(
      filePath: filePath,
      recordedDuration: recordedDuration,
    );
  }

  /// 停止原生采集后等待本轮推理完成，回放和上传共用同一份文件。
  Future<void> _trimRecording(
    String filePath,
    SpeechVadPipeline vadPipeline,
  ) async {
    await vadPipeline.drain();
    final range = vadPipeline.trimRange;
    if (range == null || _cancelRequested || _currentFilePath != filePath) {
      AppLogger.log('RecordingDiag', '保留原录音：无可用语音范围或录音已取消');
    } else if (range.startMs == 0 && range.endMs == range.inputMs) {
      AppLogger.log('RecordingDiag', '保留完整语音 inputMs=${range.inputMs}');
    } else {
      try {
        final result = await _backend.trimRecording(filePath, range);
        AppLogger.log('RecordingDiag', 'Silero 裁剪 range=$range $result');
      } on SpeechPracticePlatformException catch (error) {
        AppLogger.log(
          'RecordingDiag',
          '裁剪失败，保留原录音 range=$range code=${error.code}',
        );
      }
    }
  }

  /// 取消当前录音并释放麦克风。
  ///
  /// 活跃录音会删除录音文件；转录处理中可通过 [discardStoppedRecording]
  /// 显式丢弃已停止的录音，避免取消等待后遗留临时文件。
  Future<void> cancelRecording({bool discardStoppedRecording = false}) async {
    _cancelRequested = true;
    final startOperation = _startOperation;
    if (startOperation != null) {
      try {
        await startOperation;
      } on Object {
        // 启动取消属于正常收尾路径，真正的启动错误由启动调用方处理。
      }
    }
    final promptId = _recordingPromptId;
    if (promptId == null) {
      final filePath = discardStoppedRecording ? _currentFilePath : null;
      if (discardStoppedRecording) _currentFilePath = null;
      if (filePath != null && filePath.isNotEmpty) {
        await deleteRecording(filePath);
      }
      await _shutdown();
      return;
    }

    _recordingPromptId = null;
    _recordingStartedAt = null;

    try {
      await _backend.cancelSession();
      final filePath = _currentFilePath;
      if (filePath != null && filePath.isNotEmpty) {
        await deleteRecording(filePath);
      }
    } catch (e) {
      AppLogger.log('Recording', '⚠ cancelRecording 异常（已忽略）: $e');
    }

    _currentFilePath = null;
    _recordingStartedAt = null;
    await _shutdown();
  }

  /// 删除录音文件。
  Future<void> deleteRecording(String filePath) async {
    if (!_backend.isSupported) return;
    try {
      await _backend.deleteRecording(filePath);
    } catch (e) {
      AppLogger.log('Recording', '⚠ deleteRecording 失败（已忽略）: $e');
    }
  }

  /// 释放资源。
  Future<void> dispose() async {
    if (_disposed && _disposeOperation == null) return;
    final inFlightDispose = _disposeOperation;
    if (inFlightDispose != null) return inFlightDispose;
    _disposed = true;
    _cancelRequested = true;
    final operation = _disposeResources();
    _disposeOperation = operation;
    try {
      await operation;
    } finally {
      if (identical(_disposeOperation, operation)) _disposeOperation = null;
    }
  }

  Future<void> _disposeResources() async {
    await cancelRecording();
    await _eventSub?.cancel();
    _eventSub = null;
    await _eventController.close();
    if (_backend.isSupported) await _backend.shutdown();
  }

  /// 关闭引擎并取消事件订阅（公开方法，ASR 关闭时直接释放资源）。
  Future<void> shutdown() async {
    await _shutdown();
  }

  /// 关闭引擎并取消事件订阅。
  Future<void> _shutdown() async {
    await _eventSub?.cancel();
    _eventSub = null;
    if (_backend.isSupported) {
      await _backend.shutdown();
    }
  }

  void _handleEvent(SpeechPracticeEvent event) {
    if (event.type != SpeechPracticeEventType.realtimeAudioChunk) {
      AppLogger.log(
        'Recording',
        '│ event type=${event.type.name} promptId=${event.promptId} '
            'transcriptLen=${event.transcript?.trim().length ?? 0} '
            'errorCode=${event.errorCode ?? '(null)'}',
      );
    }
    _eventController.add(event);
  }
}
