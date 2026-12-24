import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../database/providers.dart';
import '../models/sense_group_range_playback.dart';
import '../services/playback_audio_session.dart';
import '../services/pronunciation/local_audio_sense_group_range_playback.dart';
import 'short_audio_player_provider.dart';

/// 讲解组件的区间播放入口。
///
/// 默认使用共享短音频播放器；学习任务与视频会话在页面子树通过 override 选择自身实现。
final senseGroupRangePlaybackProvider = Provider<SenseGroupRangePlayback>(
  (ref) => LocalAudioSenseGroupRangePlayback(
    audioItemDao: ref.read(audioItemDaoProvider),
    audioClipPlayer: ref.read(shortAudioPlayerProvider),
    audioSession: const PlaybackAudioSession(),
  ),
);
