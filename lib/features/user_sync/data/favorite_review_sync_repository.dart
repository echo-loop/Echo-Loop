import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart';
import '../../../services/app_logger.dart';
import '../../memory_scheduler/domain/memory_namespaces.dart';
import '../domain/favorite_review_sync_model.dart';
import '../domain/payload_sync_handlers.dart';
import '../domain/sync_local_state.dart';
import 'favorite_sync_repository.dart';

const _logTag = 'UserSyncProgress';

/// 一次投影的计数，供同步服务记录日志与决定是否刷新界面。
final class FavoriteReviewProjection {
  const FavoriteReviewProjection({
    this.applied = 0,
    this.archived = 0,
    this.pending = 0,
  });

  /// 写入本机的快照或事件数。
  final int applied;

  /// 因收藏被删除而归档的调度数。
  final int archived;

  /// 本机收藏（或其调度）尚未到达、保留为待挂载的记录数。
  final int pending;

  bool get changesLocalData => applied > 0 || archived > 0;
}

/// 本机一条可同步收藏的复习数据，用于首次选择、补录与会话对账。
final class FavoriteReviewLocalItem {
  const FavoriteReviewLocalItem({
    required this.subject,
    required this.snapshot,
    required this.events,
  });

  final FavoriteReviewSubject subject;

  /// 从未复习（reviewCount = 0）时为 null。
  final FavoriteReviewSnapshot? snapshot;
  final List<FavoriteReviewEventData> events;
}

/// 收藏复习进度的本机读写。只访问传入的 [AppDatabase]，不发起网络请求；
/// 写入在调用方事务中执行。
///
/// 收藏与调度的对应：收藏句的记忆主体即收藏键；词与意群的记忆主体由每台设备各自生成，
/// 通过收藏行查得。投影只改调度快照与事件，不改收藏行。
class FavoriteReviewSyncRepository {
  FavoriteReviewSyncRepository({
    required AppDatabase database,
    required this._favorites,
    DateTime Function()? now,
    String Function()? createId,
  }) : _db = database,
       _now = now ?? DateTime.now,
       _createId = createId ?? const Uuid().v4;

  final AppDatabase _db;
  final FavoriteSyncRepository _favorites;
  final DateTime Function() _now;
  final String Function() _createId;

  /// 调度对应的可同步收藏；不是收藏、收藏已删除或仅本机时返回 null。
  Future<FavoriteReviewSubject?> syncableSubjectOf(
    String namespace,
    String subjectId,
  ) async {
    try {
      switch (namespace) {
        case kSavedSentenceNamespace:
          final row = await _favorites.bookmarkByMemorySubjectId(subjectId);
          if (row == null || row.deletedAt != null) return null;
          if (await _favorites.sentenceDataOf(row) == null) return null;
          return FavoriteReviewSubject(FavoriteReviewKind.sentence, subjectId);
        case kSavedWordOrPhraseNamespace:
          final row =
              await (_db.select(_db.savedWords)
                    ..where((r) => r.memorySubjectId.equals(subjectId)))
                  .getSingleOrNull();
          if (row == null || row.deletedAt != null) return null;
          if (await _favorites.wordDataOf(row) == null) return null;
          return FavoriteReviewSubject(FavoriteReviewKind.word, row.word);
        case kSavedSenseGroupNamespace:
          final row =
              await (_db.select(_db.savedSenseGroups)
                    ..where((r) => r.memorySubjectId.equals(subjectId)))
                  .getSingleOrNull();
          if (row == null || row.deletedAt != null) return null;
          if (await _favorites.senseGroupDataOf(row) == null) return null;
          return FavoriteReviewSubject(
            FavoriteReviewKind.senseGroup,
            row.phraseText,
          );
        default:
          return null;
      }
    } on FormatException catch (error) {
      AppLogger.log(
        _logTag,
        'event=progress_local_only entityType=$favoriteReviewEntityType reason=invalid errorType=${error.runtimeType}',
      );
      return null;
    }
  }

  Future<MemorySchedule?> scheduleById(String id) => (_db.select(
    _db.memorySchedules,
  )..where((row) => row.id.equals(id))).getSingleOrNull();

