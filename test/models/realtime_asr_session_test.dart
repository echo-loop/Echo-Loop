import 'package:echo_loop/models/realtime_asr_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses the Bailian realtime session response', () {
    final session = RealtimeAsrSession.fromJson({
      'provider': 'bailian',
      'model': 'qwen-audio-3.1-asr-flash-streaming',
      'token': 'temporary-token',
      'tokenExpiresAt': '2026-12-05T11:19:56.000Z',
      'url': 'wss://asr.example.com/api-ws/v1/inference',
      'options': {
        'model': 'qwen-audio-3.1-asr-flash-streaming',
        'format': 'pcm',
        'sample_rate': 16000,
      },
      'auth': {'type': 'authorization_bearer'},
      'maxSessionDurationSeconds': 60,
      'audio': {'format': 'pcm_s16le', 'sampleRate': 16000, 'channels': 1},
    });

    expect(session.provider, RealtimeAsrProvider.bailian);
    expect(session.model, 'qwen-audio-3.1-asr-flash-streaming');
    expect(session.authType, 'authorization_bearer');
    expect(session.maxSessionDurationSeconds, 60);
  });
}
