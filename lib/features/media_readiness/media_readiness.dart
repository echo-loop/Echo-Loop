/// 学习计划页所需的媒体就绪状态。
///
/// 只有 [MediaReady] 才允许加载学习内容；其它状态由占位页展示。
/// 使用 sealed class，便于 `switch` 穷举。
sealed class MediaReadiness {
  const MediaReadiness();

  /// 素材还在等待下载、正在下载或可以重新下载：下载完成后即可播放原声。
  bool get isAwaitingDownload => switch (this) {
    MediaNotDownloaded() ||
    MediaQueued() ||
    MediaDownloading() ||
    MediaFailed() => true,
    MediaChecking() ||
    MediaReady() ||
    MediaUnavailable() ||
    MediaFileMissing() ||
    MediaItemMissing() => false,
  };
}

/// 条目已有本地音频路径，正在校验文件是否存在。
final class MediaChecking extends MediaReadiness {
  const MediaChecking();
}

/// 媒体已就绪，可以学习。
final class MediaReady extends MediaReadiness {
  const MediaReady();
}

/// 尚未开始下载（需要 ensure）。
final class MediaNotDownloaded extends MediaReadiness {
  const MediaNotDownloaded();
}

/// 本条目已提交但尚未开始下载：正在等待下载队列的并发名额。
final class MediaQueued extends MediaReadiness {
  const MediaQueued();
}

/// 本条目正在下载。[progress] 为 0..1；null 表示总大小未知的不定态。
final class MediaDownloading extends MediaReadiness {
  const MediaDownloading({this.progress, this.speedBytesPerSecond});

  final double? progress;

  /// 最近窗口内的平均下载速度（字节/秒）；采样不足时为 null。
  final double? speedBytesPerSecond;
}

/// 本条目下载失败，可以重试。
final class MediaFailed extends MediaReadiness {
  const MediaFailed(this.error);

  final Object error;
}

/// 社区文件已下架，无法再下载。
final class MediaUnavailable extends MediaReadiness {
  const MediaUnavailable();
}

/// 条目记录了媒体路径，但文件已不存在；或条目既没有媒体也无法下载。
final class MediaFileMissing extends MediaReadiness {
  const MediaFileMissing();
}

/// 音频库中找不到该条目。
final class MediaItemMissing extends MediaReadiness {
  const MediaItemMissing();
}

/// 来源句素材尚未下载、无法播放原声的一次性通知。
///
/// 按实例区分：同一素材再次播放时创建新实例，页面才会再次提示。
class SourceDownloadNotice {
  SourceDownloadNotice(this.audioItemId);

  final String audioItemId;
}
