import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/record_speech_practice_backend.dart';
import 'package:echo_loop/services/speech_practice_platform.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:record/record.dart';

/// 替代插件的采集端，按测试指令交付 PCM。
class _FakeRecorder extends Fake implements AudioRecorder {
  bool isGranted = true;
  PlatformException? startError;
  bool closesStreamOnStop = true;
  final audio = StreamController<Uint8List>();
  final stops = StreamController<RecordStop>.broadcast();
  final List<String> calls = [];
  FutureOr<void> Function(RecordConfig config)? onConfigChanged;

  @override
  Future<bool> hasPermission({bool request = true}) async => isGranted;

  @override
  Future<void> setOnConfigChanged(
    FutureOr<void> Function(RecordConfig config)? onConfigChanged,
  ) async => this.onConfigChanged = onConfigChanged;

  @override
  Stream<RecordStop> onStopped() => stops.stream;

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async {
    calls.add('start');
    final error = startError;
    if (error != null) throw error;
    return audio.stream;
  }

  @override
  Future<String?> stop() async {
    calls.add('stop');
    if (closesStreamOnStop) unawaited(audio.close());
    return null;
  }

  @override
  Future<void> cancel() async {
    calls.add('cancel');
    unawaited(audio.close());
  }

  @override
  Future<void> dispose() async => calls.add('dispose');
}

Uint8List _pcm(List<int> samples) =>
    Int16List.fromList(samples).buffer.asUint8List();