  Future<MemoryReviewEvent?> eventByOperation(
    String scheduleId,
    String operationId,
  ) =>
      (_db.select(_db.memoryReviewEvents)..where(
            (row) =>
                row.scheduleId.equals(scheduleId) &
                row.operationId.equals(operationId),
          ))
          .getSingleOrNull();

  FavoriteReviewSnapshot snapshotOf(
    FavoriteReviewSubject subject,
    MemorySchedule row,
  ) => FavoriteReviewSnapshot(
    subject: subject,
    phase: row.phase,
    dueAt: row.dueAt,
    lastReviewedAt: row.lastReviewedAt,
    reviewCount: row.reviewCount,
    lapseCount: row.lapseCount,
    profileId: row.profileId,
    profileVersion: row.profileVersion,
    modelId: row.modelId,
    modelStateVersion: row.modelStateVersion,
    modelStateJson: row.modelStateJson,
    createdAt: row.createdAt,
    updatedAt: row.updatedAt,
  );

  FavoriteReviewEventData eventOf(
    FavoriteReviewSubject subject,
    MemoryReviewEvent row,
  ) => FavoriteReviewEventData(
    subject: subject,
    operationId: row.operationId,
    sequence: row.sequence,
    rating: row.rating,
    isLapse: row.isLapse,
    reviewedAt: row.reviewedAt,
    responseTimeMs: row.responseTimeMs,
    profileId: row.profileId,
    profileVersion: row.profileVersion,
    modelId: row.modelId,
    modelStateVersion: row.modelStateVersion,
    dueBefore: row.dueBefore,
    dueAfter: row.dueAfter,
    createdAt: row.createdAt,
  );

  /// 本机全部可同步收藏的复习数据。数据无效的条目被跳过并记录原因。
  Future<List<FavoriteReviewLocalItem>> localItems() async {
    final index = await _FavoriteIndex.load(_db);
    final items = <FavoriteReviewLocalItem>[];
    for (final favorite in await _favorites.syncableLocalItems()) {
      final kind = FavoriteReviewKind.ofFavoriteEntityType(favorite.entityType);
      final subjectId = index.subjectIdOf(kind, favorite.naturalKey);
      final schedule = subjectId == null
          ? null
          : index.schedules[(_namespaceOf(kind), subjectId)];
      if (schedule == null) continue;
      try {
        final subject = FavoriteReviewSubject(kind, favorite.naturalKey);
        final snapshot = snapshotOf(subject, schedule);
        final events =
            await (_db.select(_db.memoryReviewEvents)
                  ..where((row) => row.scheduleId.equals(schedule.id))
                  ..orderBy([(row) => OrderingTerm.asc(row.sequence)]))
                .get();
        items.add(
          FavoriteReviewLocalItem(
            subject: subject,
            snapshot: snapshot.isUploadable ? snapshot : null,
            events: [for (final event in events) eventOf(subject, event)],
          ),
        );
      } on FormatException catch (error) {
        AppLogger.log(
          _logTag,
          'event=progress_local_only entityType=$favoriteReviewEntityType reason=invalid errorType=${error.runtimeType}',
        );
      }
    }
    return items;
  }

  /// 投影权威快照。远端排序键大于本机才替换；收藏未到达时待挂载。
  /// 删除记录（收藏被删除的级联）只在本机收藏也已删除时归档调度，避免误伤重新收藏的条目。
  Future<FavoriteReviewProjection> projectSnapshots(
    List<SyncAuthoritativeRecord> records,
  ) async {
    if (records.isEmpty) return const FavoriteReviewProjection();
    final index = await _FavoriteIndex.load(_db);
    var applied = 0;
    var archived = 0;
    var pending = 0;
    for (final record in records) {
      final payload = syncPayloadOf(record.data);
      if (record.deleted) {
        final subject = decodeFavoriteReviewDelete(payload);
        if (await _archiveIfFavoriteGone(index, subject)) archived++;
        continue;
      }
      final outcome = await _applySnapshot(
        index,
        FavoriteReviewSnapshot.decode(payload),
        force: false,
      );
      switch (outcome) {
        case _SnapshotOutcome.applied:
          applied++;
        case _SnapshotOutcome.pending:
          pending++;
        case _SnapshotOutcome.unchanged:
          break;
      }
    }
    return FavoriteReviewProjection(
      applied: applied,
      archived: archived,
      pending: pending,
    );
  }

