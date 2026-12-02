import 'favorite_sync_model.dart';
import 'sync_entity_handler.dart';
import 'sync_json.dart';
import 'sync_local_state.dart';
import 'sync_protocol.dart';

/// 收藏处理器：解释收藏载荷，并把权威记录交给数据层投影。
///
/// 本类不访问数据库。音频尚未到达时的待挂载、回收站恢复与删除的本机写入，都在数据层完成；
/// 同步核心只通过 [projectRecords] 与 [restoreLocal] 回调写本机。
class FavoriteSyncHandler implements SyncEntityHandler {
  FavoriteSyncHandler({
    required this.entityType,
    required this._projectRecords,
    required this._restoreLocal,
  });

  final Future<void> Function(SyncScope, List<SyncAuthoritativeRecord>)
  _projectRecords;
  final Future<void> Function(String entityType, String naturalKey)
  _restoreLocal;

  @override
  final String entityType;

  @override
  SyncAuthoritativeRecord decode(SyncRemoteRecord record) {
    if (record.entityType != entityType) {
      throw const FormatException('未知同步实体，需要升级客户端');
    }
    final deleted = record.operation == SyncOperation.delete;
    final key = deleted ? _deleteKey(record.data) : _dataKey(record.data);
    if (key != record.naturalKey) {
      throw const FormatException('收藏自然键与业务数据不一致');
    }
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: key,
      entityId: record.entityId,
      serverVersion: syncInteger(record.data['serverVersion'], minimum: 1),
      deleted: deleted,
      data: record.data,
    );
  }

  @override
  bool matchesIntent(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  ) => replay(baseline, mutation).deleted == (baseline?.deleted ?? true);

  @override
  SyncAuthoritativeRecord? recordFromResult(SyncJournalEntry entry) {
    final mutation = entry.mutation;
    final result = entry.result;
    final (version, entityId, deleted) = switch (result) {
      SyncMutationAccepted(:final entityId, :final serverVersion) => (
        serverVersion,
        entityId,
        mutation.action == 'delete',
      ),
      // 云端仍有效：删除被拒绝时以云端为准，本机恢复（见 onLocalIntentFailed）。
      SyncMutationConflict(
        :final entityId,
        :final currentServerVersion,
        :final currentState,
      )
          when currentState == 'favorited' =>
        (currentServerVersion, entityId, false),
      _ => (null, null, false),
    };
    if (version == null || version == 0) return null;
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: mutation.naturalKey,
      entityId: entityId,
      serverVersion: version,
      deleted: deleted,
      data: deleted
          ? favoriteDeleteData(entityType, mutation.naturalKey)
          : {...mutation.data, 'serverVersion': version},
    );
  }

  @override
  SyncAuthoritativeRecord replay(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  ) {
    if (mutation.entityType != entityType) {
      throw const FormatException('未知收藏操作');
    }
    final deleted = switch (mutation.action) {
      'upsert' => false,
      'delete' => true,
      _ => throw const FormatException('未知收藏操作'),
    };
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: mutation.naturalKey,
      entityId: baseline?.entityId,
      serverVersion: baseline?.serverVersion ?? 0,
      deleted: deleted,
      data: deleted
          ? favoriteDeleteData(entityType, mutation.naturalKey)
          : mutation.data,
    );
  }

  @override
  Future<void> project(
    SyncScope scope,
    List<SyncAuthoritativeRecord> records,
  ) => _projectRecords(scope, records);

  @override
  Future<void> onLocalIntentFailed(
    SyncScope scope,
    SyncJournalEntry entry,
  ) async {
    // 本机删除未生效（云端仍有效）时恢复本机行；新增被拒绝时保留为仅本机收藏。
    if (entry.mutation.action != 'delete') return;
    if (entry.result is! SyncMutationConflict) return;
    await _restoreLocal(entityType, entry.mutation.naturalKey);
  }

  String _dataKey(Map<String, Object?> data) => switch (entityType) {
    favoriteSentenceEntityType => FavoriteSentenceData.decode(data).naturalKey,
    favoriteWordEntityType => FavoriteWordData.decode(data).naturalKey,
    favoriteSenseGroupEntityType => FavoriteSenseGroupData.decode(
      data,
    ).naturalKey,
    _ => throw const FormatException('未知收藏实体类型'),
  };

  String _deleteKey(Map<String, Object?> data) {
    final keyField = favoriteKeyField(entityType);
    if (data.keys.any((key) => key != keyField && key != 'serverVersion')) {
      throw const FormatException('收藏删除数据包含多余字段');
    }
    return syncString(data[keyField]);
  }
}
