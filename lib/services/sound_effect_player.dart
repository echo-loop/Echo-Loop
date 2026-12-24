/// 界面音效播放（达成目标等短提示音）。
///
/// 音效是体验增强，不影响业务流程：受全局「音效」开关控制，播放失败只记日志。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/settings_provider.dart';
import 'app_logger.dart';
import 'pronunciation/local_audio_clip_player.dart';

/// App 内可用的音效。新增音效时在此登记资源路径，并在 pubspec 中声明。
enum SoundEffect {
  /// 今日目标达成。
  achievementBell('assets/sound_effects/achievement_bell.m4a');

  const SoundEffect(this.assetPath);

  final String assetPath;
}

/// 播放 [SoundEffect]。
///
/// 使用独立的播放器，不会打断学习音频或共享短音频播放器；原生播放器在首次播放时创建。
class SoundEffectPlayer {
  SoundEffectPlayer({required this._isEnabled, LocalAudioClipPlayer? player})
    : _player = player ?? LocalAudioClipPlayer();

  final bool Function() _isEnabled;
  final LocalAudioClipPlayer _player;
  bool _isDisposed = false;

  /// 从头播放 [effect]；音效开关关闭时直接跳过。不等待播放结束。
  Future<void> play(SoundEffect effect) async {
    if (_isDisposed) return;
    if (!_isEnabled()) {
      AppLogger.log('SoundEffect', '音效已关闭，跳过: ${effect.name}');
      return;
    }
    AppLogger.log('SoundEffect', '播放音效: ${effect.name}');
    unawaited(_playAndLogFailure(effect));
  }

  /// 音效属于锦上添花，失败时只记日志，不打断调用方流程。
  Future<void> _playAndLogFailure(SoundEffect effect) async {
    final result = await _player.playFile('asset:///${effect.assetPath}');
    if (result == AudioPlaybackResult.failed) {
      AppLogger.log('SoundEffect', '音效播放失败: ${effect.name}');
    }
  }

  Future<void> dispose() async {
    _isDisposed = true;
    await _player.dispose();
  }
}

/// 全局音效播放器，读取 [AppSettingsState.soundEffectsEnabled] 决定是否出声。
final soundEffectPlayerProvider = Provider<SoundEffectPlayer>((ref) {
  final player = SoundEffectPlayer(
    isEnabled: () => ref.read(appSettingsProvider).soundEffectsEnabled,
  );
  ref.onDispose(() => unawaited(player.dispose()));
  return player;
});
