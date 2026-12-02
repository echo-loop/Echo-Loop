import '../../../services/app_logger.dart';
import '../../memory_scheduler/application/memory_review_commit_listener.dart';
import '../../memory_scheduler/domain/memory_review_event.dart';
import '../../memory_scheduler/domain/memory_schedule.dart';
import '../data/favorite_review_sync_repository.dart';
import '../data/sync_repository.dart';
import '../domain/favorite_review_sync_model.dart';
import '../domain/initial_sync_plan.dart';
import '../domain/payload_sync_handlers.dart';
import '../domain/sync_entity_handler.dart';
import '../domain/sync_local_state.dart';
import '../domain/sync_protocol.dart';

const _logTag = 'UserSyncProgress';

void _log(String message) => AppLogger.log(_logTag, message);

/// 收藏复习的出站入口：评分在记忆调度的提交事务内调用 [onReviewCommitted]，
/// 待传操作与评分同事务提交。也负责首次选择、补录与会话对账时上传本机存量。
///
/// 只有当前账号的首次计划已纳入收藏复习实体、同步开关开启且收藏可同步时才入队；
/// 其余情况只写本机，之后由补录或对账上传。
class FavoriteReviewSyncOutbox implements MemoryReviewCommitListener {
  FavoriteReviewSyncOutbox({
    required this._repository,
    required this._reviews,
    required this._activeUserId,
    required this._isSyncEnabled,
  });

  final SyncRepository _repository;
  final FavoriteReviewSyncRepository _reviews;
  final String? Function() _activeUserId;
  final bool Function() _isSyncEnabled;

  @override
  Future<void> onReviewCommitted(
    MemorySchedule schedule,
    MemoryReviewEvent event,
  ) async {
    if (!isFavoriteNamespace(schedule.subject.namespace)) return;
    final scope = await _activeScope();
    if (scope == null) return;
    final subject = await _reviews.syncableSubjectOf(
      schedule.subject.namespace,
      schedule.subject.subjectId,
    );
    if (subject == null) {
      _log(
        'event=progress_local_only entityType=$favoriteReviewEntityType reason=unsyncable',
      );
      return;
    }
    // 以刚写入的行构造载荷，与投影、对账读取的本机数据完全一致。
    final scheduleRow = await _reviews.scheduleById(schedule.id);
    final eventRow = await _reviews.eventByOperation(
      schedule.id,
      event.operationId,
    );
    if (scheduleRow == null || eventRow == null) {
      throw StateError('评分事务内找不到刚写入的调度或事件');
    }
    try {
      final eventData = _reviews.eventOf(subject, eventRow);
      final snapshot = _reviews.snapshotOf(subject, scheduleRow);
      await _enqueue(
        scope,
        favoriteReviewEventEntityType,
        eventData.naturalKey,
        eventData.toData(),
      );
      if (snapshot.isUploadable) {
        await _enqueue(
          scope,
          favoriteReviewEntityType,
          snapshot.naturalKey,
          snapshot.toData(),
        );
      }
    } on FormatException catch (error) {
      // 一条无法同步的评分不能阻断本机复习。
      _log(
        'event=progress_local_only entityType=$favoriteReviewEntityType reason=invalid errorType=${error.runtimeType}',
      );
    }
  }

  /// 上传本机有而云端缺少（或本机更新）的复习数据。[include] 限定参与的收藏，
  /// 例如「以云端为准」时只上传云端仍存在的收藏，避免必然被拒绝的上传。
  Future<({int snapshots, int events})> enqueueMissing(
    SyncScope scope,
    List<SyncAuthoritativeRecord> records, {
    required bool snapshots,
    required bool events,
    bool Function(FavoriteReviewSubject subject)? include,
  }) async {
    final cloudSnapshots = <String, SyncAuthoritativeRecord>{
      for (final record in records)
        if (record.entityType == favoriteReviewEntityType && !record.deleted)
          record.naturalKey: record,
    };
    final cloudEvents = {
      for (final record in records)
        if (record.entityType == favoriteReviewEventEntityType &&
            !record.deleted)
          record.naturalKey,
    };
    final pending = {
      for (final entry in await _repository.pendingMutations(scope))
        if (isFavoriteReviewEntityType(entry.mutation.entityType))
          (entry.mutation.entityType, entry.mutation.naturalKey),
    };
    var snapshotCount = 0;
    var eventCount = 0;
    for (final item in await _reviews.localItems()) {
      if (include != null && !include(item.subject)) continue;
      final snapshot = item.snapshot;
      if (snapshots &&
          snapshot != null &&
          !pending.contains((favoriteReviewEntityType, snapshot.naturalKey)) &&
          _isNewerThanCloud(snapshot, cloudSnapshots[snapshot.naturalKey])) {
        await _enqueue(
          scope,
          favoriteReviewEntityType,
          snapshot.naturalKey,
          snapshot.toData(),
        );
        snapshotCount++;
      }
      if (!events) continue;
      for (final event in item.events) {
        if (cloudEvents.contains(event.naturalKey) ||
            pending.contains((
              favoriteReviewEventEntityType,
              event.naturalKey,
            ))) {
          continue;
        }
        await _enqueue(
          scope,
          favoriteReviewEventEntityType,
          event.naturalKey,
          event.toData(),
        );
        eventCount++;
      }
    }
    return (snapshots: snapshotCount, events: eventCount);
  }

