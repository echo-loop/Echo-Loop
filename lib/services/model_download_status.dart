/// 下载模型资源时共享的状态。
library;

/// 模型资源的下载状态。
enum ModelDownloadStatus { notDownloaded, downloading, downloaded, failed }

/// 模型资源的下载进度。
class ModelDownloadProgress {
  /// 创建下载进度快照。
  const ModelDownloadProgress({
    required this.status,
    this.progress = 0,
    this.error,
  });

  /// 当前下载状态。
  final ModelDownloadStatus status;

  /// 下载进度，范围为 0 到 1。
  final double progress;

  /// 下载失败时的错误信息。
  final String? error;

  /// 尚未开始下载。
  static const notDownloaded = ModelDownloadProgress(
    status: ModelDownloadStatus.notDownloaded,
  );
}
