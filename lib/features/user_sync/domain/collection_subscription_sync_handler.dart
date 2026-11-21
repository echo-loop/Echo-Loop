import 'sync_entity_handler.dart';
import 'sync_json.dart';
import 'sync_local_state.dart';
import 'sync_protocol.dart';

String collectionSubscriptionKey(String id) {
  if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
      .hasMatch(id)) {
    throw const FormatException('社区订阅合集 UUID 无效');
  }
  return id;
}

/// 社区订阅只解释关系；元数据补全和磁盘清理不在同步事务中执行。
class CollectionSubscriptionSyncHandler implements SyncEntityHandler {
  CollectionSubscriptionSyncHandler({required this._writeSubscriptions});

  final Future<void> Function(SyncScope, Set<String>) _writeSubscriptions;

  @override
  String get entityType => 'collection_subscription';

  String _collectionId(String naturalKey, Map<String, Object?> data) {
    final id = syncString(data['collectionId']);
    if (collectionSubscriptionKey(id) != naturalKey) {
      throw const FormatException('社区订阅 Natural Key 与合集 UUID 不一致');
    }
    return id;
  }

  @override
  SyncAuthoritativeRecord decode(SyncRemoteRecord record) {
    if (record.entityType != entityType) {
      throw const FormatException('未知同步实体，需要升级客户端');
    }
    final id = _collectionId(record.naturalKey, record.data);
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
      throw const FormatException('未知社区订阅冲突状态，需要升级客户端');
    }
    final id = _collectionId(mutation.naturalKey, mutation.data);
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
      data: {'collectionId': id, 'serverVersion': version},
    );
  }

  @override
  SyncAuthoritativeRecord replay(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  ) {
    final id = _collectionId(mutation.naturalKey, mutation.data);
    if (mutation.entityType != entityType ||
        !{'subscribe', 'unsubscribe'}.contains(mutation.action)) {
      throw const FormatException('未知社区订阅操作');
    }
    return SyncAuthoritativeRecord(
      entityType: entityType,
      naturalKey: id,
      entityId: baseline?.entityId,
      serverVersion: baseline?.serverVersion ?? 0,
      deleted: mutation.action == 'unsubscribe',
      data: {'collectionId': id},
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
}
