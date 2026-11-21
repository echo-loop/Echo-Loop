import 'sync_json.dart';
import 'sync_protocol.dart';

/// 所有本地同步查询必须携带账号和客户端身份。
class SyncScope {
  SyncScope({required String userId, required String clientId})
    : userId = syncString(userId),
      clientId = syncClientId(clientId);

  final String userId;
  final String clientId;
}

class SyncClientState {
  const SyncClientState({
    required this.scope,
    required this.lastIssuedMutationId,
    required this.committedMutationId,
    required this.acknowledgedMutationId,
    required this.pullCursor,
    required this.bootstrapCompleted,
    required this.firstSyncCompleted,
    required this.initialSyncPlanJson,
    required this.lastSuccessfulSyncAt,
  });

  final SyncScope scope;
  final int lastIssuedMutationId;
  final int committedMutationId;
  final int acknowledgedMutationId;
  final int pullCursor;
  final bool bootstrapCompleted;
  final bool firstSyncCompleted;
  final String? initialSyncPlanJson;
  final DateTime? lastSuccessfulSyncAt;
}

/// 响应丢失时只能判断当前意图是否保留，不能还原原始成功或错误原因。
enum SyncReconciliation { outcomeUnavailable, intentNotPresent }

class SyncJournalEntry {
  const SyncJournalEntry({
    required this.mutation,
    required this.predecessorMutationId,
    required this.createdAt,
    required this.firstSentAt,
    required this.result,
    this.reconciliation,
  });

  final SyncMutation mutation;
  final int? predecessorMutationId;
  final DateTime createdAt;
  final DateTime? firstSentAt;
  final SyncMutationResult? result;
  final SyncReconciliation? reconciliation;
}

/// Handler 解释过的权威记录；删除记录也保留版本，以阻止旧数据复活。
class SyncAuthoritativeRecord {
  SyncAuthoritativeRecord({
    required String entityType,
    required String naturalKey,
    required this.entityId,
    required int serverVersion,
    required this.deleted,
    required Map<String, Object?> data,
  }) : entityType = syncString(entityType, maxLength: 64),
       naturalKey = syncString(naturalKey, maxLength: 256),
       serverVersion = syncInteger(serverVersion),
       data = freezeSyncObject(data);

  final String entityType;
  final String naturalKey;
  final String? entityId;
  final int serverVersion;
  final bool deleted;
  final Map<String, Object?> data;
}
