import 'sync_entity_handler.dart';
import 'sync_json.dart';
import 'sync_local_state.dart';
import 'sync_protocol.dart';

/// 订阅处理器只解释关系；元数据补全和磁盘清理不在同步事务中执行。
///
/// 删除本机资料只能由云端真实的取消订阅触发；本机订阅未生效（被拒绝等）时
/// 保留资料并转为仅本机，不能因同步失败删除学习记录。
class SubscriptionSyncHandler implements SyncEntityHandler {
  SubscriptionSyncHandler({
    required this.entityType,
    required this._keyField,
    required this._validateKey,
    required this._writeSubscriptions,
    required this._detachSubscription,
  });

  final Future<void> Function(SyncScope, Set<String>) _writeSubscriptions;
  final String _keyField;
  final String Function(String) _validateKey;
  final Future<void> Function(SyncScope, SyncJournalEntry, String)
  _detachSubscription;

  @override
  final String entityType;

  String _subscriptionKey(String naturalKey, Map<String, Object?> data) {
    final id = syncString(data[_keyField]);
    if (_validateKey(id) != naturalKey) {
      throw const FormatException('订阅自然键与业务数据不一致');
    }
    return id;
  }

  @override
  SyncAuthoritativeRecord decode(SyncRemoteRecord record) {
    if (record.entityType != entityType) {
      throw const FormatException('未知同步实体，需要升级客户端');
    }
    final id = _subscriptionKey(record.naturalKey, record.data);
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: id,
      entityId: record.entityId,
      serverVersion: syncInteger(record.data['serverVersion'], minimum: 1),
      deleted: record.operation == SyncOperation.delete,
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
    final result = entry.result;
    final mutation = entry.mutation;
    if (result is SyncMutationConflict &&
        !{null, 'subscribed', 'unsubscribed'}.contains(result.currentState)) {
      throw const FormatException('未知订阅冲突状态，需要升级客户端');
    }
    final id = _subscriptionKey(mutation.naturalKey, mutation.data);
    final (entityId, version, deleted) = switch (result) {
      SyncMutationConflict(
        :final entityId,
        :final currentServerVersion,
        :final currentState,
      )
          when currentState == 'subscribed' || currentState == 'unsubscribed' =>
        (entityId, currentServerVersion, currentState == 'unsubscribed'),
      SyncMutationAccepted(:final entityId, :final serverVersion) => (
        entityId,
        serverVersion,
        mutation.action == 'unsubscribe',
      ),
      _ => (null, null, false),
    };
    if (version == null || version == 0) return null;
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: id,
      entityId: entityId,
      serverVersion: version,
      deleted: deleted,
      data: {_keyField: id, 'serverVersion': version},
    );
  }

  @override
  SyncAuthoritativeRecord replay(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  ) {
    final id = _subscriptionKey(mutation.naturalKey, mutation.data);
    if (mutation.entityType != entityType ||
        !{'subscribe', 'unsubscribe'}.contains(mutation.action)) {
      throw const FormatException('未知订阅操作');
    }
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: id,
      entityId: baseline?.entityId,
      serverVersion: baseline?.serverVersion ?? 0,
      deleted: mutation.action == 'unsubscribe',
      data: {_keyField: id},
    );
  }

  @override
  Future<void> project(
    SyncScope scope,
    List<SyncAuthoritativeRecord> records,
  ) => _writeSubscriptions(scope, {
    for (final record in records)
      if (!record.deleted) record.naturalKey,
  });

  @override
  Future<void> onLocalIntentFailed(
    SyncScope scope,
    SyncJournalEntry entry,
  ) async {
    final mutation = entry.mutation;
    // 取消订阅未生效时本机资料已随取消删除，投影按云端状态恢复关系即可。
    if (mutation.action != 'subscribe') return;
    await _detachSubscription(
      scope,
      entry,
      _subscriptionKey(mutation.naturalKey, mutation.data),
    );
  }
}
