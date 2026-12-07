import 'dart:async';
import 'dart:typed_data';

import 'package:echo_loop/services/realtime_asr_client.dart';
import 'package:echo_loop/services/speech_audio_buffer.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeConnection implements RealtimeAsrConnection {
  _FakeConnection({this.transcript = 'hello'});

  final String transcript;
  final readyCompleter = Completer<void>();
  final transcriptController = StreamController<String>.broadcast();
  final received = <Uint8List>[];
  bool cancelled = false;
  Duration? finishTimeout;

  @override
  Future<void> get ready => readyCompleter.future;
  @override
  Stream<String> get transcripts => transcriptController.stream;
  @override
  Future<String> get finalTranscript async => transcript;
  @override
  void addAudio(Uint8List pcmS16le) => received.add(pcmS16le);
  @override
  Future<String> finish({
    Duration timeout = const Duration(seconds: 10),
  }) async {
    finishTimeout = timeout;
    cancelled = true;
    return transcript;
  }

  @override
  Future<void> cancel() async => cancelled = true;
}

void main() {
  test(
    'speech buffers evict pre-roll oldest-first and move frame references',
    () {
      final buffers = SpeechAudioBuffer(preRollFrameCapacity: 2);
      final first = SpeechAudioFrame(Uint8List.fromList([1]));
      final second = SpeechAudioFrame(Uint8List.fromList([2]));
      final third = SpeechAudioFrame(Uint8List.fromList([3]));
      buffers
        ..addPreRoll(first)
        ..addPreRoll(second)
        ..addPreRoll(third)
        ..flushPreRollToPending();

      expect(buffers.takePending(), same(second));
      expect(buffers.takePending(), same(third));
      expect(buffers.takePending(), isNull);
    },
  );

  test('pending speech buffer enforces configurable byte capacity', () {
    final buffers = SpeechAudioBuffer(pendingByteCapacity: 2);
    buffers.addPending(SpeechAudioFrame(Uint8List.fromList([1, 2])));
    expect(
      () => buffers.addPending(SpeechAudioFrame(Uint8List.fromList([3]))),
      throwsStateError,
    );
  });

  test(
    'buffers startup PCM in order and flushes when provider is ready',
    () async {
      final connection = _FakeConnection();
      final failures = <RealtimeAsrException>[];
      final capture = RealtimeAsrCaptureSession(
        connectionFuture: Future.value(connection),
        onFailure: failures.add,
      );
      final first = Uint8List.fromList([1, 2]);
      final second = Uint8List.fromList([3, 4]);
      capture.addAudio(first);
      capture.addAudio(second);

      expect(connection.received, isEmpty);
      connection.readyCompleter.complete();
      await capture.ready;
      await Future<void>.delayed(Duration.zero);

      expect(connection.received, [first, second]);
      expect(failures, isEmpty);
      await capture.cancel();
    },
  );

  test('startup FIFO enforces its configurable pending-byte limit', () async {
    final connection = Completer<RealtimeAsrConnection>();
    final failures = <RealtimeAsrException>[];
    final capture = RealtimeAsrCaptureSession(
      connectionFuture: connection.future,
      onFailure: failures.add,
      maxBufferedBytes: 3,
    );

    capture.addAudio(Uint8List.fromList([1, 2, 3]));
    capture.addAudio(Uint8List.fromList([4]));

    expect(failures.single.code, 'buffer_limit');
    await capture.cancel();
  });

  test(
    'recording ending before connection readiness fails without waiting',
    () async {
      final connection = _FakeConnection();
      final failures = <RealtimeAsrException>[];
      final capture = RealtimeAsrCaptureSession(
        connectionFuture: Future.value(connection),
        onFailure: failures.add,
      );
      await expectLater(capture.finish(), throwsA(isA<RealtimeAsrException>()));
      expect(failures.single.code, 'recording_ended_before_ready');
      await capture.cancel();
    },
  );

  test(
    'empty final transcript closes normally without reporting ASR failure',
    () async {
      final connection = _FakeConnection(transcript: '');
      final failures = <RealtimeAsrException>[];
      final capture = RealtimeAsrCaptureSession(
        connectionFuture: Future.value(connection),
        onFailure: failures.add,
      );
      connection.readyCompleter.complete();
      await capture.ready;

      expect(await capture.finish(), isEmpty);
      expect(connection.cancelled, isTrue);
      expect(failures, isEmpty);
    },
  );

  test(
    'sends finalize and waits a fixed 10 seconds for provider result',
    () async {
      final connection = _FakeConnection(transcript: '');
      final failures = <RealtimeAsrException>[];
      final capture = RealtimeAsrCaptureSession(
        connectionFuture: Future.value(connection),
        onFailure: failures.add,
      );
      connection.readyCompleter.complete();
      await capture.ready;

      expect(await capture.finish(), isEmpty);
      expect(connection.finishTimeout, const Duration(seconds: 10));
      expect(failures, isEmpty);
    },
  );
}
