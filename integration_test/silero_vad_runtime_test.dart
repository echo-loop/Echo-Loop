import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_onnxruntime/flutter_onnxruntime.dart';
import 'package:echo_loop/services/silero_vad_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('bundled Silero VAD v6.3 loads and runs recurrent inference', (
    tester,
  ) async {
    final runtime = OnnxRuntime();
    // ignore: avoid_print
    print(
      'Available ONNX Runtime providers: ${await runtime.getAvailableProviders()}',
    );
    for (final threadCount in [1, 2, 4]) {
      final model = SileroVadModel(
        runtime: runtime,
        sessionOptions: OrtSessionOptions(
          intraOpNumThreads: threadCount,
          interOpNumThreads: 1,
        ),
      );
      await model.init();
      final frame = Float32List.fromList(
        List<double>.generate(
          512,
          (sample) => 0.1 * math.sin(2 * math.pi * 440 * sample / 16000),
          growable: false,
        ),
      );
      final latencies = <int>[];
      final probabilities = <double>[];
      try {
        model.reset();
        for (var index = 0; index < 64; index++) {
          final stopwatch = Stopwatch()..start();
          probabilities.add(await model.predict(frame));
          stopwatch.stop();
          latencies.add(stopwatch.elapsedMicroseconds);
        }
        model.reset();
        final replayedProbabilities = <double>[
          for (var index = 0; index < 64; index++) await model.predict(frame),
        ];
        expect(replayedProbabilities, probabilities);
      } finally {
        await model.dispose();
      }

      expect(probabilities, hasLength(64));
      expect(probabilities.every((value) => value >= 0 && value <= 1), isTrue);
      final sortedLatencies = [...latencies]..sort();
      final p95 = sortedLatencies[(sortedLatencies.length * 0.95).floor()];
      // 每种线程配置都连续推理 64 帧；耗时用于比较设备性能，不设跨设备硬阈值。
      // ignore: avoid_print
      print(
        'Silero VAD v6.3 threads=$threadCount '
        'mean=${latencies.reduce((a, b) => a + b) ~/ latencies.length}us '
        'p95=${p95}us frames=${latencies.length}',
      );
    }
  });
}
