import 'sync_json.dart';

const syncSchemaVersion = 1;

/// 与实体无关的操作信封；创建时冻结业务数据，重试时保持内容不变。
class SyncMutation {
  SyncMutation({
    required int mutationId,
    required String entityType,
    required String naturalKey,
    required String action,
    required int? baseVersion,
    required Map<String, Object?> data,
  }) : mutationId = syncInteger(mutationId, minimum: 1),
       entityType = syncString(entityType, maxLength: 64),
       naturalKey = syncNaturalKey(naturalKey, entityType),
       action = syncString(action, maxLength: 32),
       baseVersion = baseVersion == null
           ? null
           : syncInteger(baseVersion, minimum: 1),
       data = freezeSyncObject(data);

  final int mutationId;
  final String entityType;
  final String naturalKey;
  final String action;
  final int? baseVersion;
  final Map<String, Object?> data;

  Map<String, Object?> toJson() => {
    'mutationId': mutationId,
    'entityType': entityType,
    'naturalKey': naturalKey,
    'action': action,
    'baseVersion': baseVersion,
    'data': data,
  };
}

enum SyncOperation { upsert, delete }

/// Bootstrap 和 Pull 共用的实体信封；具体业务字段由 Handler 解释。
class SyncRemoteRecord {
  SyncRemoteRecord.fromJson(Object? value) {
    final json = syncObject(value);
    entityType = syncString(json['entityType'], maxLength: 64);
    entityId = syncString(json['entityId']);
    naturalKey = syncNaturalKey(json['naturalKey'], entityType);
    operation = switch (json['operation']) {
      'upsert' => SyncOperation.upsert,
      'delete' => SyncOperation.delete,
      _ => throw const FormatException('未知同步变更操作'),
    };
    data = freezeSyncObject(json['data']);
    if (data.values.any((item) => item is Map || item is List)) {
      throw const FormatException('服务端权威数据必须是扁平 JSON 对象');
    }
  }

  late final String entityType;
  late final String entityId;
  late final String naturalKey;
  late final SyncOperation operation;
  late final Map<String, Object?> data;
}

class SyncChange {
  SyncChange.fromJson(Object? value) {
    final json = syncObject(value);
    seq = syncInteger(json['seq'], minimum: 1);
    record = SyncRemoteRecord.fromJson(json);
    originMutationId = syncNullableInteger(
      json,
      'originMutationId',
      minimum: 1,
    );
  }

  late final int seq;
  late final SyncRemoteRecord record;

  /// 由本机 Mutation 产生时为其编号；其它客户端或服务端产生的变更为 null。
  late final int? originMutationId;
}

class SyncBootstrapResponse {
  SyncBootstrapResponse.fromJson(Object? value) {
    final json = syncObject(value);
    baseCursor = syncInteger(json['baseCursor']);
    items = List.unmodifiable(
      syncList(json['items']).map(SyncRemoteRecord.fromJson),
    );
    if (items.any((item) => item.operation != SyncOperation.upsert)) {
      throw const FormatException('Bootstrap 不应返回删除操作');
    }
    nextPageToken = syncNullableString(json, 'nextPageToken');
  }

  late final int baseCursor;
  late final List<SyncRemoteRecord> items;
  late final String? nextPageToken;
}

class SyncPullResponse {
  SyncPullResponse.fromJson(Object? value) {
    final json = syncObject(value);
    changes = List.unmodifiable(
      syncList(json['changes']).map(SyncChange.fromJson),
    );
    nextCursor = syncInteger(json['nextCursor']);
    hasMore = syncBoolean(json['hasMore']);
    serverLastMutationId = syncNullableInteger(json, 'serverLastMutationId');
    acknowledgedMutationId = syncNullableInteger(
      json,
      'acknowledgedMutationId',
    );
    var previousSeq = 0;
    for (final change in changes) {
      if (change.seq <= previousSeq || change.seq > nextCursor) {
        throw const FormatException('Pull 变更顺序或 Cursor 无效');
      }
      previousSeq = change.seq;
    }
    if (hasMore && (changes.isEmpty || changes.last.seq != nextCursor)) {
      throw const FormatException('Pull 分页未提供可继续前进的 Cursor');
    }
    final acknowledged = acknowledgedMutationId;
    final serverLast = serverLastMutationId;
    if (acknowledged != null &&
        (serverLast == null || acknowledged > serverLast)) {
      throw const FormatException('安全确认水位超过服务端处理水位');
    }
  }

