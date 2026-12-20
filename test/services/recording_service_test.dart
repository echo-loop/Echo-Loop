import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/recording_service.dart';
import 'package:echo_loop/services/speech_vad_pipeline.dart';
import 'package:echo_loop/services/speech_practice_platform.dart';

class _Backend implements SpeechPracticeBackend {
  final eventsController = StreamController<SpeechPracticeEvent>.broadcast();
  Completer<void>? warmupGate;
  String? activePromptId;
  int startCalls = 0;
  int cancelCalls = 0;
  int shutdownCalls = 0;
  String? stopDiagnostics;
  final List<String> deletedRecordings = [];

  @override
  bool get isSupported => true;

  @override
  Stream<SpeechPracticeEvent> get events => eventsController.stream;

  @override
  Future<SpeechPracticePermissionState> getPermissionStatus() async =>
      const SpeechPracticePermissionState(
        microphone: SpeechPracticePermissionStatus.granted,
        speech: SpeechPracticePermissionStatus.granted,
      );

  @override
  Future<SpeechPracticePermissionState> requestPermissions() =>
      getPermissionStatus();

  @override
  Future<int> getDeviceRamBytes() async => 0;

  @override
  Future<void> warmup({String locale = 'en-US'}) async {
    await warmupGate?.future;
  }

  @override
  Future<String> startSession({
    required String promptId,
    String locale = 'en-US',
    bool streamAudio = false,
  }) async {
    startCalls += 1;
    activePromptId = promptId;
    return '/tmp/$promptId.caf';
  }

  SpeechTrimRange? requestedRange;
  @override
  Future<String> trimRecording(String filePath, SpeechTrimRange range) async {
    requestedRange = range;
    throw const SpeechPracticePlatformException('trimFailed', '模拟文件写入失败');
  }

  @override
  Future<SpeechPracticeStopResult> stopSession() async =>
      SpeechPracticeStopResult(
        filePath: '/tmp/${activePromptId ?? 'none'}.caf',
        diagnostics: stopDiagnostics,
      );

  @override
  Future<void> cancelSession() async {
    cancelCalls += 1;
    activePromptId = null;
  }

  @override
  Future<void> deleteRecording(String filePath) async {
    deletedRecordings.add(filePath);
  }

  @override
  Future<void> shutdown() async {
    shutdownCalls += 1;
  }

  Future<void> dispose() => eventsController.close();
}

class _PendingVad extends SpeechVadPipeline {
  _PendingVad() : super(promptId: 'pending');
  bool drained = false;

  @override
  Future<void> drain() async {
    drained = true;
  }

  @override
  SpeechTrimRange? get trimRange =>
      drained ? (startMs: 500, endMs: 2500, inputMs: 3000) : null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('停录后先等待 Silero，再裁剪；写入失败仍返回原录音', () async {
    final backend = _Backend();
    final service = RecordingService(backend);
    final pipeline = _PendingVad();
    addTearDown(backend.dispose);
    addTearDown(service.dispose);
    addTearDown(pipeline.dispose);
    final path = await service.startRecording(promptId: 'pending');
    final result = await service.stopSession(
      promptId: 'pending',
      vadPipeline: pipeline,
    );
    expect(backend.requestedRange, (startMs: 500, endMs: 2500, inputMs: 3000));
    expect(result.filePath, path);
    expect(result.errorCode, isNull);
    expect(backend.deletedRecordings, isEmpty);
  });

  test('释放期间 warmup 完成后也不会启动麦克风', () async {
    final backend = _Backend()..warmupGate = Completer<void>();
    final service = RecordingService(backend);
    final start = service.startRecording(promptId: 'round:0');

    await Future<void>.value();
    final dispose = service.dispose();
    backend.warmupGate!.complete();

    await expectLater(start, throwsA(isA<SpeechPracticePlatformException>()));
    await dispose;
    await service.dispose();

    expect(backend.startCalls, 0);
    expect(backend.cancelCalls, 0);
    expect(backend.shutdownCalls, greaterThanOrEqualTo(1));
    await backend.dispose();
  });

  test('停止录音时将原生诊断记录到应用日志', () async {
    const promptId = 'diagnostics:round';
    final backend = _Backend()..stopDiagnostics = 'errorReadCount=2';
    final service = RecordingService(backend);

    await service.startRecording(promptId: promptId);
    await service.stopSession(promptId: promptId);

    expect(
      AppLogger.instance.entries.any(
        (entry) =>
            entry.tag == 'RecordingDiag' &&
            entry.message.contains('promptId=$promptId') &&
            entry.message.contains('errorReadCount=2'),
      ),
      isTrue,
    );

    await service.dispose();
    await backend.dispose();
  });
}
