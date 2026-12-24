import 'dart:io';
import 'dart:typed_data' show BytesBuilder;

import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/recording_service.dart';
import 'package:echo_loop/services/speech_practice_platform.dart';
import 'package:echo_loop/services/speech_vad_pipeline.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  for (final gain in [0.05, 1.0]) {
    testWidgets('真实 Silero 保留两段人声与中间停顿，输入振幅倍率 $gain', (_) async {
      final folder = await Directory.systemTemp.createTemp('silero-trim-');
      addTearDown(() => folder.delete(recursive: true));
      final asset = await rootBundle.load(
        'assets/demo/A1 - Class Information.m4a',
      );
      final input = await File('${folder.path}/demo.m4a').writeAsBytes(
        asset.buffer.asUint8List(asset.offsetInBytes, asset.lengthInBytes),
      );
      final output = File('${folder.path}/quiet.pcm');
      final session = await FFmpegKit.executeWithArguments([
        '-i',
        input.path,
        '-t',
        '4.9',
        '-af',
        'volume=$gain',
        '-ar',
        '16000',
        '-ac',
        '1',
        '-f',
        's16le',
        output.path,
      ]);
      expect((await session.getReturnCode())?.getValue(), 0);
      final voice = await output.readAsBytes();
      expect(voice.length, greaterThan(4800 * 32));
      final silence = Uint8List(1500 * 32);
      final pcm =
          (BytesBuilder()
                ..add(silence)
                ..add(voice)
                ..add(silence)
                ..add(voice)
                ..add(silence))
              .takeBytes();
      final pipeline = SpeechVadPipeline(promptId: 'quiet-speech');
      final backend = _FixtureRecorder(output.path);
      final service = RecordingService(backend);
      addTearDown(service.dispose);
      addTearDown(pipeline.dispose);
      await pipeline.start();
      await service.startRecording(
        promptId: pipeline.promptId,
        streamAudio: true,
      );
      // 按完整帧分批输入，最后一批由 stopSession 等待推理完成。
      const batch = 128 * 1024;
      for (var offset = 0; offset < pcm.length; offset += batch) {
        final end = (offset + batch).clamp(0, pcm.length);
        pipeline.addPcm(Uint8List.sublistView(pcm, offset, end));
        if (end < pcm.length) await pipeline.drain();
      }
      final result = await service.stopSession(
        promptId: pipeline.promptId,
        vadPipeline: pipeline,
      );
      expect(result.filePath, output.path);
      final range = backend.range!;
      expect(range.startMs, inInclusiveRange(900, 2100));
      expect(range.endMs, inInclusiveRange(11800, 13400));
      expect(range.endMs - range.startMs, greaterThan(10000));
      expect(range.inputMs, 4500 + voice.length ~/ 16);
    });
  }
}

/// 替代设备麦克风和文件写入，校验真实模型传到平台边界的范围。
class _FixtureRecorder extends Fake implements SpeechPracticeBackend {
  _FixtureRecorder(this.path);
  final String path;
  SpeechTrimRange? range;

  @override
  bool get isSupported => true;

  @override
  Stream<SpeechPracticeEvent> get events => const Stream.empty();

  @override
  Future<SpeechPracticePermissionState> getPermissionStatus() async =>
      const SpeechPracticePermissionState(
        microphone: SpeechPracticePermissionStatus.granted,
        speech: SpeechPracticePermissionStatus.granted,
      );

  @override
  Future<void> warmup({String locale = 'en-US'}) async {}

  @override
  Future<String> startSession({
    required String promptId,
    String locale = 'en-US',
    bool streamAudio = false,
  }) async => path;

  @override
  Future<SpeechPracticeStopResult> stopSession() async =>
      SpeechPracticeStopResult(filePath: path);

  @override
  Future<String> trimRecording(String filePath, SpeechTrimRange range) async {
    expect(filePath, path);
    this.range = range;
    return '已收到裁剪范围';
  }

  @override
  Future<void> shutdown() async {}
}
