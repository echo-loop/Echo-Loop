import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/speech_practice_models.dart';
import 'app_logger.dart';
import 'silero_vad_model.dart';
import 'speech_audio_buffer.dart';
import 'vad_model.dart';

final speechVadPipelineFactoryProvider =
    Provider<SpeechVadPipeline Function(String)>(
      (ref) =>
          (promptId) => SpeechVadPipeline(promptId: promptId),
    );

/// 界面上仍视为「正在说话」的最长静音。
///
/// 词与词之间的短停顿不算停止说话，避免录音按钮动画频繁切换。
const voiceActiveSilenceTolerance = Duration(milliseconds: 400);

class SpeechVadConfig {
  const SpeechVadConfig({
    this.speechThreshold = 0.5,
    this.negativeSpeechThreshold = 0.35,
    this.minSpeechDuration = const Duration(milliseconds: 96),
    this.minSilenceDuration = const Duration(milliseconds: 256),
    this.minSpeechEndSilenceDuration = const Duration(milliseconds: 1024),
    this.silenceReportInterval = const Duration(milliseconds: 200),
    this.maxQueuedFrames = 256,
  }) : assert(maxQueuedFrames > 0);

  final double speechThreshold;
  final double negativeSpeechThreshold;
  final Duration minSpeechDuration;

  /// 已确认语音段在结束前保留的静音尾部时长。
  final Duration minSpeechEndSilenceDuration;

  /// 未确认候选语音被静音取消所需的时长。
  final Duration minSilenceDuration;
  final Duration silenceReportInterval;
  final int maxQueuedFrames;

  int get minSpeechFrames => _framesFor(minSpeechDuration);
  int get minSilenceFrames => _framesFor(minSilenceDuration);
  int get minSpeechEndSilenceFrames => _framesFor(minSpeechEndSilenceDuration);

  int _framesFor(Duration duration) {
    if (duration <= Duration.zero) return 1;
    return (duration.inMicroseconds / _frameDuration.inMicroseconds).ceil();
  }

  static const _frameDuration = Duration(milliseconds: 32);
}

/// 将 Silero VAD v6 事件映射为学习录音控制器使用的事件。
class SpeechVadPipeline {
  SpeechVadPipeline({
    required this.promptId,
    SpeechAudioBuffer? buffers,
    this.config = const SpeechVadConfig(),
    VadModel? model,
  }) : buffers = buffers ?? SpeechAudioBuffer(),
       _model = model ?? SileroVadModel();

  final String promptId;
  final SpeechAudioBuffer buffers;
  final SpeechVadConfig config;
  final VadModel _model;
  final StreamController<SpeechPracticeEvent> _events =
      StreamController<SpeechPracticeEvent>.broadcast();
  final Queue<SpeechAudioFrame> _frames = Queue<SpeechAudioFrame>();
  Uint8List _partial = Uint8List(0);
  Future<void>? _startFuture;
  Future<void>? _processingFuture;
  bool _acceptingInput = false;
  bool _initialized = false;
  bool _failed = false;
  bool _closed = false;
  bool _speaking = false;
  bool _hasDetectedSpeech = false;
  bool _loggedFirstAudioInput = false;
  bool _loggedFirstInference = false;
  int _speechFrames = 0;
  int _silenceFrames = 0;
  int _processedFrames = 0;
  int _candidateStartMs = 0;
  int? _firstSpeechMs;
  int? _lastSpeechEndMs;
  int _inputBytes = 0;

  int _positiveFrames = 0;
  int _lowProbabilityFrames = 0;
  int _uncertainFrames = 0;
  int _candidateCancellations = 0;
  int _confirmedSpeechSegments = 0;
  Duration _reportedSilence = Duration.zero;
  Duration _silenceDuration = Duration.zero;

  static const int _pcmFrameBytes = 1024;
  static const int _samplesPerFrame = 512;
  static const Duration _frameDuration = Duration(milliseconds: 32);

  Stream<SpeechPracticeEvent> get events => _events.stream;
  bool get isActive => _acceptingInput && !_closed;

