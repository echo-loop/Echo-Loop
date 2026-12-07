import 'dart:convert';
import 'dart:io';

import 'package:echo_loop/models/realtime_asr_session.dart';
import 'package:echo_loop/services/realtime_asr_client.dart';
import 'package:echo_loop/services/realtime_asr_transcript_accumulator.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'shared accumulator commits prior partials and replaces current partial',
    () {
      final accumulator = RealtimeAsrTranscriptAccumulator();

      accumulator.update(
        committedText: 'For example, ',
        partialText: 'training',
      );
      expect(accumulator.transcript, 'For example, training');

      accumulator.update(
        committedText: 'training ',
        partialText: 'groups teach',
      );
      expect(accumulator.transcript, 'For example, training groups teach');

      accumulator.update(
        committedText: 'groups teach ',
        partialText: 'children.',
      );
      expect(
        accumulator.transcript,
        'For example, training groups teach children.',
      );
    },
  );

  test('shared accumulator orders and revises indexed provider segments', () {
    final accumulator = RealtimeAsrTranscriptAccumulator();

    accumulator
      ..updateSegment(id: 2, text: 'groups teach children.')
      ..updateSegment(id: 1, text: 'For example, training')
      ..updateSegment(id: 1, text: 'For example, special training ');

    expect(
      accumulator.transcript,
      'For example, special training groups teach children.',
    );
  });

  test(
    'Bailian updates the same sentence and retains completed sentences',
    () async {
      final transcript = await _runBailianEvents([
        _resultEvent({
          'sentence_id': 1,
          'text': 'For example, special training',
          'sentence_end': false,
        }),
        _resultEvent({
          'sentence_id': 1,
          'text': 'For example, special training groups ',
          'sentence_end': true,
        }),
        _resultEvent({
          'sentence_id': 2,
          'text': 'teach children social skills.',
          'sentence_end': true,
        }),
      ]);

      expect(
        transcript,
        'For example, special training groups teach children social skills.',
      );
    },
  );

  test(
    'Bailian merges legacy cumulative snapshots and later text segments',
    () async {
      final transcript = await _runBailianEvents([
        _textResultEvent('For example, special training groups'),
        _textResultEvent('For example, special training groups teach children'),
        _textResultEvent('teach children social skills.'),
      ]);

      expect(
        transcript,
        'For example, special training groups teach children social skills.',
      );
    },
  );

  test(
    'Soniox adapter sends finalize and returns the committed transcript',
    () async {
      final transcript = await _runSimpleProvider(
        RealtimeAsrProvider.soniox,
        onClientMessage: (socket, message) {
          if (message is! String) return;
          final decoded = jsonDecode(message);
          if (decoded is Map && decoded['type'] == 'finalize') {
            socket.add(
              jsonEncode({
                'tokens': [
                  {'text': 'A complete sentence.', 'is_final': true},
                  {'text': '<fin>', 'is_final': true},
                ],
              }),
            );
          }
        },
      );

      expect(transcript, 'A complete sentence.');
    },
  );

  test(
    'ElevenLabs adapter waits for session start and commits on finish',
    () async {
      final transcript = await _runSimpleProvider(
        RealtimeAsrProvider.elevenlabs,
        onConnected: (socket) =>
            socket.add(jsonEncode({'message_type': 'session_started'})),
        onClientMessage: (socket, message) {
          if (message is! String) return;
          final decoded = jsonDecode(message);
          if (decoded is Map && decoded['commit'] == true) {
            socket.add(
              jsonEncode({
                'message_type': 'committed_transcript',
                'text': 'A complete sentence.',
              }),
            );
          }
        },
      );

      expect(transcript, 'A complete sentence.');
    },
  );
}

Future<String> _runSimpleProvider(
  RealtimeAsrProvider provider, {
  required void Function(WebSocket socket, Object? message) onClientMessage,
  void Function(WebSocket socket)? onConnected,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    onConnected?.call(socket);
    socket.listen((message) => onClientMessage(socket, message));
  });

  final connection = await const IoRealtimeAsrTransport().connect(
    RealtimeAsrSession(
      provider: provider,
      model: 'test-model',
      token: 'test-token',
      url: Uri(scheme: 'ws', host: '127.0.0.1', port: server.port),
      options: const {},
      authType: 'authorization_bearer',
      maxSessionDurationSeconds: 60,
    ),
  );
  try {
    await connection.ready;
    return await connection.finish();
  } finally {
    await connection.cancel();
    await server.close(force: true);
  }
}

Future<String> _runBailianEvents(List<Map<String, dynamic>> results) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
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
        for (final result in results) {
          socket.add(jsonEncode(result));
        }
        socket.add(
          jsonEncode({
            'header': {'event': 'task-finished'},
            'payload': {'output': {}},
          }),
        );
      }
    });
  });

  final connection = await const IoRealtimeAsrTransport().connect(
    RealtimeAsrSession(
      provider: RealtimeAsrProvider.bailian,
      model: 'qwen-audio-3.1-asr-flash-streaming',
      token: 'test-token',
      url: Uri(
        scheme: 'ws',
        host: '127.0.0.1',
        port: server.port,
        path: '/api-ws/v1/inference',
      ),
      options: const {
        'model': 'qwen-audio-3.1-asr-flash-streaming',
        'format': 'pcm',
        'sample_rate': 16000,
      },
      authType: 'authorization_bearer',
      maxSessionDurationSeconds: 60,
    ),
  );
  try {
    await connection.ready;
    return await connection.finish();
  } finally {
    await connection.cancel();
    await server.close(force: true);
  }
}

Map<String, dynamic> _resultEvent(Map<String, Object> sentence) => {
  'header': {'event': 'result-generated'},
  'payload': {
    'output': {'sentence': sentence},
  },
};

Map<String, dynamic> _textResultEvent(String text) => {
  'header': {'event': 'result-generated'},
  'payload': {
    'output': {'text': text},
  },
};
