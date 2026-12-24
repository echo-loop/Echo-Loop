/// 通用单文件音频播放服务。
///
/// 封装 [LocalAudioClipPlayer]，提供简洁的 play/stop API。
/// [play] 返回 Future，播放完成或 [stop] 时 complete。
///
/// 只负责「播」，不持有面向 UI 的播放状态：UI 状态由 [AudioPreviewController]
/// 基于 [play] 的 Future 维护，这样测试替身覆写 [play] 也不会丢状态。
library;

import 'app_logger.dart';
import 'playback_audio_session.dart';
import 'pronunciation/local_audio_clip_player.dart';

/// 通用单文件音频播放服务。
///
/// 每个实例持有自己的播放器，录音回放不会打断共享短音频播放器正在播放的内容。
class AudioPlaybackService {
  /// 原生播放器在首次播放时才创建。
  ///
  /// 回放停止后往往立刻播放下一句或开始录音，因此 iOS 上保留音频输出。
  AudioPlaybackService({
    LocalAudioClipPlayer? player,
    this._audioSession = const PlaybackAudioSession(),
  }) : _player = player ?? LocalAudioClipPlayer(keepsOutputOpen: true);

  final LocalAudioClipPlayer _player;
  final PlaybackAudioSession _audioSession;
  bool _isDisposed = false;

  /// 播放音频文件，返回 Future 在播放完成或被 [stop] 时 complete。
  ///
  /// 文件无法播放时抛出 [StateError]，否则 UI 会把失败当成播放完成。
  Future<void> play(String filePath) async {
    if (_isDisposed) {
      AppLogger.log('AudioPlayback', '播放失败: service 已释放 path=$filePath');
      throw StateError('AudioPlaybackService has been disposed');
    }
    AppLogger.log('AudioPlayback', '开始播放: path=$filePath');
    final result = await _audioSession.hold(
      () => _player.playFile(filePath),
      pause: _player.pause,
      resume: _player.resume,
    );
    AppLogger.log('AudioPlayback', '播放结束: path=$filePath result=${result.name}');
    if (result == AudioPlaybackResult.failed) {
      throw StateError('audio_playback_failed');
    }
  }

  /// 停止播放。
  Future<void> stop() async {
    if (_isDisposed) {
      AppLogger.log('AudioPlayback', '停止播放跳过: service 已释放');
      return;
    }
    await _player.stop();
  }

  /// 释放资源。
  Future<void> dispose() async {
    if (_isDisposed) return;
    _isDisposed = true;
    AppLogger.log('AudioPlayback', '释放播放服务');
    await _player.dispose();
  }
}
