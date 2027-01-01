import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/media_engine/media_engine_provider.dart';
import '../../../providers/media_playback/media_playback_provider.dart';

/// 小窗画面，与主页面共用同一个播放会话。
///
/// 显示期间临时打开视频轨（主页面可能已隐藏画面），并关闭播放器自带字幕，避免与
/// 小窗字幕重复；移除时恢复主页面原来的设置。
class MiniPlayerVideo extends ConsumerStatefulWidget {
  const MiniPlayerVideo({super.key});

  @override
  ConsumerState<MiniPlayerVideo> createState() => _MiniPlayerVideoState();
}

class _MiniPlayerVideoState extends ConsumerState<MiniPlayerVideo> {
  late final MediaPlayback _playback;
  late final String? _itemId;
  late final bool _wasVideoHidden;
  late final bool _wasSubtitleShown;

  @override
  void initState() {
    super.initState();
    _playback = ref.read(mediaPlaybackProvider.notifier);
    final state = ref.read(mediaPlaybackProvider);
    _itemId = state.audioItem?.id;
    _wasVideoHidden = !state.visualTrackVisible;
    _wasSubtitleShown = state.videoSubtitleVisible;
    // 构建期间不能修改 Provider，延后执行。
    if (_wasVideoHidden || _wasSubtitleShown) scheduleMicrotask(_prepare);
  }

  @override
  void dispose() {
    if (_wasVideoHidden || _wasSubtitleShown) scheduleMicrotask(_restore);
    super.dispose();
  }

  void _prepare() {
    if (!_playback.isCurrentItem(_itemId)) return;
    if (_wasVideoHidden) unawaited(_playback.setVisualTrackVisible(true));
    if (_wasSubtitleShown) unawaited(_playback.setVideoSubtitleVisible(false));
  }

  void _restore() {
    if (!_playback.isCurrentItem(_itemId)) return;
    if (_wasVideoHidden) unawaited(_playback.setVisualTrackVisible(false));
    if (_wasSubtitleShown) unawaited(_playback.setVideoSubtitleVisible(true));
  }

  @override
  Widget build(BuildContext context) {
    final engine = ref.read(mediaEngineProvider.notifier);
    return ColoredBox(
      color: Colors.black,
      child: LayoutBuilder(
        builder: (context, constraints) =>
            engine.buildVideoView(viewportSize: constraints.biggest),
      ),
    );
  }
}
