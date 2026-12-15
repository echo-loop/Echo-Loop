import '../../../database/daos/study_statistics_dao.dart';
import '../../../database/tables/study_time_owner_records.dart';
import '../../../services/app_logger.dart';
import '../data/sync_repository.dart';
import '../domain/initial_sync_plan.dart';
import '../domain/payload_sync_handlers.dart';
import '../domain/study_time_sync_model.dart';
import '../domain/sync_entity_handler.dart';
import '../domain/sync_local_state.dart';
import '../domain/sync_protocol.dart';
import '../domain/sync_snapshot_order.dart';

const _logTag = 'UserSyncProgress';

void _log(String message) => AppLogger.log(_logTag, message);

/// 学习时长的拥有者端口与出站入口（契约 §5.1、§5.4）。
///
/// 拥有者是当前账号在本机的同步设备标识；未登录或尚无同步身份时为占位拥有者。
/// 学习统计写入事务内调用 [onOwnerRowsChanged]，当前设备的拥有者行变化与待传操作
/// 同事务提交，同一键只保留最新快照（未发送的操作被改写）。只有首次计划已纳入
/// 学习时长实体、同步开关开启时才入队；其余情况只写本机，之后由补录或对账上传。
class StudyTimeSyncOutbox implements StudyTimeOwnership {
  StudyTimeSyncOutbox({
    required this._repository,
    required this._statistics,
    required this._activeUserId,
    required this._isSyncEnabled,
  });

  final SyncRepository _repository;
  final StudyStatisticsDao _statistics;
  final String? Function() _activeUserId;
  final bool Function() _isSyncEnabled;

  @override
  Future<String> currentOwner() async {
    final userId = _activeUserId();
    if (userId == null) return studyTimeLocalOwner;
    final client = await _repository.clientForUser(userId);
    return client?.scope.clientId ?? studyTimeLocalOwner;
  }

  @override
  Future<void> onOwnerRowsChanged(
    String ownerId,
    List<StudyTimeOwnerRow> rows,
  ) async {
    final scope = await _activeScope();
    if (scope == null || scope.clientId != ownerId) return;
    await _enqueueRows(scope, rows);
  }

  /// 同步身份建立时把占位拥有者的行并入该身份（契约 §5.4），计划已纳入时入队上传。
  /// 并入与入队同事务提交；[isCurrent] 为假时整体回滚。
  Future<void> adoptLocalRows(
    SyncScope scope, {
    required bool Function() isCurrent,
  }) => _repository.inSession(isCurrent, () async {
    final merged = await _statistics.mergeOwnerRows(
      from: studyTimeLocalOwner,
      to: scope.clientId,
    );
    if (merged.isEmpty) return;
    _log('event=study_time_owner_renamed from=local rows=${merged.length}');
    await onOwnerRowsChanged(scope.clientId, merged);
  });

  /// 首次选择前更换身份：旧身份从未上传学习时长（计划尚未保存），整体改名为新身份。
  Future<void> renameOwner({required String from, required String to}) async {
    final merged = await _statistics.mergeOwnerRows(from: from, to: to);
    if (merged.isEmpty) return;
    _log('event=study_time_owner_renamed from=renewed rows=${merged.length}');
  }

  /// 上传当前设备与云端不一致的拥有者行（升级补录与会话对账）。
  ///
  /// 只处理 [entityType] 对应的行。比较对象是该键「生效后」的云端内容：有未失败的
  /// 同键待传操作时取最新一条的数据，否则取权威基线；一致时不再入队。
  Future<int> enqueueMissing(
    SyncScope scope,
    String entityType,
    List<SyncAuthoritativeRecord> records,
  ) async {
    final expected = <String, String>{
      for (final record in records)
        if (record.entityType == entityType && !record.deleted)
          record.naturalKey: canonicalSyncJson(syncPayloadOf(record.data)),
      for (final entry in await _repository.pendingMutations(scope))
        if (entry.mutation.entityType == entityType && !entry.isFailed)
          entry.mutation.naturalKey: canonicalSyncJson(entry.mutation.data),
    };
    final rows = [
      for (final row in await _statistics.ownerRowsOf(scope.clientId))
        if ((row.stage == null) == (entityType == studyTimeDayEntityType)) row,
    ];
    return _enqueueRows(
      scope,
      rows,
      include: (data) =>
          expected[data.naturalKey] != canonicalSyncJson(data.toData()),
    );
  }

  Future<int> _enqueueRows(
    SyncScope scope,
    List<StudyTimeOwnerRow> rows, {
    bool Function(StudyTimeSyncData data)? include,
  }) async {
    var count = 0;
    var dailyRows = 0;
    var inputWords = 0;
    var outputWords = 0;
    var newWords = 0;
    for (final row in rows) {
      final StudyTimeSyncData data;
      try {
        data = StudyTimeSyncData.fromOwnerRow(row);
      } on FormatException catch (error) {
        // 超出协议范围的异常时长只留本机，不能阻断学习统计写入。
        _log(
          'event=progress_local_only entityType=${row.stage == null ? studyTimeDayEntityType : studyTimeStageDayEntityType} reason=invalid errorType=${error.runtimeType}',
        );
        continue;
      }
      if (include != null && !include(data)) continue;
      if (row.stage == null) {
        dailyRows++;
        inputWords += data.inputWords;
        outputWords += data.outputWords;
        newWords += data.newWords;
      }
      await _repository.enqueue(
        scope: scope,
        entityType: data.entityType,
        naturalKey: data.naturalKey,
        action: 'upsert',
        baseVersion: null,
        data: data.toData(),
        writeLocal: (_) async {},
        replaceUnsent: true,
      );
      count++;
    }
    if (dailyRows > 0) {
      _log(
        'event=study_time_counts_enqueued entityType=$studyTimeDayEntityType '
        'rows=$dailyRows '
        'inputWords=$inputWords outputWords=$outputWords newWords=$newWords',
      );
    }
    return count;
  }

