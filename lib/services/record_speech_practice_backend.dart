/// 基于 `record` 插件的跨平台录音后端。
///
/// 插件只负责采集 PCM；回放增益、WAV 写入、裁剪和诊断统一在 Dart 侧完成，
/// 各平台行为一致，也不需要维护原生录音代码。
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

import '../models/speech_practice_models.dart';
import 'app_logger.dart';
import 'speech_practice_platform.dart';
import 'wav_recording_file.dart';

/// VAD 与实时识别要求的采样率。
const _streamSampleRate = 16000;

/// 录音临时文件所在的子目录名，供清理服务识别。
const speechRecordingDirectoryName = 'speech_recordings';

/// 录音临时文件目录；调用方负责创建。
Future<Directory> speechRecordingDirectory() async => Directory(
  p.join((await getTemporaryDirectory()).path, speechRecordingDirectoryName),
);

/// 基于 `record` 插件的录音后端。
class RecordSpeechPracticeBackend implements SpeechPracticeBackend {
  RecordSpeechPracticeBackend({
    AudioRecorder Function()? createRecorder,
    Future<Directory> Function()? resolveDirectory,
    @visibleForTesting bool? isSupported,
  }) : _createRecorder = createRecorder ?? AudioRecorder.new,
       _resolveDirectory = resolveDirectory ?? speechRecordingDirectory,
       isSupported = isSupported ?? _isPlatformSupported;

  static const _logTag = 'SpeechRecorder';

  /// 停止采集的等待上限；设备异常时用已收到的音频收尾，不让页面一直等待。
  static const _stopTimeout = Duration(seconds: 3);

  final AudioRecorder Function() _createRecorder;
  final Future<Directory> Function() _resolveDirectory;
  final StreamController<SpeechPracticeEvent> _events =
      StreamController<SpeechPracticeEvent>.broadcast();

  AudioRecorder? _recorder;
  _CaptureSession? _session;
  bool _ownsIosAudioSession = false;

  /// 所有操作按调用顺序执行，避免上一轮释放与下一轮启动交错。
  Future<void> _tail = Future<void>.value();

  @override
  final bool isSupported;

  static bool get _isPlatformSupported =>
      !kIsWeb &&
      (Platform.isIOS ||
          Platform.isMacOS ||
          Platform.isAndroid ||
          Platform.isWindows);

  @override
  Stream<SpeechPracticeEvent> get events => _events.stream;

  /// 插件只区分是否已授权，未授权时统一返回 notDetermined，由 [requestPermissions]
  /// 得出最终结果。Windows 没有查询接口，系统关闭麦克风时在启动录音时报错。
  @override
  Future<SpeechPracticePermissionState> getPermissionStatus() => _permission(
    request: false,
    otherwise: SpeechPracticePermissionStatus.notDetermined,
  );

  @override
  Future<SpeechPracticePermissionState> requestPermissions() => _permission(
    request: true,
    otherwise: SpeechPracticePermissionStatus.denied,
  );

  Future<SpeechPracticePermissionState> _permission({
    required bool request,
    required SpeechPracticePermissionStatus otherwise,
  }) => _serialized('permission', () async {
    // 仅查询权限时用临时实例，不占用录音会话。
    final active = _recorder;
    final recorder = active ?? _createRecorder();
    try {
      final isGranted = await recorder.hasPermission(request: request);
      return SpeechPracticePermissionState(
        microphone: isGranted
            ? SpeechPracticePermissionStatus.granted
            : otherwise,
        speech: SpeechPracticePermissionStatus.granted,
      );
    } finally {
      if (active == null) await recorder.dispose();
    }
  });

  @override
  Future<void> warmup({String locale = 'en-US'}) =>
      _serialized('warmup', () async {
        await _prepareRecorder();
      });

