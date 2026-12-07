import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:echo_loop/models/realtime_asr_session.dart';
import 'package:echo_loop/services/realtime_asr_client.dart';
import 'package:echo_loop/services/speech_audio_buffer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('VAD 缓存保留语音前置音频与段内静音并按序发送', (tester) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final receivedAudio = <List<int>>[];
    final receivedFrames = Completer<void>();
    final receivedFinalize = Completer<void>();

    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((message) {
        if (message is String) {
          final decoded = jsonDecode(message) as Map<String, dynamic>;
          final header = decoded['header'];
          if (header is Map && header['action'] == 'run-task') {
            socket.add(
              jsonEncode({
                'header': {'event': 'task-started'},
                'payload': {'output': {}},
              }),
            );
          } else if (header is Map && header['action'] == 'finish-task') {
            if (!receivedFinalize.isCompleted) receivedFinalize.complete();
            socket.add(
              jsonEncode({
                'header': {'event': 'task-finished'},
                'payload': {
                  'output': {'text': 'ordered speech'},
                },
              }),
            );
          }
        } else if (message is List<int>) {
          receivedAudio.add(message);
          if (receivedAudio.length == 4 && !receivedFrames.isCompleted) {
            receivedFrames.complete();
          }
        }
      });
    });

    final buffers = SpeechAudioBuffer(preRollFrameCapacity: 2);
    final firstSpeech = _pcmFrame(0x11);
    final lastPreroll = _pcmFrame(0x22);
    final speech = _pcmFrame(0x33);
    final shortSilence = _pcmFrame(0x44);
    buffers.addPreRoll(SpeechAudioFrame(_pcmFrame(0x00)));
    buffers.addPreRoll(SpeechAudioFrame(firstSpeech));
    buffers.addPreRoll(SpeechAudioFrame(lastPreroll));
    buffers.flushPreRollToPending();
    buffers.addPending(SpeechAudioFrame(speech));
    buffers.addPending(SpeechAudioFrame(shortSilence));

    final capture = RealtimeAsrCaptureSession(
      connectionFuture: Future<void>.delayed(const Duration(milliseconds: 100))
          .then(
            (_) => const IoRealtimeAsrTransport().connect(
              _bailianSession(server.port),
            ),
          ),
      onFailure: (error) =>
          fail('Unexpected realtime ASR failure: ${error.code}'),
    );
    SpeechAudioFrame? frame;
    while ((frame = buffers.takePending()) != null) {
      capture.addAudio(frame!.bytes);
    }

    await capture.ready;
    await receivedFrames.future.timeout(const Duration(seconds: 3));
    final transcriptFuture = capture.finish();
    await receivedFinalize.future.timeout(const Duration(seconds: 3));
    expect(await transcriptFuture, 'ordered speech');
    expect(
      receivedAudio.map((bytes) => bytes.first),
      orderedEquals([0x11, 0x22, 0x33, 0x44]),
    );
    await capture.cancel();
  });

  testWidgets('实时 ASR 会话发送 PCM 帧并收齐最终转录', (tester) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final receivedTask = Completer<Map<String, dynamic>>();
    final receivedAudio = Completer<Uint8List>();
    final receivedFinalize = Completer<void>();

    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((message) {
        if (message is String) {
          final decoded = jsonDecode(message) as Map<String, dynamic>;
          final header = decoded['header'];
          if (header is Map && header['action'] == 'finish-task') {
            if (!receivedFinalize.isCompleted) receivedFinalize.complete();
            socket.add(
              jsonEncode({
                'header': {'event': 'task-finished'},
                'payload': {
                  'output': {'text': 'Hello there.'},
                },
              }),
            );
          } else if (header is Map &&
              header['action'] == 'run-task' &&
              !receivedTask.isCompleted) {
            receivedTask.complete(decoded);
            socket.add(
              jsonEncode({
                'header': {'event': 'task-started'},
                'payload': {'output': {}},
              }),
            );
          }
        } else if (message is List<int> && !receivedAudio.isCompleted) {
          receivedAudio.complete(Uint8List.fromList(message));
        }
      });
    });

    final session = _bailianSession(server.port);
    final capture = RealtimeAsrCaptureSession(
      connectionFuture: Future<void>.delayed(const Duration(milliseconds: 100))
          .then((_) => const IoRealtimeAsrTransport().connect(session)),
      onFailure: (error) =>
          fail('Unexpected realtime ASR failure: ${error.code}'),
    );
    capture.addAudio(Uint8List.fromList([0, 1, 2, 3, 4, 5]));
    await capture.ready;
    final transcriptFuture = capture.finish();

    final task = await receivedTask.future;
    expect(task['header'], containsPair('action', 'run-task'));
    expect(task['payload'], containsPair('model', session.model));
    expect(task['payload'], containsPair('input', isEmpty));
    expect(await receivedAudio.future, orderedEquals([0, 1, 2, 3, 4, 5]));
    await receivedFinalize.future;
    expect(await transcriptFuture, 'Hello there.');
    await capture.cancel();
  });

  testWidgets(
    'Bailian task-failed returns the provider error instead of disconnect',
    (tester) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final receivedTask = Completer<void>();

      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((message) {
          if (message is! String) return;
          final decoded = jsonDecode(message) as Map<String, dynamic>;
          final header = decoded['header'];
          if (header is Map && header['action'] == 'run-task') {
            receivedTask.complete();
            socket.add(
              jsonEncode({
                'header': {
                  'event': 'task-failed',
                  'error_code': 'INVALID_PARAMETER',
                  'error_message': 'Invalid audio parameters',
                },
                'payload': {},
              }),
            );
          }
        });
      });

      final connection = await const IoRealtimeAsrTransport().connect(
        _bailianSession(server.port),
      );
      await receivedTask.future.timeout(const Duration(seconds: 3));
      await expectLater(
        connection.ready,
        throwsA(
          isA<RealtimeAsrException>()
              .having((error) => error.code, 'code', 'provider_error')
              .having(
                (error) => error.message,
                'message',
                contains('INVALID_PARAMETER'),
              ),
        ),
      );
      await connection.cancel();
    },
  );

  testWidgets('Bailian empty final transcript completes normally', (
    tester,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final failures = <RealtimeAsrException>[];

    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((message) {
        if (message is! String) return;
        final decoded = jsonDecode(message) as Map<String, dynamic>;
        final header = decoded['header'];
        if (header is! Map) return;
        if (header['action'] == 'run-task') {
          socket.add(
            jsonEncode({
              'header': {'event': 'task-started'},
              'payload': {},
            }),
          );
        } else if (header['action'] == 'finish-task') {
          socket.add(
            jsonEncode({
              'header': {'event': 'task-finished'},
              'payload': {
                'output': {'text': ''},
              },
            }),
          );
        }
      });
    });

    final capture = RealtimeAsrCaptureSession(
      connectionFuture: const IoRealtimeAsrTransport().connect(
        _bailianSession(server.port),
      ),
      onFailure: failures.add,
    );
    await capture.ready;

    expect(await capture.finish(), isEmpty);
    expect(failures, isEmpty);
    await capture.cancel();
  });

  testWidgets('Bailian finalization timeout uses the partial transcript', (
    tester,
  ) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(server.close);
    final receivedFinalize = Completer<void>();
    final failures = <RealtimeAsrException>[];

    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      socket.listen((message) {
        if (message is! String) return;
        final decoded = jsonDecode(message) as Map<String, dynamic>;
        final header = decoded['header'];
        if (header is! Map) return;
        if (header['action'] == 'run-task') {
          socket.add(
            jsonEncode({
              'header': {'event': 'task-started'},
              'payload': {},
            }),
          );
        } else if (header['action'] == 'finish-task') {
          receivedFinalize.complete();
          socket.add(
            jsonEncode({
              'header': {'event': 'result-generated'},
              'payload': {
                'output': {'text': 'partial transcript'},
              },
            }),
          );
        }
      });
    });

    final capture = RealtimeAsrCaptureSession(
      connectionFuture: const IoRealtimeAsrTransport().connect(
        _bailianSession(server.port),
      ),
      onFailure: failures.add,
    );
    await capture.ready;

    expect(
      await capture.finish(timeout: const Duration(milliseconds: 100)),
      'partial transcript',
    );
    await receivedFinalize.future;
    expect(failures, isEmpty);
    await capture.cancel();
  });

  testWidgets(
    'Bailian finalization timeout without any transcript is an error',
    (tester) async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(server.close);
      final receivedFinalize = Completer<void>();
      final failures = <RealtimeAsrException>[];

      server.listen((request) async {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((message) {
          if (message is! String) return;
          final decoded = jsonDecode(message) as Map<String, dynamic>;
          final header = decoded['header'];
          if (header is! Map) return;
          if (header['action'] == 'run-task') {
            socket.add(
              jsonEncode({
                'header': {'event': 'task-started'},
                'payload': {},
              }),
            );
          } else if (header['action'] == 'finish-task') {
            receivedFinalize.complete();
          }
        });
      });

      final capture = RealtimeAsrCaptureSession(
        connectionFuture: const IoRealtimeAsrTransport().connect(
          _bailianSession(server.port),
        ),
        onFailure: failures.add,
      );
      await capture.ready;

      await expectLater(
        capture.finish(timeout: const Duration(milliseconds: 100)),
        throwsA(
          isA<RealtimeAsrException>().having(
            (error) => error.code,
            'code',
            'timeout',
          ),
        ),
      );
      await receivedFinalize.future;
      expect(failures.map((error) => error.code), contains('timeout'));
      await capture.cancel();
    },
  );
}

Uint8List _pcmFrame(int sample) => Uint8List(1024)..fillRange(0, 1024, sample);

RealtimeAsrSession _bailianSession(int port) => RealtimeAsrSession(
  provider: RealtimeAsrProvider.bailian,
  model: 'qwen-audio-3.1-asr-flash-streaming',
  url: Uri(
    scheme: 'ws',
    host: '127.0.0.1',
    port: port,
    path: '/api-ws/v1/inference',
  ),
  token: 'single-use-test-token',
  authType: 'authorization_bearer',
  maxSessionDurationSeconds: 15,
  options: const {
    'model': 'qwen-audio-3.1-asr-flash-streaming',
    'format': 'pcm',
    'sample_rate': 16000,
  },
);
