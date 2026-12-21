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
    required this.initialChoiceDeferred,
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
  final bool initialChoiceDeferred;
  final String? initialSyncPlanJson;
  final DateTime? lastSuccessfulSyncAt;
}

/// 响应丢失时只能判断当前意图是否保留，不能还原原始成功或错误原因。
enum SyncReconciliation { outcomeUnavailable, intentNotPresent }

/// 本机同步身份与服务端记录不一致（备份恢复、数据库被复制或日志缺失）。
///
/// 不能沿用该 Client ID 继续编号。接入层只暂停该账号的同步并保留本机数据，不自动清空待上传修改；
/// 恢复只能由用户或开发者手动重置完成。
class SyncIdentityException implements Exception {
  const SyncIdentityException(this.message);

  final String message;

  @override
  String toString() => 'SyncIdentityException: $message';
}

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

  /// 本机意图确定未生效：冲突、被拒绝，或响应丢失后权威状态不含该意图。
  bool get isFailed =>
      result is SyncMutationConflict ||
      result is SyncMutationRejected ||
      reconciliation == SyncReconciliation.intentNotPresent;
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
       naturalKey = syncNaturalKey(naturalKey, entityType),
       serverVersion = syncInteger(serverVersion),
       data = freezeSyncObject(data);

  final String entityType;
  final String naturalKey;
  final String? entityId;
  final int serverVersion;
  final bool deleted;
  final Map<String, Object?> data;
}

/// 同一次本机操作可能产生多条变更，来源编号不能作为唯一键。
typedef SyncOriginChange = ({int mutationId, SyncAuthoritativeRecord record});