  late final List<SyncChange> changes;
  late final int nextCursor;
  late final bool hasMore;
  late final int? serverLastMutationId;
  late final int? acknowledgedMutationId;
}

sealed class SyncMutationResult {
  const SyncMutationResult(this.mutationId);

  final int mutationId;
  String get status;

  factory SyncMutationResult.fromJson(Object? value) {
    final json = syncObject(value);
    final id = syncInteger(json['mutationId'], minimum: 1);
    return switch (json['status']) {
      'applied' || 'noop' => SyncMutationAccepted._(id, json),
      'conflict' => SyncMutationConflict._(id, json),
      'rejected' => SyncMutationRejected._(id, json),
      'duplicate' => SyncMutationDuplicate._(id),
      _ => throw const FormatException('未知 Mutation 处理结果'),
    };
  }

  Map<String, Object?> toJson();
}

class SyncMutationAccepted extends SyncMutationResult {
  SyncMutationAccepted._(super.mutationId, Map<String, Object?> json)
    : status = syncString(json['status']),
      entityId = syncNullableString(json, 'entityId'),
      naturalKey = syncString(json['naturalKey']),
      serverVersion = syncNullableInteger(json, 'serverVersion', minimum: 1) {
    if (status == 'applied' && (entityId == null || serverVersion == null)) {
      throw const FormatException('applied 结果缺少实体 ID 或版本');
    }
  }

  @override
  final String status;
  final String? entityId;
  final String naturalKey;
  final int? serverVersion;

  @override
  Map<String, Object?> toJson() => {
    'mutationId': mutationId,
    'status': status,
    'entityId': entityId,
    'naturalKey': naturalKey,
    'serverVersion': serverVersion,
  };
}

class SyncMutationConflict extends SyncMutationResult {
  SyncMutationConflict._(super.mutationId, Map<String, Object?> json)
    : entityId = syncNullableString(json, 'entityId'),
      naturalKey = syncString(json['naturalKey']),
      currentState = syncNullableString(json, 'currentState'),
      currentServerVersion = syncInteger(json['currentServerVersion']);

  @override
  String get status => 'conflict';
  final String? entityId;
  final String naturalKey;
  final String? currentState;
  final int currentServerVersion;

  @override
  Map<String, Object?> toJson() => {
    'mutationId': mutationId,
    'status': status,
    'entityId': entityId,
    'naturalKey': naturalKey,
    'currentState': currentState,
    'currentServerVersion': currentServerVersion,
  };
}

class SyncMutationRejected extends SyncMutationResult {
  SyncMutationRejected._(super.mutationId, Map<String, Object?> json)
    : naturalKey = syncNullableString(json, 'naturalKey'),
      code = syncString(json['code']),
      message = syncString(json['message']);

  @override
  String get status => 'rejected';
  final String? naturalKey;
  final String code;
  final String message;

  @override
  Map<String, Object?> toJson() => {
    'mutationId': mutationId,
    'status': status,
    'naturalKey': naturalKey,
    'code': code,
    'message': message,
  };
}

class SyncMutationDuplicate extends SyncMutationResult {
  const SyncMutationDuplicate._(super.mutationId);

  @override
  String get status => 'duplicate';

  @override
  Map<String, Object?> toJson() => {'mutationId': mutationId, 'status': status};
}

class SyncPushResponse {
  SyncPushResponse.fromJson(Object? value) {
    final json = syncObject(value);
    committedMutationId = syncInteger(json['committedMutationId']);
    results = List.unmodifiable(
      syncList(json['results']).map(SyncMutationResult.fromJson),
    );
    if (results.isEmpty) throw const FormatException('Push 处理结果为空');
    final first = results.first.mutationId;
    for (var index = 0; index < results.length; index++) {
      if (results[index].mutationId != first + index ||
          results[index].mutationId > committedMutationId) {
        throw const FormatException('Push 处理结果编号不连续或超过提交水位');
      }
    }
  }

  late final int committedMutationId;
  late final List<SyncMutationResult> results;
}