  /// 只去掉首尾静音，保留中间停顿。按 PCM 位置计时，避免推理延迟影响边界。
  SpeechTrimRange? get trimRange {
    final first = _firstSpeechMs;
    final last = _lastSpeechEndMs;
    if (_failed || _closed || first == null || last == null) return null;
    const paddingMs = 300;
    final inputMs = _inputBytes ~/ 32; // 单声道 16 kHz、16 位。
    return (
      startMs: (first - paddingMs).clamp(0, inputMs),
      endMs: (last + paddingMs).clamp(0, inputMs),
      inputMs: inputMs,
    );
  }

  Future<void> start() {
    if (_startFuture != null) return _startFuture!;
    if (_closed) {
      return Future<void>.error(StateError('VAD pipeline is closed'));
    }
    _acceptingInput = true;
    return _startFuture = _initialize();
  }

  Future<void> _initialize() async {
    try {
      await _model.init();
      if (_closed) return;
      _model.reset();
      _initialized = true;
      AppLogger.log(
        'SileroVad',
        '模型就绪 promptId=$promptId model=v6.3 sampleRate=16000 '
            'frameSamples=$_samplesPerFrame frameMs=32 '
            'speechThreshold=${config.speechThreshold} '
            'silenceThreshold=${config.negativeSpeechThreshold} '
            'minSpeechFrames=${config.minSpeechFrames} '
            'minSilenceFrames=${config.minSilenceFrames} '
            'minSpeechEndSilenceFrames=${config.minSpeechEndSilenceFrames} '
            'preRollFrames=${buffers.preRollFrameCapacity} '
            'maxQueuedFrames=${config.maxQueuedFrames}',
      );
      _scheduleProcessing();
    } catch (error, stackTrace) {
      _acceptingInput = false;
      _failed = true;
      AppLogger.log(
        'SileroVad',
        '模型初始化失败 promptId=$promptId error=$error '
            'stack=${_shortStackTrace(stackTrace)}',
      );
      if (!_closed) {
        _emit(
          SpeechPracticeEventType.error,
          errorMessage: 'Silero VAD 初始化失败: $error',
        );
      }
      rethrow;
    }
  }

  void addPcm(Uint8List bytes) {
    if (!_acceptingInput || _closed || bytes.isEmpty) return;
    _inputBytes += bytes.length;
    if (!_loggedFirstAudioInput) {
      _loggedFirstAudioInput = true;
      AppLogger.log(
        'SileroVad',
        '收到首批录音 PCM promptId=$promptId bytes=${bytes.length} '
            'format=PCM_S16LE sampleRate=16000 channels=1',
      );
    }
    final combined = Uint8List(_partial.length + bytes.length)
      ..setRange(0, _partial.length, _partial)
      ..setRange(_partial.length, _partial.length + bytes.length, bytes);
    var offset = 0;
    while (combined.length - offset >= _pcmFrameBytes) {
      if (_frames.length >= config.maxQueuedFrames) {
        _fail(
          'VAD 推理队列已满 queuedFrames=${_frames.length} '
          'maxQueuedFrames=${config.maxQueuedFrames}，停止处理音频',
        );
        _partial = Uint8List(0);
        return;
      }
      final frameBytes = Uint8List.sublistView(
        combined,
        offset,
        offset + _pcmFrameBytes,
      );
      _frames.addLast(SpeechAudioFrame(frameBytes));
      offset += _pcmFrameBytes;
    }
    _partial = Uint8List.fromList(combined.sublist(offset));
    _scheduleProcessing();
  }

  /// 等待当前录音帧完成推理，再将属于已确认语音的末尾 PCM 交给 ASR。
  Future<void> drain() async {
    if (_closed || _failed) return;
    try {
      await _startFuture;
    } catch (_) {
      // 初始化失败已记录并通知控制器，不能继续等待未消费的队列。
      if (!_failed) rethrow;
      return;
    }
    while (!_closed &&
        !_failed &&
        (_processingFuture != null || _frames.isNotEmpty)) {
      await _processingFuture;
      _scheduleProcessing();
    }
    if (_acceptingInput && _speaking && _partial.isNotEmpty) {
      try {
        buffers.addPending(SpeechAudioFrame(_partial));
        _drainPending();
      } on StateError catch (error) {
        AppLogger.log(
          'SileroVad',
          '录音结束时交付末尾音频失败 promptId=$promptId '
              'partialBytes=${_partial.length} 原因=${error.message}',
        );
        _emit(SpeechPracticeEventType.error, errorMessage: error.message);
      }
    }
    _partial = Uint8List(0);
  }

