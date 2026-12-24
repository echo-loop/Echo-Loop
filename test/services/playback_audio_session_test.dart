import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:echo_loop/services/audio_playback_service.dart';
import 'package:echo_loop/services/playback_audio_session.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/shared/fake_audio_clip_player_backend.dart';

void main() {
  late StreamController<AudioInterruptionEvent> interruptions;
  late StreamController<void> noisy;
  late FakeAudioClipPlayerBackend backend;
  late AudioPlaybackService service;
  late int activations;

  setUp(() {
    interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    noisy = StreamController<void>.broadcast();
    backend = FakeAudioClipPlayerBackend();
    activations = 0;
    service = AudioPlaybackService(
      player: LocalAudioClipPlayer(backend: backend),
      audioSession: PlaybackAudioSession.withPort(
        () async => (
          activate: () async {
            activations++;
            return true;
          },
          interruptions: interruptions.stream,
          becomingNoisy: noisy.stream,
        ),
      ),
    );
  });

  tearDown(() async {
    await service.dispose();
    await interruptions.close();
    await noisy.close();
  });

  AudioInterruptionEvent event(bool begin, AudioInterruptionType type) =>
      AudioInterruptionEvent(begin, type);

  test('来电时暂停，系统允许后恢复并播到结束', () async {
    final playing = service.play('/a.wav');
    await pumpEventQueue();
    expect(activations, 1);

    interruptions.add(event(true, AudioInterruptionType.unknown));
    await pumpEventQueue();
    expect(backend.pauses, 1);

    interruptions.add(event(false, AudioInterruptionType.pause));
    await pumpEventQueue();
    expect(backend.resumes, 1);
    expect(activations, 2);

    backend.completedController.add(null);
    await playing;
  });

  test('拔出耳机后暂停且不自动恢复', () async {
    final playing = service.play('/a.wav');
    await pumpEventQueue();

    noisy.add(null);
    interruptions.add(event(false, AudioInterruptionType.pause));
    await pumpEventQueue();
    expect(backend.pauses, 1);
    expect(backend.resumes, 0);

    await service.stop();
    await playing;
  });

  test('播放结束后不再响应中断', () async {
    final playing = service.play('/a.wav');
    await pumpEventQueue();
    await service.stop();
    await playing;

    interruptions.add(event(true, AudioInterruptionType.pause));
    await pumpEventQueue();
    expect(backend.pauses, 0);
    expect(interruptions.hasListener, isFalse);
  });

  test('会话不可用时照常播放', () async {
    final playing = const PlaybackAudioSession.withPort(_failToOpen)
        .hold(() async => 'done', pause: () async {}, resume: () async {});
    expect(await playing, 'done');
  });
}

Future<PlaybackSessionPort?> _failToOpen() async =>
    throw Exception('unsupported');
