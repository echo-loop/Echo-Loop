import '../../database/daos/audio_item_dao.dart';
import '../../models/sense_group_range_playback.dart';
import '../playback_audio_session.dart';
import 'local_audio_clip_player.dart';
import 'local_audio_range_player.dart';

/// 使用共享短音频播放器试听句子与意群区间，供句子讲解页和收藏句复习使用。
class LocalAudioSenseGroupRangePlayback
    implements
        SenseGroupRangePlayback,
        ResumableSentenceRangePlayback,
        LiveSpeedRangePlayback {
  /// [playbackSpeed] 在每次播放时读取，用于调用方没有指定速度的播放。
  /// [audioSession] 不为空时，播放期间占用系统音频会话并响应中断。
  LocalAudioSenseGroupRangePlayback({
    required AudioItemDao audioItemDao,
    required LocalAudioClipPlayer audioClipPlayer,
    double Function() playbackSpeed = _defaultPlaybackSpeed,
    PlaybackAudioSession? audioSession,
  }) : _playbackSpeed = playbackSpeed,
       _audioSession = audioSession,
       _audioClipPlayer = audioClipPlayer,
       _rangePlayer = LocalAudioRangePlayer(
         audioItemDao: audioItemDao,
         audioClipPlayer: audioClipPlayer,
       );

  static double _defaultPlaybackSpeed() => 1.0;

  final double Function() _playbackSpeed;
  final PlaybackAudioSession? _audioSession;
  final LocalAudioClipPlayer _audioClipPlayer;
  final LocalAudioRangePlayer _rangePlayer;

  @override
  Duration get currentPosition => _audioClipPlayer.currentPosition;

  @override
  Future<void> play(
    String audioItemId,
    Duration start,
    Duration end, {
    double? speed,
  }) => _playRange(audioItemId, start, end, speed: speed);

  @override
  Future<void> playFromPosition(
    String audioItemId,
    Duration start,
    Duration end,
    Duration position,
  ) => _playRange(
    audioItemId,
    position >= start && position < end ? position : start,
    end,
  );

  Future<void> _playRange(
    String audioItemId,
    Duration start,
    Duration end, {
    double? speed,
  }) async {
    Future<AudioPlaybackResult> play() => _rangePlayer.play(
      audioItemId: audioItemId,
      start: start,
      end: end,
      speed: speed ?? _playbackSpeed(),
      playbackKey:
          'sentence-range:$audioItemId:'
          '${start.inMilliseconds}:${end.inMilliseconds}',
    );
    final audioSession = _audioSession;
    final result = audioSession == null
        ? await play()
        : await audioSession.hold(
            play,
            // 停止会保留位置并结束本次请求，按钮随之回到可播放状态。
            pause: _audioClipPlayer.stop,
          );
    // 文件缺失或解码失败须让调用方知道，讲解页据此提示用户。
    if (result == AudioPlaybackResult.failed) {
      throw StateError('range_playback_failed:$audioItemId');
    }
  }

  @override
  Future<void> cancel() => _audioClipPlayer.stop();

  @override
  Future<void> setPlaybackSpeed(double speed) =>
      _audioClipPlayer.setSpeed(speed);
}