  Future<void> dispose() async {
    if (_closed) return;
    _closed = true;
    _acceptingInput = false;
    await _startFuture?.catchError((Object _) {});
    await _processingFuture;
    await _model.dispose();
    if (_loggedFirstAudioInput) {
      AppLogger.log(
        'SileroVad',
        'VAD 会话结束 promptId=$promptId processedFrames=$_processedFrames '
            'positiveFrames=$_positiveFrames '
            'lowProbabilityFrames=$_lowProbabilityFrames '
            'uncertainFrames=$_uncertainFrames '
            'candidateCancellations=$_candidateCancellations '
            'confirmedSegments=$_confirmedSpeechSegments failed=$_failed',
      );
    }
    buffers.clear();
    _frames.clear();
    _partial = Uint8List(0);
    await _events.close();
  }

  void _scheduleProcessing() {
    if (_closed ||
        !_acceptingInput ||
        !_initialized ||
        _processingFuture != null ||
        _frames.isEmpty) {
      return;
    }
    _processingFuture = _processFrames().whenComplete(() {
      _processingFuture = null;
      if (!_closed && _frames.isNotEmpty) _scheduleProcessing();
    });
  }

  Future<void> _processFrames() async {
    await _startFuture;
    while (!_closed && _acceptingInput && _frames.isNotEmpty) {
      final frame = _frames.removeFirst();
      try {
        final probability = await _model.predict(_toFloat32(frame.bytes));
        if (_closed || !_acceptingInput) return;
        _processedFrames++;
        if (probability >= config.speechThreshold) {
          _positiveFrames++;
        } else if (probability < config.negativeSpeechThreshold) {
          _lowProbabilityFrames++;
        } else {
          _uncertainFrames++;
        }
        if (!_loggedFirstInference) {
          _loggedFirstInference = true;
          AppLogger.log(
            'SileroVad',
            '首帧推理正常 promptId=$promptId probability=${probability.toStringAsFixed(3)} '
                'classification=${_classification(probability)}',
          );
        }
        _processFrame(frame, probability);
      } catch (error, stackTrace) {
        _fail(
          'Silero VAD 推理失败: $error '
          'stack=${_shortStackTrace(stackTrace)}',
        );
        return;
      }
    }
  }

  void _processFrame(SpeechAudioFrame frame, double probability) {
    try {
      final endMs = _processedFrames * _frameDuration.inMilliseconds;
      if (!_speaking) {
        buffers.addPreRoll(frame);
        if (probability >= config.speechThreshold) {
          if (_speechFrames == 0) {
            _candidateStartMs = endMs - _frameDuration.inMilliseconds;
            AppLogger.log(
              'SileroVad',
              '检测到候选语音 promptId=$promptId '
                  'probability=${probability.toStringAsFixed(3)} '
                  'positiveThreshold=${config.speechThreshold}',
            );
          }
          _speechFrames++;
          _silenceFrames = 0;
        } else if (probability < config.negativeSpeechThreshold) {
          _silenceFrames++;
          if (_silenceFrames >= config.minSilenceFrames) {
            // 候选片段在确认人声前已积累足够低概率帧，丢弃这次候选。
            if (_speechFrames > 0) {
              _candidateCancellations++;
              AppLogger.log(
                'SileroVad',
                '候选语音取消 promptId=$promptId '
                    'positiveFrames=$_speechFrames '
                    'lowProbabilityFrames=$_silenceFrames '
                    'negativeThreshold=${config.negativeSpeechThreshold}',
              );
            }
            _speechFrames = 0;
            _silenceFrames = 0;
          }
        }
        if (_speechFrames >= config.minSpeechFrames) {
          _firstSpeechMs ??= _candidateStartMs;
          _lastSpeechEndMs = endMs;
          _speaking = true;
          _hasDetectedSpeech = true;
          _confirmedSpeechSegments++;
          _silenceFrames = 0;
          final preRollBytes = buffers.preRollBytes;
          final preRollFrames = preRollBytes ~/ _pcmFrameBytes;
          buffers.flushPreRollToPending();
          _drainPending();
          _emit(SpeechPracticeEventType.speechStarted);
          AppLogger.log(
            'SileroVad',
            '确认语音并交付 ASR promptId=$promptId '
                'positiveFrames=$_speechFrames '
                'preRollFrames=$preRollFrames '
                'preRollMs=${preRollFrames * _frameDuration.inMilliseconds} '
                'audioBytes=$preRollBytes',
          );
        }
        _updateSilence(probability);
        return;
      }

      if (probability >= config.negativeSpeechThreshold) {
        _lastSpeechEndMs = endMs;
      }
      buffers.addPending(frame);
      _drainPending();
      if (probability >= config.speechThreshold) {
        _silenceFrames = 0;
        _updateSilence(probability);
      } else if (probability < config.negativeSpeechThreshold) {
        _silenceFrames++;
        _updateSilence(probability);
        if (_silenceFrames >= config.minSpeechEndSilenceFrames) {
          _speaking = false;
          final lowProbabilityFrames = _silenceFrames;
          _speechFrames = 0;
          _silenceFrames = 0;
          AppLogger.log(
            'SileroVad',
            '语音段结束 promptId=$promptId '
                'lowProbabilityFrames=$lowProbabilityFrames '
                'accumulatedSilenceMs=${lowProbabilityFrames * _frameDuration.inMilliseconds} '
                'negativeThreshold=${config.negativeSpeechThreshold}',
          );
        }
      } else {
        // 中间概率既不算明确人声，也不增加静音帧数；保留已有计数。
        _updateSilence(probability);
      }
    } on StateError catch (error) {
      _fail(error.message);
    }
  }