  Future<SyncScope?> _activeScope() async {
    final userId = _activeUserId();
    if (userId == null || !_isSyncEnabled()) return null;
    final client = await _repository.clientForUser(userId);
    final planJson = client?.initialSyncPlanJson;
    if (client == null || planJson == null) return null;
    final planned = InitialSyncPlan.decode(planJson).entityTypes;
    return studyTimeEntityTypes.every(planned.contains) ? client.scope : null;
  }
}

/// 学习时长实体接入同步核心：两个拥有者行 Handler、补录与对账、远端行投影。
///
/// 由同步服务在每个会话创建；[ensureCurrent] 在会话已失效时抛出，使所在事务回滚；
/// [onLocalChanged] 通知本机统计已变化，由服务统一刷新界面。
final class StudyTimeSyncRegistration {
  StudyTimeSyncRegistration({
    required this._repository,
    required this._statistics,
    required this._outbox,
    required this._ensureCurrent,
    required this._onLocalChanged,
  });

  final SyncRepository _repository;
  final StudyStatisticsDao _statistics;
  final StudyTimeSyncOutbox _outbox;
  final void Function() _ensureCurrent;
  final void Function() _onLocalChanged;

  late final List<SyncEntityHandler> handlers = [
    for (final entityType in [
      studyTimeDayEntityType,
      studyTimeStageDayEntityType,
    ])
      PayloadSyncHandler.ownerRow(
        entityType: entityType,
        keyOfUpsert: (payload) =>
            StudyTimeSyncData.decode(entityType, payload).naturalKey,
        project: (scope, records) => _project(entityType, scope, records),
        onIntentFailed: _onIntentFailed,
      ),
  ];

  /// 首次选择与升级补录：学习时长按拥有者相加，与选择策略无关，上传本设备云端缺少
  /// 或不同的行（契约 §5.5）。
  Future<String?> plan(
    String entityType,
    SyncScope scope,
    InitialSyncStrategy strategy,
    List<SyncAuthoritativeRecord> records, {
    required bool isUpgrade,
  }) async {
    _ensureCurrent();
    final rows = await _outbox.enqueueMissing(scope, entityType, records);
    _log(
      'event=progress_backfill_planned entityType=$entityType upgrade=$isUpgrade rows=$rows',
    );
    return null;
  }

  /// 会话建立后的对账：补上同步未生效期间（开关关闭、计划未纳入）的本机时长。
  Future<void> reconcile(SyncScope scope) async {
    final records = await _repository.authoritativeRecords(scope);
    for (final entityType in [
      studyTimeDayEntityType,
      studyTimeStageDayEntityType,
    ]) {
      final rows = await _outbox.enqueueMissing(scope, entityType, records);
      _log('event=progress_reconciled entityType=$entityType rows=$rows');
    }
  }

  /// 远端拥有者行替换本机对应行并重算受影响日期。本设备当前身份的行以本机为准，
  /// 不接收投影（远端行不得计入本机拥有者）；占位拥有者只属于本机。
  Future<void> _project(
    String entityType,
    SyncScope scope,
    List<SyncAuthoritativeRecord> records,
  ) async {
    _ensureCurrent();
    final rows = <StudyTimeOwnerRow>[];
    for (final record in records) {
      if (record.deleted) continue;
      final StudyTimeSyncData data;
      try {
        data = StudyTimeSyncData.decode(entityType, syncPayloadOf(record.data));
      } on FormatException catch (error) {
        _log(
          'event=projection_decode_failed entityType=$entityType '
          'source=authoritative_projection serverVersion=${record.serverVersion} '
          'detail=${error.message}',
        );
        rethrow;
      }
      if (data.clientId == scope.clientId ||
          data.clientId == studyTimeLocalOwner) {
        continue;
      }
      rows.add(data.toOwnerRow());
    }
    final result = await _statistics.replaceOwnerRows(rows);
    _ensureCurrent();
    if (result.rows == 0) return;
    _log(
      'event=progress_projected entityType=$entityType action=upsert count=${result.rows}',
    );
    if (entityType == studyTimeDayEntityType) {
      _log(
        'event=study_time_counts_projected rows=${rows.length} '
        'inputWords=${rows.fold<int>(0, (sum, row) => sum + row.inputWords)} '
        'outputWords=${rows.fold<int>(0, (sum, row) => sum + row.outputWords)} '
        'newWords=${rows.fold<int>(0, (sum, row) => sum + row.newWords)}',
      );
    }
    _log(
      'event=study_time_recomputed entityType=$entityType days=${result.days}',
    );
    _onLocalChanged();
  }

  /// 拥有者行没有排序键，不会冲突；被拒绝（例如身份与提交设备不符）时保留本机，
  /// 只记录诊断日志，下次本机写入会重新入队。
  Future<void> _onIntentFailed(SyncScope scope, SyncJournalEntry entry) async {
    final result = entry.result;
    final entityType = entry.mutation.entityType;
    if (result is SyncMutationRejected) {
      _log(
        'event=progress_rejected entityType=$entityType code=${result.code}',
      );
      return;
    }
    _log(
      'event=progress_conflict entityType=$entityType currentState=${result is SyncMutationConflict ? result.currentState : 'unknown'}',
    );
  }
}