void main() {
  late Directory folder;
  late _FakeRecorder recorder;
  late RecordSpeechPracticeBackend backend;
  late List<SpeechPracticeEvent> events;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('recorder_test_');
    recorder = _FakeRecorder();
    backend = RecordSpeechPracticeBackend(
      createRecorder: () => recorder,
      resolveDirectory: () async => folder,
      isSupported: true,
    );
    events = [];
    backend.events.listen(events.add);
  });

  tearDown(() async {
    await backend.shutdown();
    folder.deleteSync(recursive: true);
  });

  test('录音写成 WAV，实时音频保持原始音量并降到 16 kHz', () async {
    final path = await backend.startSession(promptId: 'a:1', streamAudio: true);
    // 48 kHz 采集：每 3 个采样合成 1 个，跨块的余数要接上。
    recorder.audio.add(_pcm([30, 30, 30, 60]));
    recorder.audio.add(_pcm([60, 60]));
    final result = await backend.stopSession();
    await pumpEventQueue();

    expect(result.filePath, path);
    expect(path, isNot(contains(':')));
    final written = Int16List.sublistView(
      Uint8List.fromList(File(path).readAsBytesSync().sublist(44)),
    );
    expect(written, [66, 66, 66, 132, 132, 132]);
    final live = [
      for (final event in events)
        if (event.type == SpeechPracticeEventType.realtimeAudioChunk)
          ...event.audioChunk!,
    ];
    expect(live, _pcm([30, 60]));
    expect(events.last.type, SpeechPracticeEventType.finalTranscriptReady);
    expect(result.diagnostics, contains('chunks=2'));
    expect(result.diagnostics, contains('peak=60'));
  });

  test('双声道跨块混音后，文件和实时流使用相同的单声道采样', () async {
    final path = await backend.startSession(
      promptId: 'stereo',
      streamAudio: true,
    );
    await recorder.onConfigChanged!(
      const RecordConfig(
        sampleRate: 48000,
        numChannels: 2,
        encoder: AudioEncoder.pcm16bits,
      ),
    );
    final pcm = _pcm([20, 40, 30, 30, 60, 0, -20, -40, -30, -30, 0, -60]);
    recorder.audio.add(pcm.sublist(0, 3));
    recorder.audio.add(pcm.sublist(3));
    final result = await backend.stopSession();
    await pumpEventQueue();
    expect(result.diagnostics, contains('failure=none'));
    expect(
      File(path).readAsBytesSync().sublist(44),
      _pcm([66, 66, 66, -66, -66, -66]),
    );
    expect(
      events.expand((event) => event.audioChunk ?? <int>[]),
      _pcm([30, -30]),
    );
  });

  test('切回单声道后丢弃旧输入的半帧，仅写文件也能正确混音', () async {
    final path = await backend.startSession(promptId: 'switch');
    const stereo = RecordConfig(
      sampleRate: 48000,
      numChannels: 2,
      encoder: AudioEncoder.pcm16bits,
    );
    await recorder.onConfigChanged!(stereo);
    recorder.audio.add(_pcm([100, 200, 999]));
    await pumpEventQueue();
    await recorder.onConfigChanged!(stereo.copyWith(numChannels: 1));
    recorder.audio.add(_pcm([-100, 100]));
    await backend.stopSession();
    expect(File(path).readAsBytesSync().sublist(44), _pcm([330, -220, 220]));
  });

  test('不支持的声道不写入文件也不交给实时识别', () async {
    await backend.startSession(promptId: 'invalid', streamAudio: true);
    await recorder.onConfigChanged!(
      const RecordConfig(
        sampleRate: 48000,
        numChannels: 3,
        encoder: AudioEncoder.pcm16bits,
      ),
    );
    recorder.audio.add(_pcm(List.filled(480, 100)));
    await expectLater(
      backend.stopSession(),
      throwsA(isA<SpeechPracticePlatformException>()),
    );
    await pumpEventQueue();
    expect(events.single.type, SpeechPracticeEventType.error);
    expect(folder.listSync(), isEmpty);
  });

  test('取消录音会删除未完成的文件', () async {
    final path = await backend.startSession(promptId: 'a');
    recorder.audio.add(_pcm([1, 2, 3]));
    await backend.cancelSession();

    expect(File(path).existsSync(), isFalse);
    expect(recorder.calls, ['start', 'cancel']);
  });

  test('启动失败时清理文件，之后可以重新录音', () async {
    recorder.startError = PlatformException(code: 'record', message: 'busy');
    await expectLater(
      backend.startSession(promptId: 'a'),
      throwsA(
        isA<SpeechPracticePlatformException>().having(
          (error) => error.code,
          'code',
          'recordingFailed',
        ),
      ),
    );
    expect(folder.listSync(), isEmpty);

    recorder.startError = null;
    await backend.startSession(promptId: 'a');
    expect(folder.listSync(), hasLength(1));
  });

  test('Windows 隐私设置拒绝麦克风时报告权限错误', () async {
    recorder.startError = PlatformException(
      code: 'record',
      message: 'denied',
      details: '0x80070005',
    );
    await expectLater(
      backend.startSession(promptId: 'a'),
      throwsA(
        isA<SpeechPracticePlatformException>().having(
          (error) => error.code,
          'code',
          'permissionDenied',
        ),
      ),
    );
  });

  test('采集意外结束只上报一次错误，已录到的音频仍可取回', () async {
    final path = await backend.startSession(promptId: 'a');
    recorder.audio.add(_pcm(List.filled(4800, 1)));
    await pumpEventQueue();
    recorder.audio.addError(Exception('device lost'));
    recorder.audio.addError(Exception('device lost again'));
    await pumpEventQueue();

    final errors = events.where(
      (event) => event.type == SpeechPracticeEventType.error,
    );
    expect(errors, hasLength(1));
    final result = await backend.stopSession();
    expect(result.filePath, path);
    expect(File(path).lengthSync(), 44 + 9600);
  });

  test('全程没有音频且采集失败时，停止返回错误', () async {
    await backend.startSession(promptId: 'a');
    recorder.audio.addError(Exception('device lost'));
    await pumpEventQueue();

    await expectLater(
      backend.stopSession(),
      throwsA(isA<SpeechPracticePlatformException>()),
    );
  });

  test('设备不结束音频流时停止会超时收尾，不会一直等待', () async {
    recorder.closesStreamOnStop = false;
    await backend.startSession(promptId: 'a');
    recorder.audio.add(_pcm(List.filled(4800, 1)));

    final result = await backend.stopSession();

    expect(result.diagnostics, contains('stopTimedOut=true'));
  });

  test('释放与下一轮启动按调用顺序执行', () async {
    await backend.startSession(promptId: 'a');
    final shutdown = backend.shutdown();
    recorder = _FakeRecorder();
    final path = await backend.startSession(promptId: 'b');
    await shutdown;

    expect(File(path).existsSync(), isTrue);
    expect(folder.listSync(), hasLength(1));
    expect(recorder.calls, ['start']);
  });

  test('未授权：查询返回未决定，请求后返回拒绝', () async {
    recorder.isGranted = false;

    expect(
      (await backend.getPermissionStatus()).microphone,
      SpeechPracticePermissionStatus.notDetermined,
    );
    expect(
      (await backend.requestPermissions()).microphone,
      SpeechPracticePermissionStatus.denied,
    );
  });
}