  /// 本机快照未被云端接受（conflict 或意图未生效）时，以权威基线恢复本机调度。
  Future<bool> restoreSnapshot(SyncAuthoritativeRecord record) async {
    if (record.deleted) return false;
    final index = await _FavoriteIndex.load(_db);
    final outcome = await _applySnapshot(
      index,
      FavoriteReviewSnapshot.decode(syncPayloadOf(record.data)),
      force: true,
    );
    return outcome == _SnapshotOutcome.applied;
  }

  /// 投影权威评分事件：按 operationId 去重插入，内容不改写。插入后按 reviewedAt
  /// （再按 operationId）重排该调度的设备内序号，保证 (scheduleId, sequence) 唯一。
  Future<FavoriteReviewProjection> projectEvents(
    List<SyncAuthoritativeRecord> records,
  ) async {
    if (records.isEmpty) return const FavoriteReviewProjection();
    final index = await _FavoriteIndex.load(_db);
    final known = <(String, String)>{
      for (final row
          in await (_db.selectOnly(_db.memoryReviewEvents)..addColumns([
                _db.memoryReviewEvents.scheduleId,
                _db.memoryReviewEvents.operationId,
              ]))
              .get())
        (
          row.read(_db.memoryReviewEvents.scheduleId)!,
          row.read(_db.memoryReviewEvents.operationId)!,
        ),
    };
    final touched = <String>{};
    var applied = 0;
    var pending = 0;
    for (final record in records) {
      if (record.deleted) continue;
      final event = FavoriteReviewEventData.decode(syncPayloadOf(record.data));
      final subjectId = index.subjectIdOf(
        event.subject.kind,
        event.subject.favoriteKey,
        allowWithoutFavorite: true,
      );
      final schedule = subjectId == null
          ? null
          : index.schedules[(_namespaceOf(event.subject.kind), subjectId)];
      if (schedule == null) {
        pending++;
        continue;
      }
      if (!known.add((schedule.id, event.operationId))) continue;
      await _db
          .into(_db.memoryReviewEvents)
          .insert(
            MemoryReviewEventsCompanion.insert(
              id: _createId(),
              scheduleId: schedule.id,
              sequence: await _db.memoryScheduleDao.nextEventSequence(
                schedule.id,
              ),
              operationId: event.operationId,
              rating: event.rating,
              isLapse: event.isLapse,
              reviewedAt: DateTime.parse(event.reviewedAt),
              responseTimeMs: Value(event.responseTimeMs),
              profileId: event.profileId,
              profileVersion: event.profileVersion,
              modelId: event.modelId,
              modelStateVersion: event.modelStateVersion,
              dueBefore: DateTime.parse(event.dueBefore),
              dueAfter: DateTime.parse(event.dueAfter),
              // 仅本机有意义：远端事件不对应本机快照修订，取插入时的修订号。
              scheduleRevisionAfter: schedule.revision < 1
                  ? 1
                  : schedule.revision,
              createdAt: DateTime.parse(event.createdAt),
            ),
          );
      touched.add(schedule.id);
      applied++;
    }
    for (final scheduleId in touched) {
      await _resequence(scheduleId);
    }
    return FavoriteReviewProjection(applied: applied, pending: pending);
  }

  /// 退出登录：清空收藏的复习调度与评分事件（事件随调度级联删除），不生成云端删除。
  Future<int> clearAll() => (_db.delete(
    _db.memorySchedules,
  )..where((row) => row.namespace.isIn(kSavedContentNamespaces))).go();

