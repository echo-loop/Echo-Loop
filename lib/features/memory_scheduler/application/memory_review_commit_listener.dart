/// 评分提交的同事务观察者端口。
library;

import '../domain/memory_review_event.dart';
import '../domain/memory_schedule.dart';

/// 在评分快照与事件写入的同一事务内被调用，用于记录需要随评分一起提交的派生写入
/// （例如多端同步的待传操作）。抛出异常会回滚整次评分，实现方只应对无法写入的情况抛出。
abstract interface class MemoryReviewCommitListener {
  Future<void> onReviewCommitted(
    MemorySchedule schedule,
    MemoryReviewEvent event,
  );
}