  @override
  Future<String> startSession({
    required String promptId,
    String locale = 'en-US',
    bool streamAudio = false,
  }) => _serialized('start', () async {
    if (_session != null) {
      throw const SpeechPracticePlatformException(
        'invalidState',
        'A recording is already active',
      );
    }
    final recorder = await _prepareRecorder();
    final sampleRate = _captureSampleRate;
    final directory = await _resolveDirectory();
    final name = promptId.replaceAll(RegExp('[^A-Za-z0-9_-]'), '-');
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final writer = await WavRecordingWriter.create(
      File(p.join(directory.path, '$name-$timestamp.wav')),
      sampleRate: sampleRate,
    );
    final session = _CaptureSession(
      promptId: promptId,
      writer: writer,
      emit: streamAudio ? _events.add : null,
      onFailure: (message) => _events.add(
        SpeechPracticeEvent(
          type: SpeechPracticeEventType.error,
          promptId: promptId,
          errorCode: 'recordingFailed',
          errorMessage: message,
        ),
      ),
    );
    try {
      await recorder.setOnConfigChanged(session.updateConfig);
      session.listenForStop(recorder.onStopped());
      session.listen(await recorder.startStream(_recordConfig(sampleRate)));
    } catch (_) {
      await session.discard();
      rethrow;
    }
    _session = session;
    AppLogger.log(
      _logTag,
      '录音已启动 promptId=$promptId sampleRate=$sampleRate '
      'streamAudio=$streamAudio file=${p.basename(writer.file.path)}',
    );
    return writer.file.path;
  });

  @override
  Future<SpeechPracticeStopResult> stopSession() => _serialized(
    'stop',
    () async {
      final session = _session;
      if (session == null) {
        throw const SpeechPracticePlatformException(
          'invalidState',
          'No active recording',
        );
      }
      _session = null;
      session.isStopping = true;
      var isStopTimedOut = false;
      try {
        await _recorder?.stop().timeout(_stopTimeout);
        await session.captureDone.timeout(_stopTimeout);
      } on TimeoutException {
        isStopTimedOut = true;
      } finally {
        await session.finish();
      }
      final diagnostics = '${session.diagnostics} stopTimedOut=$isStopTimedOut';
      final failure = session.failure;
      if (session.writer.durationMs == 0 && failure != null) {
        AppLogger.log(_logTag, '录音没有收到音频 $diagnostics');
        await deleteRecording(session.writer.file.path);
        throw SpeechPracticePlatformException('recordingFailed', failure);
      }
      _events.add(
        SpeechPracticeEvent(
          type: SpeechPracticeEventType.finalTranscriptReady,
          promptId: session.promptId,
          transcript: '',
        ),
      );
      return SpeechPracticeStopResult(
        filePath: session.writer.file.path,
        diagnostics: diagnostics,
      );
    },
  );

  @override
  Future<String> trimRecording(String filePath, SpeechTrimRange range) =>
      _serialized('trim', () => trimWavRecording(File(filePath), range));

  @override
  Future<void> cancelSession() => _serialized('cancel', _cancelActiveSession);

