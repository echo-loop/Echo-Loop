import 'dart:typed_data';

import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/speech_vad_pipeline.dart';
import 'package:echo_loop/services/vad_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('VAD applies accumulated speech and silence confirmation', (
    _,
  ) async {
    final probabilities = <double>[
      0.8,
      0.1,
      0.8,
      0.42,
      0.9,
      ...List<double>.filled(4, 0.1),
      0.42,
      ...List<double>.filled(4, 0.1),
      0.42,
      // 已确认语音需累计 32 帧静音才结束，中间概率不清零也不计入。
      ...List<double>.filled(24, 0.1),
      0.1, // 分段后的静音不再送往实时转录。
    ];
    final pipeline = SpeechVadPipeline(
      promptId: 'state-machine-integration',
      model: _SequenceVadModel(probabilities),
    );
    final events = <SpeechPracticeEvent>[];
    final subscription = pipeline.events.listen(events.add);

    await pipeline.start();
    pipeline.addPcm(Uint8List(1024 * probabilities.length));
    await pipeline.drain();
    await Future<void>.delayed(Duration.zero);

    try {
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
        hasLength(39),
      );
      // 文件仅保留到最后一帧不确定语音之后 300ms，不包含整段判停等待时间。
      expect(pipeline.trimRange, (startMs: 0, endMs: 780, inputMs: 1280));
    } finally {
      await subscription.cancel();
      await pipeline.dispose();
    }
  });
}

class _SequenceVadModel implements VadModel {
  _SequenceVadModel(this._probabilities);

  final List<double> _probabilities;
  int _index = 0;

  @override
  Future<void> init() async {}

  @override
  Future<double> predict(Float32List frame) async {
    expect(frame, hasLength(512));
    return _probabilities[_index++];
  }

  @override
  void reset() {
    _index = 0;
  }

  @override
  Future<void> dispose() async {}
}
