import 'sync_entity_handler.dart';
import 'sync_json.dart';
import 'sync_local_state.dart';
import 'sync_protocol.dart';
import 'sync_snapshot_order.dart';

/// 服务端记录在 `data` 中额外携带的信封字段；比较内容与解码载荷时去掉。
const syncServerVersionField = 'serverVersion';

/// 权威记录的业务载荷（去掉服务端版本）。
Map<String, Object?> syncPayloadOf(Map<String, Object?> data) => {
  for (final MapEntry(:key, :value) in data.entries)
    if (key != syncServerVersionField) key: value,
};

typedef SyncProjectRecords = Future<void> Function(
  SyncScope scope,
  List<SyncAuthoritativeRecord>,
);
typedef SyncIntentFailed = Future<void> Function(
  SyncScope scope,
  SyncJournalEntry entry,
);

/// 快照（LWW）与追加实体共用的协议语义（契约 §2.1）：载荷由具体实体解码并派生键，
/// 本类只负责信封、意图判断与结果回填；本机写入通过回调完成，三个阶段的新实体共用。
final class PayloadSyncHandler implements SyncEntityHandler {
  /// 快照实体：upsert 按排序键比较，delete 需要基础版本。
  PayloadSyncHandler.snapshot({
    required this.entityType,
    required this._keyOfUpsert,
    required this._keyOfDelete,
    required this._project,
    required this._onIntentFailed,
  });

  /// 追加实体：记录一经写入不可修改，不接受 delete。
  PayloadSyncHandler.appendOnly({
    required this.entityType,
    required this._keyOfUpsert,
    required this._project,
    required this._onIntentFailed,
  }) : _keyOfDelete = null;

  /// 拥有者行实体：每个设备只写自己的行，upsert 整行替换，不接受 delete。
  /// 协议语义与追加实体相同（不比较排序键，没有删除），差别在服务端的写入规则。
  PayloadSyncHandler.ownerRow({
    required this.entityType,
    required this._keyOfUpsert,
    required this._project,
    required this._onIntentFailed,
  }) : _keyOfDelete = null;

  @override
  final String entityType;
  final String Function(Map<String, Object?> payload) _keyOfUpsert;
  final String Function(Map<String, Object?> payload)? _keyOfDelete;
  final SyncProjectRecords _project;
  final SyncIntentFailed _onIntentFailed;

  /// 不接受 delete 的实体（追加实体与拥有者行）。
  bool get isAppendOnly => _keyOfDelete == null;

  @override
  SyncAuthoritativeRecord decode(SyncRemoteRecord record) {
    if (record.entityType != entityType) {
      throw const FormatException('未知同步实体，需要升级客户端');
    }
    final deleted = record.operation == SyncOperation.delete;
    final payload = syncPayloadOf(record.data);
    final key = deleted ? _deleteKeyOf(payload) : _keyOfUpsert(payload);
    if (key != record.naturalKey) {
      throw const FormatException('同步自然键与业务数据不一致');
    }
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: key,
      entityId: record.entityId,
      serverVersion: syncInteger(
        record.data[syncServerVersionField],
        minimum: 1,
      ),
      deleted: deleted,
      data: record.data,
    );
  }

  /// 响应丢失后判断意图是否已生效：权威记录内容与提交内容规范化后一致。
  @override
  bool matchesIntent(SyncAuthoritativeRecord? baseline, SyncMutation mutation) {
    if (mutation.action == 'delete') {
      return baseline == null || baseline.deleted;
    }
    return baseline != null &&
        !baseline.deleted &&
        canonicalSyncJson(syncPayloadOf(baseline.data)) ==
            canonicalSyncJson(mutation.data);
  }

  /// applied 与 noop 都表示云端内容等于提交内容；conflict 时云端内容未知，等待 Pull。
  @override
  SyncAuthoritativeRecord? recordFromResult(SyncJournalEntry entry) {
    final result = entry.result;
    if (result is! SyncMutationAccepted) return null;
    final version = result.serverVersion;
    if (version == null) return null;
    final mutation = entry.mutation;
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: mutation.naturalKey,
      entityId: result.entityId,
      serverVersion: version,
      deleted: mutation.action == 'delete',
      data: {...mutation.data, syncServerVersionField: version},
    );
  }

  @override
  SyncAuthoritativeRecord replay(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  ) {
    if (mutation.entityType != entityType) {
      throw const FormatException('未知同步操作');
    }
    final deleted = switch (mutation.action) {
      'upsert' => false,
      'delete' when !isAppendOnly => true,
      _ => throw const FormatException('未知同步操作'),
    };
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: mutation.naturalKey,
      entityId: baseline?.entityId,
      serverVersion: baseline?.serverVersion ?? 0,
      deleted: deleted,
      data: mutation.data,
    );
  }

  @override
  Future<void> project(
    SyncScope scope,
    List<SyncAuthoritativeRecord> records,
  ) => _project(scope, records);

  @override
  Future<void> onLocalIntentFailed(SyncScope scope, SyncJournalEntry entry) =>
      _onIntentFailed(scope, entry);

  String _deleteKeyOf(Map<String, Object?> payload) {
    final keyOfDelete = _keyOfDelete;
    if (keyOfDelete == null) {
      throw const FormatException('追加实体不接受删除');
    }
    return keyOfDelete(payload);
  }
}