  void _updateSilence(double probability) {
    if (!_hasDetectedSpeech || probability >= config.negativeSpeechThreshold) {
      if (_reportedSilence > Duration.zero) {
        _reportedSilence = Duration.zero;
        _silenceDuration = Duration.zero;
        _emit(
          SpeechPracticeEventType.silenceProgress,
          silenceDuration: Duration.zero,
        );
      }
      return;
    }
    _silenceDuration += _frameDuration;
    final silence = _silenceDuration;
    if (silence - _reportedSilence >= config.silenceReportInterval ||
        _reportedSilence == Duration.zero) {
      _reportedSilence = silence;
      _emit(SpeechPracticeEventType.silenceProgress, silenceDuration: silence);
    }
  }

  Float32List _toFloat32(Uint8List bytes) {
    if (bytes.length != _pcmFrameBytes) {
      throw ArgumentError.value(
        bytes.length,
        'bytes.length',
        'Expected 1024 PCM bytes',
      );
    }
    final data = ByteData.sublistView(bytes);
    return Float32List.fromList(
      List<double>.generate(
        _samplesPerFrame,
        (index) => data.getInt16(index * 2, Endian.little) / 32768.0,
        growable: false,
      ),
    );
  }

  void _drainPending() {
    SpeechAudioFrame? frame;
    while ((frame = buffers.takePending()) != null) {
      _events.add(
        SpeechPracticeEvent(
          type: SpeechPracticeEventType.realtimeAudioChunk,
          promptId: promptId,
          audioChunk: frame!.bytes,
        ),
      );
    }
  }

  void _fail(String message) {
    if (_closed || _failed) return;
    final queuedFrames = _frames.length;
    final partialBytes = _partial.length;
    _failed = true;
    _acceptingInput = false;
    _frames.clear();
    _partial = Uint8List(0);
    AppLogger.log(
      'SileroVad',
      '处理失败 promptId=$promptId 原因=$message '
          'processedFrames=$_processedFrames droppedQueuedFrames=$queuedFrames '
          'partialBytes=$partialBytes speaking=$_speaking',
    );
    _emit(SpeechPracticeEventType.error, errorMessage: message);
  }

  String _classification(double probability) {
    if (probability >= config.speechThreshold) return 'speech';
    if (probability < config.negativeSpeechThreshold) return 'silence';
    return 'uncertain';
  }

  String _shortStackTrace(StackTrace stackTrace) =>
      stackTrace.toString().split('\n').take(4).join(' <- ');

  void _emit(
    SpeechPracticeEventType type, {
    String? errorMessage,
    Duration? silenceDuration,
  }) {
    if (_closed) return;
    _events.add(
      SpeechPracticeEvent(
        type: type,
        promptId: promptId,
        errorMessage: errorMessage,
        silenceDuration: silenceDuration,
      ),
    );
  }
}
