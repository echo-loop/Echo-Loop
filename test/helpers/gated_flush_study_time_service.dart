import 'dart:async';

import 'mock_providers.dart';

/// 把学习统计的 flush 卡住，复现「退出复习的收尾尚未完成」的窗口期。
class GatedFlushStudyTimeService extends TestStudyTimeService {
  final flushStarted = Completer<void>();
  final releaseFlush = Completer<void>();

  @override
  Future<void> flush() {
    if (!flushStarted.isCompleted) flushStarted.complete();
    return releaseFlush.future;
  }
}
