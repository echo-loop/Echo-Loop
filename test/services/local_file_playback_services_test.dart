import 'package:echo_loop/services/audio_playback_service.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:echo_loop/services/sound_effect_player.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/shared/fake_audio_clip_player_backend.dart';

void main() {
  late FakeAudioClipPlayerBackend backend;
  late LocalAudioClipPlayer clipPlayer;

  setUp(() {
    backend = FakeAudioClipPlayerBackend();
    clipPlayer = LocalAudioClipPlayer(backend: backend);
  });

  group('AudioPlaybackService', () {
    late AudioPlaybackService service;

    setUp(() => service = AudioPlaybackService(player: clipPlayer));
    tearDown(() => service.dispose());

    test('播放到结束时正常返回', () async {
      final playback = service.play('/recordings/a.wav');
      await backend.firstOpen.future;
      backend.completedController.add(null);

      await playback;
      expect(backend.opened, ['/recordings/a.wav']);
    });

    test('文件无法播放时抛错，不当成播放完成', () async {
      backend.errorOnOpen = 'decode failed';

      await expectLater(
        service.play('/recordings/broken.wav'),
        throwsStateError,
      );
    });

    test('主动停止时正常返回', () async {
      final playback = service.play('/recordings/a.wav');
      await backend.firstOpen.future;
      await service.stop();

      await expectLater(playback, completes);
    });
  });

  group('SoundEffectPlayer', () {
    test('播放打包资源，失败不影响调用方', () async {
      backend.errorOnOpen = 'decode failed';
      final player = SoundEffectPlayer(
        isEnabled: () => true,
        player: clipPlayer,
      );
      addTearDown(player.dispose);

      await player.play(SoundEffect.achievementBell);
      await backend.firstOpen.future;

      expect(backend.opened, [
        'asset:///assets/sound_effects/achievement_bell.m4a',
      ]);
    });

    test('音效开关关闭时不播放', () async {
      final player = SoundEffectPlayer(
        isEnabled: () => false,
        player: clipPlayer,
      );
      addTearDown(player.dispose);

      await player.play(SoundEffect.achievementBell);
      await Future<void>.delayed(Duration.zero);

      expect(backend.opened, isEmpty);
    });
  });
}