  bool _isNewerThanCloud(
    FavoriteReviewSnapshot local,
    SyncAuthoritativeRecord? cloud,
  ) {
    if (cloud == null) return true;
    final remote = FavoriteReviewSnapshot.decode(syncPayloadOf(cloud.data));
    return local.order.isNewerThan(remote.order);
  }

  Future<void> _enqueue(
    SyncScope scope,
    String entityType,
    String naturalKey,
    Map<String, Object?> data,
  ) async {
    await _repository.enqueue(
      scope: scope,
      entityType: entityType,
      naturalKey: naturalKey,
      action: 'upsert',
      baseVersion: null,
      data: data,
      writeLocal: (_) async {},
    );
  }

  Future<SyncScope?> _activeScope() async {
    final userId = _activeUserId();
    if (userId == null || !_isSyncEnabled()) return null;
    final client = await _repository.clientForUser(userId);
    final planJson = client?.initialSyncPlanJson;
    if (client == null || planJson == null) return null;
    final planned = InitialSyncPlan.decode(planJson).entityTypes;
    return favoriteReviewEntityTypes.every(planned.contains)
        ? client.scope
        : null;
  }
}

/// 收藏复习实体接入同步核心：两个 Handler、首次选择与补录规划、投影与冲突恢复。
///
/// 由同步服务在每个会话创建；[ensureCurrent] 在会话已失效时抛出，使所在事务回滚；
/// [onLocalChanged] 通知本机数据已变化，由服务统一刷新界面。
final class FavoriteReviewSyncRegistration {
  FavoriteReviewSyncRegistration({
    required this._repository,
    required this._reviews,
    required this._outbox,
    required this._ensureCurrent,
    required this._onLocalChanged,
  });

  final SyncRepository _repository;
  final FavoriteReviewSyncRepository _reviews;
  final FavoriteReviewSyncOutbox _outbox;
  final void Function() _ensureCurrent;
  final void Function() _onLocalChanged;

  late final SyncEntityHandler snapshotHandler = PayloadSyncHandler.snapshot(
    entityType: favoriteReviewEntityType,
    keyOfUpsert: (payload) => FavoriteReviewSnapshot.decode(payload).naturalKey,
    keyOfDelete: (payload) => decodeFavoriteReviewDelete(payload).naturalKey,
    project: _projectSnapshots,
    onIntentFailed: _onSnapshotFailed,
  );

  late final SyncEntityHandler eventHandler = PayloadSyncHandler.appendOnly(
    entityType: favoriteReviewEventEntityType,
    keyOfUpsert: (payload) =>
        FavoriteReviewEventData.decode(payload).naturalKey,
    project: _projectEvents,
    onIntentFailed: _onEventFailed,
  );

  /// 首次选择与升级补录：复习状态按 LWW 与追加合并，不随策略删除任何一端的数据
  /// （契约 §5.5）。「以云端为准」时本机独有的收藏会被删除，因此只上传云端仍有的收藏。
  Future<String?> plan(
    String entityType,
    SyncScope scope,
    InitialSyncStrategy strategy,
    List<SyncAuthoritativeRecord> records, {
    required bool isUpgrade,
  }) async {
    _ensureCurrent();
    final cloudFavorites = {
      for (final record in records)
        if (!record.deleted) (record.entityType, record.naturalKey),
    };
    final onlyCloudFavorites =
        !isUpgrade && strategy == InitialSyncStrategy.cloud;
    final uploads = await _outbox.enqueueMissing(
      scope,
      records,
      snapshots: entityType == favoriteReviewEntityType,
      events: entityType == favoriteReviewEventEntityType,
      include: onlyCloudFavorites
          ? (subject) => cloudFavorites.contains((
              subject.kind.favoriteEntityType,
              subject.favoriteKey,
            ))
          : null,
    );
    _log(
      'event=progress_backfill_planned entityType=$entityType upgrade=$isUpgrade snapshots=${uploads.snapshots} events=${uploads.events}',
    );
    return null;
  }