  Future<_SnapshotOutcome> _applySnapshot(
    _FavoriteIndex index,
    FavoriteReviewSnapshot remote, {
    required bool force,
  }) async {
    final subject = remote.subject;
    final favorite = index.favoriteOf(subject.kind, subject.favoriteKey);
    final subjectId = favorite?.subjectId;
    if (favorite == null || subjectId == null) return _SnapshotOutcome.pending;
    final namespace = _namespaceOf(subject.kind);
    final current = index.schedules[(namespace, subjectId)];
    // 本机时间按秒存储；按本机精度比较，避免亚秒差异导致每轮重复投影。
    final stored = _atLocalPrecision(remote);
    if (current != null && !force) {
      final local = snapshotOf(subject, current);
      if (!stored.order.isNewerThan(local.order)) {
        return _SnapshotOutcome.unchanged;
      }
    }
    final fields = MemorySchedulesCompanion(
      profileId: Value(stored.profileId),
      profileVersion: Value(stored.profileVersion),
      modelId: Value(stored.modelId),
      modelStateVersion: Value(stored.modelStateVersion),
      modelStateJson: Value(stored.modelStateJson),
      phase: Value(stored.phase),
      dueAt: Value(DateTime.parse(stored.dueAt)),
      lastReviewedAt: Value(
        stored.lastReviewedAt == null
            ? null
            : DateTime.parse(stored.lastReviewedAt!),
      ),
      reviewCount: Value(stored.reviewCount),
      lapseCount: Value(stored.lapseCount),
      createdAt: Value(DateTime.parse(stored.createdAt)),
      updatedAt: Value(DateTime.parse(stored.updatedAt)),
    );
    if (current != null) {
      // 保留本机生命周期状态（收藏在回收站时仍为归档），修订号递增使进行中的评分 CAS 失效。
      await (_db.update(_db.memorySchedules)
            ..where((row) => row.id.equals(current.id)))
          .write(fields.copyWith(revision: Value(current.revision + 1)));
    } else {
      final archivedAt = favorite.isLive ? null : _now().toUtc();
      await _db
          .into(_db.memorySchedules)
          .insert(
            fields.copyWith(
              id: Value(_createId()),
              namespace: Value(namespace),
              subjectId: Value(subjectId),
              status: Value(favorite.isLive ? 'active' : 'archived'),
              archivedAt: Value(archivedAt),
              revision: const Value(0),
            ),
          );
    }
    index.schedules[(namespace, subjectId)] =
        await (_db.select(_db.memorySchedules)..where(
              (row) =>
                  row.namespace.equals(namespace) &
                  row.subjectId.equals(subjectId),
            ))
            .getSingle();
    return _SnapshotOutcome.applied;
  }

  Future<bool> _archiveIfFavoriteGone(
    _FavoriteIndex index,
    FavoriteReviewSubject subject,
  ) async {
    final favorite = index.favoriteOf(subject.kind, subject.favoriteKey);
    if (favorite != null && favorite.isLive) return false;
    final subjectId = index.subjectIdOf(
      subject.kind,
      subject.favoriteKey,
      allowWithoutFavorite: true,
    );
    if (subjectId == null) return false;
    final namespace = _namespaceOf(subject.kind);
    final schedule = index.schedules[(namespace, subjectId)];
    if (schedule == null || schedule.status != 'active') return false;
    final now = _now().toUtc();
    await (_db.update(_db.memorySchedules)..where(
          (row) => row.id.equals(schedule.id) & row.status.equals('active'),
        ))
        .write(
          MemorySchedulesCompanion(
            status: const Value('archived'),
            archivedAt: Value(now),
            updatedAt: Value(now),
            revision: Value(schedule.revision + 1),
          ),
        );
    return true;
  }

  /// 两步改写序号：先整体移出现有区间，再按时间顺序写回 1..n，避免中途违反唯一约束。
  Future<void> _resequence(String scheduleId) async {
    final events =
        await (_db.select(_db.memoryReviewEvents)
              ..where((row) => row.scheduleId.equals(scheduleId))
              ..orderBy([
                (row) => OrderingTerm.asc(row.reviewedAt),
                (row) => OrderingTerm.asc(row.operationId),
              ]))
            .get();
    final offset =
        events.fold<int>(
          0,
          (max, row) => row.sequence > max ? row.sequence : max,
        ) +
        events.length;
    await (_db.update(
      _db.memoryReviewEvents,
    )..where((row) => row.scheduleId.equals(scheduleId))).write(
      MemoryReviewEventsCompanion.custom(
        sequence: _db.memoryReviewEvents.sequence + Constant(offset),
      ),
    );
    for (final (index, event) in events.indexed) {
      await (_db.update(_db.memoryReviewEvents)
            ..where((row) => row.id.equals(event.id)))
          .write(MemoryReviewEventsCompanion(sequence: Value(index + 1)));
    }
  }