  @override
  Future<void> deleteRecording(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) await file.delete();
  }

  @override
  Future<void> shutdown() => _serialized('shutdown', () async {
    await _cancelActiveSession();
    final recorder = _recorder;
    _recorder = null;
    try {
      await recorder?.dispose();
    } finally {
      await _restorePlaybackSession();
    }
  });

  Future<void> _cancelActiveSession() async {
    final session = _session;
    if (session == null) return;
    _session = null;
    session.isStopping = true;
    try {
      await _recorder?.cancel().timeout(_stopTimeout);
    } on TimeoutException {
      AppLogger.log(_logTag, '取消录音超时 promptId=${session.promptId}');
    } finally {
      await session.discard();
    }
  }

  Future<AudioRecorder> _prepareRecorder() async {
    await _activateRecordingSession();
    return _recorder ??= _createRecorder();
  }

  /// iOS 由应用统一管理音频会话：录音时允许外放，结束后恢复播放配置，
  /// 不让插件改动播放器正在使用的会话。
  Future<void> _activateRecordingSession() async {
    if (!Platform.isIOS || _ownsIosAudioSession) return;
    final recorder = _recorder ??= _createRecorder();
    await recorder.ios?.manageAudioSession(false);
    final session = await AudioSession.instance;
    await session.configure(
      const AudioSessionConfiguration(
        avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
        avAudioSessionCategoryOptions: _recordingCategoryOptions,
        avAudioSessionMode: AVAudioSessionMode.spokenAudio,
      ),
    );
    _ownsIosAudioSession = true;
    await session.setActive(true);
  }

  Future<void> _restorePlaybackSession() async {
    if (!_ownsIosAudioSession) return;
    _ownsIosAudioSession = false;
    try {
      final session = await AudioSession.instance;
      await session.configure(
        const AudioSessionConfiguration.speech().copyWith(
          avAudioSessionCategoryOptions:
              AVAudioSessionCategoryOptions.duckOthers,
        ),
      );
      await session.setActive(true);
    } on PlatformException catch (error) {
      // 播放器启动时会再次激活会话，这里失败不影响录音结果。
      AppLogger.log(_logTag, '恢复播放会话失败 code=${error.code}');
    }
  }

  /// Android 的语音识别音源原生支持 16 kHz。其他平台按硬件常用的 48 kHz 采集，
  /// 避免 iOS 会话的首选采样率被改低后影响后续播放。
  int get _captureSampleRate => Platform.isAndroid ? _streamSampleRate : 48000;

  RecordConfig _recordConfig(int sampleRate) => RecordConfig(
    encoder: AudioEncoder.pcm16bits,
    sampleRate: sampleRate,
    numChannels: 1,
    // 录音前播放器已停止，不参与音频焦点，也不切换蓝牙通话通道。
    audioInterruption: AudioInterruptionMode.none,
    audioRouteChange: AudioRouteChangeMode.follow,
    androidConfig: const AndroidRecordConfig(
      audioSource: AndroidAudioSource.voiceRecognition,
      manageBluetooth: false,
    ),
    // Android 按字节计，其他平台按帧计，均为 1024 帧；Windows 忽略此项。
    streamBufferSize: Platform.isAndroid ? 2048 : 1024,
  );

  Future<T> _serialized<T>(String operation, Future<T> Function() run) {
    if (!isSupported) {
      return Future<T>.error(
        const SpeechPracticePlatformException(
          'notAvailable',
          'Speech practice is not supported on this platform',
        ),
      );
    }
    final result = _tail.then((_) => _guard(operation, run));
    _tail = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  /// 把插件和文件错误统一成录音异常，并保留平台错误码供排查。
  Future<T> _guard<T>(String operation, Future<T> Function() run) async {
    try {
      return await run();
    } on PlatformException catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        '$operation 失败 code=${error.code} details=${error.details} '
        'message=${error.message}',
      );
      Error.throwWithStackTrace(
        SpeechPracticePlatformException(
          // Windows 在隐私设置中关闭麦克风时返回 E_ACCESSDENIED。
          error.details == '0x80070005'
              ? 'permissionDenied'
              : 'recordingFailed',
          error.message ?? 'Unknown platform error',
        ),
        stackTrace,
      );
    } on MissingPluginException catch (error, stackTrace) {
      Error.throwWithStackTrace(
        SpeechPracticePlatformException('notAvailable', '$error'),
        stackTrace,
      );
    } on FileSystemException catch (error, stackTrace) {
      AppLogger.log(_logTag, '$operation 失败 error=$error');
      Error.throwWithStackTrace(
        SpeechPracticePlatformException('recordingFailed', error.message),
        stackTrace,
      );
    }
  }
}

/// playAndRecord 默认走听筒，需显式外放；duckOthers 与播放配置保持一致。
const _recordingCategoryOptions = AVAudioSessionCategoryOptions(
  0x2 | 0x8, // duckOthers | defaultToSpeaker
);

/// 一次采集的数据流、文件与统计。
class _CaptureSession {
  _CaptureSession({
    required this.promptId,
    required this.writer,
    required this.emit,
    required this.onFailure,
  }) : _downsampler = _Downsampler(writer.sampleRate ~/ _streamSampleRate);

  final String promptId;
  final WavRecordingWriter writer;

  /// 实时音频的接收方；为 null 时只写文件。
  final void Function(SpeechPracticeEvent event)? emit;
  final void Function(String message) onFailure;
  final _Downsampler _downsampler;
  final Stopwatch _elapsed = Stopwatch()..start();
  final Completer<void> _captureDone = Completer<void>();
  StreamSubscription<Uint8List>? _audioSub;
  StreamSubscription<RecordStop>? _stopSub;
  int _channels = 1;
  Uint8List _remainder = Uint8List(0);
  int _chunkCount = 0;
  int? _firstChunkMs;

  /// 首个采集错误；录音可继续用已收到的音频收尾。
  String? failure;

  /// 应用已主动停止，此后插件报告的结束不算异常。
  bool isStopping = false;

  /// 采集流已结束，之后不会再有音频。
  Future<void> get captureDone => _captureDone.future;

  /// 本次采集的统计，不包含录音内容。
  String get diagnostics =>
      'sampleRate=${writer.sampleRate} inputChannels=$_channels chunks=$_chunkCount '
      'firstChunkMs=${_firstChunkMs ?? -1} peak=${writer.peak} '
      'writtenDurationMs=${writer.durationMs} '
      'captureElapsedMs=${_elapsed.elapsedMilliseconds} '
      'failure=${failure ?? 'none'}';