  /// 会话建立后的对账：补上同步未生效期间（开关关闭、计划未纳入）的本机复习。
  Future<void> reconcile(SyncScope scope) async {
    final uploads = await _outbox.enqueueMissing(
      scope,
      await _repository.authoritativeRecords(scope),
      snapshots: true,
      events: true,
    );
    _log(
      'event=progress_reconciled entityType=$favoriteReviewEntityType snapshots=${uploads.snapshots} events=${uploads.events}',
    );
  }

  /// 收藏补投影之后重新投影复习数据（收藏晚到时的待挂载）。
  Future<void> reproject(SyncScope scope) async {
    final records = await _repository.authoritativeRecords(scope);
    await _projectSnapshots(scope, [
      for (final record in records)
        if (record.entityType == favoriteReviewEntityType) record,
    ]);
    await _projectEvents(scope, [
      for (final record in records)
        if (record.entityType == favoriteReviewEventEntityType) record,
    ]);
  }

  Future<void> _projectSnapshots(
    SyncScope scope,
    List<SyncAuthoritativeRecord> records,
  ) async {
    _ensureCurrent();
    final projection = await _reviews.projectSnapshots(
      await _withoutPendingIntents(scope, favoriteReviewEntityType, records),
    );
    _ensureCurrent();
    _report(favoriteReviewEntityType, projection);
  }

  Future<void> _projectEvents(
    SyncScope scope,
    List<SyncAuthoritativeRecord> records,
  ) async {
    _ensureCurrent();
    final projection = await _reviews.projectEvents(
      await _withoutPendingIntents(
        scope,
        favoriteReviewEventEntityType,
        records,
      ),
    );
    _ensureCurrent();
    _report(favoriteReviewEventEntityType, projection);
  }

  /// 本机仍有未确认的同键操作时不接收远端投影：该操作推送后成为云端结果。
  /// 已确定失败的操作不再阻挡，云端记录随后按排序键恢复本机（契约 §5.3）。
  Future<List<SyncAuthoritativeRecord>> _withoutPendingIntents(
    SyncScope scope,
    String entityType,
    List<SyncAuthoritativeRecord> records,
  ) async {
    final pending = {
      for (final entry in await _repository.pendingMutations(scope))
        if (entry.mutation.entityType == entityType && !entry.isFailed)
          entry.mutation.naturalKey,
    };
    if (pending.isEmpty) return records;
    return [
      for (final record in records)
        if (!pending.contains(record.naturalKey)) record,
    ];
  }

  void _report(String entityType, FavoriteReviewProjection projection) {
    if (projection.applied > 0) {
      _log(
        'event=progress_projected entityType=$entityType action=upsert count=${projection.applied}',
      );
    }
    if (projection.archived > 0) {
      _log(
        'event=progress_projected entityType=$entityType action=delete count=${projection.archived}',
      );
    }
    if (projection.pending > 0) {
      _log(
        'event=progress_pending entityType=$entityType reason=favorite-unavailable count=${projection.pending}',
      );
    }
    if (projection.changesLocalData) _onLocalChanged();
  }

  /// 快照未生效：conflict 或意图未保留时以权威基线恢复本机；rejected（如收藏不存在）
  /// 不重试，保留本机调度。
  Future<void> _onSnapshotFailed(
    SyncScope scope,
    SyncJournalEntry entry,
  ) async {
    _ensureCurrent();
    final result = entry.result;
    if (result is SyncMutationRejected) {
      // 收藏在云端不存在（favoriteNotFoundCode）等：保留本机调度，不自动重试。
      _log(
        'event=progress_rejected entityType=$favoriteReviewEntityType code=${result.code}',
      );
      return;
    }
    _log(
      'event=progress_conflict entityType=$favoriteReviewEntityType currentState=${result is SyncMutationConflict ? result.currentState : 'unknown'}',
    );
    final baseline = (await _repository.authoritativeRecords(scope))
        .where(
          (record) =>
              record.entityType == favoriteReviewEntityType &&
              record.naturalKey == entry.mutation.naturalKey,
        )
        .firstOrNull;
    if (baseline != null && await _reviews.restoreSnapshot(baseline)) {
      _onLocalChanged();
    }
  }

  /// 事件内容由设备唯一生成，冲突或拒绝通常不会发生；保留本机事件，只记录诊断日志。
  Future<void> _onEventFailed(SyncScope scope, SyncJournalEntry entry) async {
    final result = entry.result;
    if (result is SyncMutationRejected) {
      _log(
        'event=progress_rejected entityType=$favoriteReviewEventEntityType code=${result.code}',
      );
      return;
    }
    _log(
      'event=progress_conflict entityType=$favoriteReviewEventEntityType currentState=${result is SyncMutationConflict ? result.currentState : 'unknown'}',
    );
  }
}
