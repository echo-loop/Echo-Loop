/// 真机 / 桌面录音后端集成测试。
///
/// 用真实麦克风走完「预热 → 录音 → 停止 → 裁剪 → 再录 → 取消 → 释放」，验证：
/// - 录音文件是可解析的 WAV，时长与实际录制时间一致；
/// - 实时音频按 16 kHz 单声道 PCM16 输出，供 VAD 与云端识别使用；
/// - 第二次录音不受上一次影响，取消后不留文件。
///
/// 麦克风未授权时跳过，不弹系统授权框。只检查时长与格式，不断言录到人声。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/record_speech_practice_backend.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const _recordDuration = Duration(seconds: 2);

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('真实麦克风录音、裁剪、重录与取消', (_) async {
    final backend = RecordSpeechPracticeBackend();
    final permission = await backend.getPermissionStatus();
    if (permission.microphone != SpeechPracticePermissionStatus.granted) {
      markTestSkipped('麦克风未授权');
      return;
    }

    var streamedBytes = 0;
    final events = backend.events.listen((event) {
      if (event.type == SpeechPracticeEventType.realtimeAudioChunk) {
        streamedBytes += event.audioChunk?.length ?? 0;
      }
    });
    addTearDown(events.cancel);
    addTearDown(backend.shutdown);

    await backend.warmup();
    await backend.startSession(promptId: 'integration-1', streamAudio: true);
    await Future<void>.delayed(_recordDuration);
    final recorded = await backend.stopSession();
    // 诊断只含采样率、时长与峰值，便于对照不同设备。
    printOnFailure('录音诊断 ${recorded.diagnostics}');
    final file = File(recorded.filePath!);
    addTearDown(() => backend.deleteRecording(file.path));

    final streamedMs = streamedBytes / 32;
    expect(streamedMs, closeTo(_recordDuration.inMilliseconds, 700));
    expect(_wavDurationMs(file), closeTo(streamedMs, 60));

    await backend.trimRecording(file.path, (
      startMs: 200,
      endMs: 1000,
      inputMs: streamedMs.round(),
    ));
    expect(_wavDurationMs(file), closeTo(800, 60));

    final cancelledPath = await backend.startSession(promptId: 'integration-2');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await backend.cancelSession();
    expect(File(cancelledPath).existsSync(), isFalse);
  });
}

/// 读取标准 44 字节头的单声道 PCM16 WAV 时长。
double _wavDurationMs(File file) {
  final bytes = file.readAsBytesSync();
  expect(String.fromCharCodes(bytes.sublist(0, 4)), 'RIFF');
  expect(String.fromCharCodes(bytes.sublist(8, 12)), 'WAVE');
  final sampleRate = bytes.buffer.asByteData().getUint32(24, Endian.little);
  return (bytes.length - 44) / 2 / sampleRate * 1000;
}