  void listen(Stream<Uint8List> audio) {
    _audioSub = audio.listen(
      _handleAudio,
      onError: (Object error) => _fail('$error'),
      onDone: () {
        if (!_captureDone.isCompleted) _captureDone.complete();
      },
    );
  }

  void listenForStop(Stream<RecordStop> stops) {
    _stopSub = stops.listen((stop) {
      if (isStopping) return;
      _fail('采集意外结束 reason=${stop.reason.name} error=${stop.error}');
    });
  }

  /// 插件仅在实际格式偏离请求或输入设备变化时通知。
  void updateConfig(RecordConfig config) {
    if (config.sampleRate != writer.sampleRate ||
        config.encoder != AudioEncoder.pcm16bits ||
        (config.numChannels != 1 && config.numChannels != 2)) {
      _fail(
        '不支持的采集格式 sampleRate=${config.sampleRate} '
        'channels=${config.numChannels} encoder=${config.encoder.name}',
      );
      return;
    }
    if (_channels == config.numChannels) return;
    _channels = config.numChannels;
    // 切换输入时不能把旧设备的半帧拼到新设备上。
    _remainder = Uint8List(0);
    AppLogger.log(
      RecordSpeechPracticeBackend._logTag,
      '采集声道变更 inputChannels=$_channels outputChannels=1',
    );
  }

  /// 先按完整帧合并左右声道，确保文件、语音检测和识别使用同一时间轴。
  Uint8List _toMono(Uint8List bytes) {
    if (_remainder.isNotEmpty) {
      bytes = Uint8List.fromList([..._remainder, ...bytes]);
    }
    final end = bytes.length - bytes.length % (2 * _channels);
    if (end != bytes.length || _remainder.isNotEmpty) {
      _remainder = bytes.sublist(end);
    }
    if (_channels == 1) {
      return end == bytes.length ? bytes : Uint8List.sublistView(bytes, 0, end);
    }
    final input = ByteData.sublistView(bytes);
    final mono = ByteData(end ~/ 2);
    for (var offset = 0; offset < end; offset += 4) {
      final left = input.getInt16(offset, Endian.little);
      final right = input.getInt16(offset + 2, Endian.little);
      mono.setInt16(offset ~/ 2, (left + right) ~/ 2, Endian.little);
    }
    return mono.buffer.asUint8List();
  }

  void _handleAudio(Uint8List bytes) {
    if (failure != null) return;
    final pcm = _toMono(bytes);
    if (pcm.isEmpty) return;
    _firstChunkMs ??= _elapsed.elapsedMilliseconds;
    _chunkCount += 1;
    writer.add(pcm);
    final emit = this.emit;
    if (emit == null) return;
    final streamed = _downsampler.convert(pcm);
    if (streamed.isEmpty) return;
    emit(
      SpeechPracticeEvent(
        type: SpeechPracticeEventType.realtimeAudioChunk,
        promptId: promptId,
        audioChunk: streamed,
      ),
    );
  }

  void _fail(String message) {
    if (failure != null) return;
    failure = message;
    AppLogger.log(
      RecordSpeechPracticeBackend._logTag,
      '采集异常 promptId=$promptId $message',
    );
    onFailure(message);
  }

  Future<void> finish() async {
    _elapsed.stop();
    await _audioSub?.cancel();
    await _stopSub?.cancel();
    await writer.close();
  }

  /// 放弃本次录音并删除文件。
  Future<void> discard() async {
    try {
      await finish();
    } finally {
      if (await writer.file.exists()) await writer.file.delete();
    }
  }
}

/// 按整数倍把单声道 PCM16 降采样，取每组平均值；余下的采样留到下一块。
class _Downsampler {
  _Downsampler(this._factor);

  final int _factor;
  int _sum = 0;
  int _count = 0;

  Uint8List convert(Uint8List pcm) {
    if (_factor == 1) return pcm;
    final input = ByteData.sublistView(pcm);
    final sampleCount = pcm.lengthInBytes ~/ 2;
    final output = ByteData((_count + sampleCount) ~/ _factor * 2);
    var offset = 0;
    for (var i = 0; i < sampleCount; i++) {
      _sum += input.getInt16(i * 2, Endian.little);
      _count += 1;
      if (_count < _factor) continue;
      output.setInt16(offset, _sum ~/ _factor, Endian.little);
      offset += 2;
      _sum = 0;
      _count = 0;
    }
    return output.buffer.asUint8List();
  }
}
