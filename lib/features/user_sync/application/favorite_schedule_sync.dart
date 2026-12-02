import '../../memory_scheduler/application/memory_scheduler.dart';
import '../../memory_scheduler/config/memory_profiles.dart';
import '../../memory_scheduler/domain/memory_namespaces.dart';
import '../../memory_scheduler/domain/memory_schedule.dart';
import '../../memory_scheduler/domain/memory_scheduler_commands.dart';
import '../../memory_scheduler/domain/memory_subject_ref.dart';
import '../data/favorite_sync_repository.dart';
import '../domain/favorite_sync_model.dart';

/// 把同步带来的收藏调度变化应用到记忆调度：仍有效的确保 active，已删除的归档。
///
/// 变化只是提示，应用前以本机数据为准重新判断：提示与本机状态不一致（例如同步事务已回滚）时跳过，
/// 避免为不存在的收藏创建进入复习的快照，或归档一个实际仍有效的收藏。
Future<void> applyFavoriteScheduleChanges(
  MemoryScheduler scheduler,
  FavoriteSyncRepository favorites,
  List<FavoriteScheduleChange> changes, {
  DateTime Function()? now,
}) async {
  final clock = now ?? DateTime.now;
  for (final change in changes) {
    final isLive = await favorites.isLiveLocally(
      change.entityType,
      change.memorySubjectId,
    );
    if (isLive != change.active) {
      continue;
    }
    final subject = MemorySubjectRef(
      namespace: _namespaceOf(change.entityType),
      subjectId: change.memorySubjectId,
    );
    final schedule = await scheduler.getSchedule(subject);
    if (change.active) {
      if (schedule == null) {
        await scheduler.ensureSchedule(
          EnsureMemoryScheduleCommand(
            subject: subject,
            profile: kFsrsDefaultProfileRef,
            occurredAt: clock().toUtc(),
          ),
        );
      } else if (schedule.status == MemoryScheduleStatus.archived) {
        await scheduler.restore(
          RestoreMemoryScheduleCommand(
            subject: subject,
            restoredAt: clock().toUtc(),
            expectedRevision: schedule.revision,
          ),
        );
      }
    } else if (schedule != null &&
        schedule.status == MemoryScheduleStatus.active) {
      await scheduler.archive(
        ArchiveMemoryScheduleCommand(
          subject: schedule.subject,
          archivedAt: clock().toUtc(),
          expectedRevision: schedule.revision,
        ),
      );
    }
  }
}

String _namespaceOf(String entityType) => switch (entityType) {
  favoriteSentenceEntityType => kSavedSentenceNamespace,
  favoriteWordEntityType => kSavedWordOrPhraseNamespace,
  favoriteSenseGroupEntityType => kSavedSenseGroupNamespace,
  _ => throw ArgumentError.value(entityType, 'entityType', '未知收藏实体类型'),
};
