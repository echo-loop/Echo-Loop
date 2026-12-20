import 'dart:typed_data';

import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/speech_audio_buffer.dart';
import 'package:echo_loop/services/speech_vad_pipeline.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/services/vad_model.dart';

void main() {
  test('以候选首帧和末段结束位置裁剪，保留中间停顿，忽略孤立噪声', () async {
    final probabilities = [
      0.9,
      ...List<double>.filled(19, 0),
      0.8,
      0.42,
      0.9,
      0.9,
      ...List<double>.filled(40, 0),
      0.9,
      0.9,
      0.9,
      0.4,
      ...List<double>.filled(40, 0),
      0.9,
    ];
    final pipeline = SpeechVadPipeline(
      promptId: 'segments',
      model: _FakeSpeechVadModel(probabilities),
    );
    addTearDown(pipeline.dispose);
    await pipeline.start();
    final bytes = Uint8List(1024 * probabilities.length);
    pipeline.addPcm(Uint8List.sublistView(bytes, 0, 735));
    pipeline.addPcm(Uint8List.sublistView(bytes, 735));
    await pipeline.drain();
    expect(pipeline.trimRange, (startMs: 340, endMs: 2476, inputMs: 3488));
  });

  test('手动停止时保留不满一帧的尾音，未确认语音不裁剪', () async {
    final pipeline = SpeechVadPipeline(
      promptId: 'manual',
      model: _FakeSpeechVadModel([0.9, 0.9, 0.9]),
    );
    addTearDown(pipeline.dispose);
    await pipeline.start();
    pipeline.addPcm(Uint8List(2048));
    await pipeline.drain();
    expect(pipeline.trimRange, isNull);
    pipeline.addPcm(Uint8List(1024 + 320));
    await pipeline.drain();
    expect(pipeline.trimRange, (startMs: 0, endMs: 106, inputMs: 106));
  });

  test('VAD config uses 3 speech frames and 8 silence frames by default', () {
    const config = SpeechVadConfig();

    expect(config.speechThreshold, 0.5);
    expect(config.negativeSpeechThreshold, 0.35);
    expect(config.minSpeechFrames, 3);
    expect(config.minSilenceFrames, 8);
    expect(config.minSpeechEndSilenceFrames, 32);
  });

  test('custom durations round up to complete 32 ms frames', () {
    const config = SpeechVadConfig(
      minSpeechDuration: Duration(milliseconds: 65),
      minSilenceDuration: Duration(milliseconds: 257),
    );

    expect(config.minSpeechFrames, 3);
    expect(config.minSilenceFrames, 9);
  });

  test(
    'fails explicitly when inference falls behind the bounded queue',
    () async {
      final model = _FakeSpeechVadModel([0.9, ...List<double>.filled(300, 0)]);
      final pipeline = SpeechVadPipeline(
        promptId: 'overflow',
        model: model,
        config: const SpeechVadConfig(maxQueuedFrames: 2),
      );
      final events = <SpeechPracticeEvent>[];
      final subscription = pipeline.events.listen(events.add);
      await pipeline.start();

      pipeline.addPcm(Uint8List(1024 * 3));
      await pipeline.drain();

      expect(
        events.where((event) => event.type == SpeechPracticeEventType.error),
        hasLength(1),
      );
      expect(
        events.where(
          (event) =>
              event.type == SpeechPracticeEventType.speechStarted ||
              event.type == SpeechPracticeEventType.realtimeAudioChunk,
        ),
        isEmpty,
      );
      expect(pipeline.isActive, isFalse);
      await subscription.cancel();
      await pipeline.dispose();
    },
  );

  test(
    'confirms speech, retains segment silence and filters long silence',
    () async {
      final model = _FakeSpeechVadModel([
        0.7,
        0.8,
        0.9,
        ...List<double>.filled(32, 0.1),
        ...List<double>.filled(5, 0.05),
      ]);
      final pipeline = SpeechVadPipeline(promptId: 'test', model: model);
      final events = <SpeechPracticeEvent>[];
      final subscription = pipeline.events.listen(events.add);
      await pipeline.start();

      pipeline.addPcm(Uint8List(1024 * 40));
      await pipeline.drain();

      expect(
        events.where(
          (event) => event.type == SpeechPracticeEventType.speechStarted,
        ),
        hasLength(1),
      );
      final chunks = events
          .where(
            (event) => event.type == SpeechPracticeEventType.realtimeAudioChunk,
          )
          .toList();
      expect(chunks, hasLength(35));
      expect(chunks.every((event) => event.audioChunk!.length == 1024), isTrue);
      expect(
        events
            .where(
              (event) => event.type == SpeechPracticeEventType.silenceProgress,
            )
            .map((event) => event.silenceDuration)
            .whereType<Duration>()
            .any((duration) => duration >= const Duration(milliseconds: 256)),
        isTrue,
      );
      expect(model.maximumConcurrentPredictions, 1);
      await subscription.cancel();
      await pipeline.dispose();
      expect(model.wasDisposed, isTrue);
    },
  );

  test(
    'accumulates positive frames within a candidate speech segment',
    () async {
      final model = _FakeSpeechVadModel([0.8, 0.1, 0.8, 0.42, 0.9]);
      final pipeline = SpeechVadPipeline(promptId: 'candidate', model: model);
      final events = <SpeechPracticeEvent>[];
      final subscription = pipeline.events.listen(events.add);
      await pipeline.start();

      pipeline.addPcm(Uint8List(1024 * 5));
      await pipeline.drain();
      await Future<void>.delayed(Duration.zero);

      expect(
        events.where(
          (event) => event.type == SpeechPracticeEventType.speechStarted,
        ),
        hasLength(1),
      );
      expect(
        events.where(
          (event) => event.type == SpeechPracticeEventType.realtimeAudioChunk,
        ),
        hasLength(5),
      );
      await subscription.cancel();
      await pipeline.dispose();
    },
  );

  test(
    'resets an unconfirmed candidate after eight low-probability frames',
    () async {
      final model = _FakeSpeechVadModel([
        0.8,
        ...List<double>.filled(8, 0.1),
        0.8,
        0.8,
      ]);
      final pipeline = SpeechVadPipeline(
        promptId: 'candidate-timeout',
        model: model,
      );
      final events = <SpeechPracticeEvent>[];
      final subscription = pipeline.events.listen(events.add);
      await pipeline.start();

      pipeline.addPcm(Uint8List(1024 * 11));
      await pipeline.drain();
      await Future<void>.delayed(Duration.zero);

      expect(
        events.where(
          (event) => event.type == SpeechPracticeEventType.speechStarted,
        ),
        isEmpty,
      );
      expect(
        events.where(
          (event) => event.type == SpeechPracticeEventType.realtimeAudioChunk,
        ),
        isEmpty,
      );
      await subscription.cancel();
      await pipeline.dispose();
    },
  );

  test('preserves silence count through middle-band frames', () async {
    final model = _FakeSpeechVadModel([
      0.8,
      0.8,
      0.8,
      ...List<double>.filled(4, 0.1),
      0.42,
      ...List<double>.filled(4, 0.1),
      0.42,
      0.1,
    ]);
    final pipeline = SpeechVadPipeline(
      promptId: 'silence-hysteresis',
      model: model,
      config: const SpeechVadConfig(
        minSpeechEndSilenceDuration: Duration(milliseconds: 256),
      ),
    );
    final events = <SpeechPracticeEvent>[];
    final subscription = pipeline.events.listen(events.add);
    await pipeline.start();

    pipeline.addPcm(Uint8List(1024 * 14));
    await pipeline.drain();
    await Future<void>.delayed(Duration.zero);

    // 第 8 个低概率帧结束语音段；其后的中间帧和低概率帧留在 pre-roll。
    expect(
      events.where(
        (event) => event.type == SpeechPracticeEventType.realtimeAudioChunk,
      ),
      hasLength(12),
    );
    expect(
      events
          .where(
            (event) => event.type == SpeechPracticeEventType.silenceProgress,
          )
          .map((event) => event.silenceDuration)
          .toList(),
      [
        const Duration(milliseconds: 32),
        Duration.zero,
        const Duration(milliseconds: 32),
        Duration.zero,
        const Duration(milliseconds: 32),
      ],
    );
    await subscription.cancel();
    await pipeline.dispose();
  });

  test('only a positive-threshold frame clears accumulated silence', () async {
    final model = _FakeSpeechVadModel([
      0.8,
      0.8,
      0.8,
      ...List<double>.filled(4, 0.1),
      0.42,
      0.5,
      ...List<double>.filled(7, 0.1),
      0.1,
      0.1,
    ]);
    final pipeline = SpeechVadPipeline(
      promptId: 'silence-reset',
      model: model,
      config: const SpeechVadConfig(
        minSpeechEndSilenceDuration: Duration(milliseconds: 256),
      ),
    );
    final events = <SpeechPracticeEvent>[];
    final subscription = pipeline.events.listen(events.add);
    await pipeline.start();

    pipeline.addPcm(Uint8List(1024 * 18));
    await pipeline.drain();
    await Future<void>.delayed(Duration.zero);

    // p=0.5 清零静音计数；第 8 个后续低概率帧结束语音段。
    expect(
      events.where(
        (event) => event.type == SpeechPracticeEventType.realtimeAudioChunk,
      ),
      hasLength(17),
    );
    await subscription.cancel();
    await pipeline.dispose();
  });

  test(
    'logs VAD input, state transitions, delivery and session summary',
    () async {
      AppLogger.instance.clear();
      final model = _FakeSpeechVadModel([
        0.8,
        ...List<double>.filled(8, 0.1),
        0.8,
        0.8,
        0.42,
        0.8,
        ...List<double>.filled(8, 0.1),
      ]);
      final pipeline = SpeechVadPipeline(
        promptId: 'diagnostics',
        model: model,
        config: const SpeechVadConfig(
          minSpeechEndSilenceDuration: Duration(milliseconds: 256),
        ),
      );
      final subscription = pipeline.events.listen((_) {});
      await pipeline.start();

      pipeline.addPcm(Uint8List(1024 * 21));
      await pipeline.drain();
      await subscription.cancel();
      await pipeline.dispose();

      final vadLogs = AppLogger.instance.entries
          .where((entry) => entry.tag == 'SileroVad')
          .map((entry) => entry.message)
          .toList();
      expect(vadLogs.any((message) => message.contains('收到首批录音 PCM')), isTrue);
      expect(vadLogs.any((message) => message.contains('首帧推理正常')), isTrue);
      expect(vadLogs.any((message) => message.contains('候选语音取消')), isTrue);
      expect(vadLogs.any((message) => message.contains('确认语音并交付 ASR')), isTrue);
      expect(vadLogs.any((message) => message.contains('语音段结束')), isTrue);
      expect(vadLogs.any((message) => message.contains('VAD 会话结束')), isTrue);
      AppLogger.instance.clear();
    },
  );

  test(
    'pre-roll shares frame references and keeps only the newest capacity',
    () {
      final buffers = SpeechAudioBuffer(preRollFrameCapacity: 2);
      final first = SpeechAudioFrame(Uint8List(1024));
      final second = SpeechAudioFrame(Uint8List(1024));
      final third = SpeechAudioFrame(Uint8List(1024));
      buffers
        ..addPreRoll(first)
        ..addPreRoll(second)
        ..addPreRoll(third)
        ..flushPreRollToPending();

      expect(buffers.takePending()!.bytes, same(second.bytes));
      expect(buffers.takePending()!.bytes, same(third.bytes));
      expect(buffers.takePending(), isNull);
    },
  );
}

class _FakeSpeechVadModel implements VadModel {
  _FakeSpeechVadModel(this._probabilities);

  final List<double> _probabilities;
  int _predictionIndex = 0;
  int _activePredictions = 0;
  int maximumConcurrentPredictions = 0;
  bool wasDisposed = false;

  @override
  Future<void> init() async {}

  @override
  Future<double> predict(Float32List frame) async {
    expect(frame, hasLength(512));
    _activePredictions++;
    if (_activePredictions > maximumConcurrentPredictions) {
      maximumConcurrentPredictions = _activePredictions;
    }
    await Future<void>.delayed(Duration.zero);
    _activePredictions--;
    if (_predictionIndex >= _probabilities.length) return 0;
    return _probabilities[_predictionIndex++];
  }

  @override
  void reset() {}

  @override
  Future<void> dispose() async {
    wasDisposed = true;
  }
}