  FavoriteReviewSnapshot _atLocalPrecision(FavoriteReviewSnapshot remote) {
    DateTime seconds(String value) {
      final parsed = DateTime.parse(value);
      return DateTime.fromMillisecondsSinceEpoch(
        parsed.millisecondsSinceEpoch ~/ 1000 * 1000,
        isUtc: true,
      );
    }

    return FavoriteReviewSnapshot(
      subject: remote.subject,
      phase: remote.phase,
      dueAt: seconds(remote.dueAt),
      lastReviewedAt: remote.lastReviewedAt == null
          ? null
          : seconds(remote.lastReviewedAt!),
      reviewCount: remote.reviewCount,
      lapseCount: remote.lapseCount,
      profileId: remote.profileId,
      profileVersion: remote.profileVersion,
      modelId: remote.modelId,
      modelStateVersion: remote.modelStateVersion,
      modelStateJson: remote.modelStateJson,
      createdAt: seconds(remote.createdAt),
      updatedAt: seconds(remote.updatedAt),
    );
  }
}

enum _SnapshotOutcome { applied, unchanged, pending }

String _namespaceOf(FavoriteReviewKind kind) => switch (kind) {
  FavoriteReviewKind.sentence => kSavedSentenceNamespace,
  FavoriteReviewKind.word => kSavedWordOrPhraseNamespace,
  FavoriteReviewKind.senseGroup => kSavedSenseGroupNamespace,
};

/// 本机收藏行（含回收站）与它的记忆主体。
final class _LocalFavorite {
  const _LocalFavorite(this.subjectId, {required this.isLive});

  final String? subjectId;
  final bool isLive;
}

/// 一次投影内的收藏与调度索引，批量读取，避免逐条查询。
final class _FavoriteIndex {
  _FavoriteIndex(
    this._sentences,
    this._words,
    this._senseGroups,
    this.schedules,
  );

  static Future<_FavoriteIndex> load(AppDatabase db) async {
    final sentences = <String, _LocalFavorite>{
      for (final row in await db.select(db.bookmarks).get())
        if (row.memorySubjectId case final id?)
          id: _LocalFavorite(id, isLive: row.deletedAt == null),
    };
    final words = <String, _LocalFavorite>{
      for (final row in await db.select(db.savedWords).get())
        row.word: _LocalFavorite(
          row.memorySubjectId,
          isLive: row.deletedAt == null,
        ),
    };
    final senseGroups = <String, _LocalFavorite>{
      for (final row in await db.select(db.savedSenseGroups).get())
        row.phraseText: _LocalFavorite(
          row.memorySubjectId,
          isLive: row.deletedAt == null,
        ),
    };
    final schedules = <(String, String), MemorySchedule>{
      for (final row in await (db.select(
        db.memorySchedules,
      )..where((row) => row.namespace.isIn(kSavedContentNamespaces))).get())
        (row.namespace, row.subjectId): row,
    };
    return _FavoriteIndex(sentences, words, senseGroups, schedules);
  }

  final Map<String, _LocalFavorite> _sentences;
  final Map<String, _LocalFavorite> _words;
  final Map<String, _LocalFavorite> _senseGroups;
  final Map<(String, String), MemorySchedule> schedules;

  _LocalFavorite? favoriteOf(FavoriteReviewKind kind, String favoriteKey) =>
      switch (kind) {
        FavoriteReviewKind.sentence => _sentences[favoriteKey],
        FavoriteReviewKind.word => _words[favoriteKey],
        FavoriteReviewKind.senseGroup => _senseGroups[favoriteKey],
      };

  /// 收藏对应的记忆主体。收藏句的主体就是收藏键，收藏已删除时仍可找到其归档调度；
  /// 词与意群的主体由本机生成，必须有收藏行。
  String? subjectIdOf(
    FavoriteReviewKind kind,
    String favoriteKey, {
    bool allowWithoutFavorite = false,
  }) {
    final favorite = favoriteOf(kind, favoriteKey);
    if (favorite != null) return favorite.subjectId;
    return allowWithoutFavorite && kind == FavoriteReviewKind.sentence
        ? favoriteKey
        : null;
  }
}

/// 是否为收藏内容的调度命名空间；只有收藏的复习参与同步。
bool isFavoriteNamespace(String namespace) =>
    kSavedContentNamespaces.contains(namespace);
