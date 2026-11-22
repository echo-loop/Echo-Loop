import 'dart:io';

/// 服务端订阅行（user_collection_subscriptions）。
class ServerSubscription {
  const ServerSubscription({
    required this.entityId,
    required this.serverVersion,
    required this.isActive,
  });

  final String entityId;
  final int serverVersion;
  final bool isActive;
}

/// 服务端变更日志行（user_sync_changes）。
class ServerChange {
  const ServerChange({
    required this.seq,
    required this.entityId,
    required this.collectionId,
    required this.operation,
    required this.serverVersion,
    required this.clientId,
    required this.mutationId,
  });

  final int seq;
  final String entityId;
  final String collectionId;
  final String operation;
  final int serverVersion;
  final String? clientId;
  final int? mutationId;

  @override
  String toString() =>
      'ServerChange(seq=$seq op=$operation version=$serverVersion '
      'client=$clientId mutation=$mutationId)';
}

/// 服务端客户端水位（user_sync_clients）。
class ServerClient {
  const ServerClient({
    required this.lastMutationId,
    required this.lastMutationSeq,
  });

  final int lastMutationId;
  final int? lastMutationSeq;
}

final _uuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
);
final _clientIdPattern = RegExp(r'^[A-Za-z0-9._:-]{1,128}$');
const _collectionStatuses = {'published', 'deprecated', 'draft'};

String _checked(String value, RegExp pattern) {
  if (!pattern.hasMatch(value)) throw ArgumentError.value(value, '查询参数');
  return value;
}

/// 通过只读连接核对同步结果。
///
/// 只查询测试账号在 user_sync_state、user_sync_clients、user_sync_changes、
/// user_collection_subscriptions 中的行，以及 collections 的 id/status；
/// 会话设为只读事务，查询参数先按格式校验再拼入 SQL。
class SyncDatabaseProbe {
  SyncDatabaseProbe({required this.uri, required String userId})
    : _userId = _checked(userId, _uuidPattern);

  /// 只读连接串；不出现在日志或断言消息中。
  final String uri;
  final String _userId;

  static String get _psql {
    final configured = Platform.environment['PSQL'];
    if (configured != null) return configured;
    for (final candidate in [
      '/usr/local/opt/libpq/bin/psql',
      '/opt/homebrew/opt/libpq/bin/psql',
    ]) {
      if (File(candidate).existsSync()) return candidate;
    }
    return 'psql';
  }

  Future<List<List<String>>> _rows(String sql) async {
    final result = await Process.run(_psql, [
      '-X',
      '-q',
      '-At',
      '-F',
      '\t',
      '-v',
      'ON_ERROR_STOP=1',
      '-d',
      uri,
      '-c',
      "set default_transaction_read_only = on; set statement_timeout = '15s'",
      '-c',
      sql,
    ]);
    if (result.exitCode != 0) {
      throw StateError('只读核对查询失败: ${result.stderr}');
    }
    return [
      for (final line in (result.stdout as String).split('\n'))
        if (line.isNotEmpty) line.split('\t'),
    ];
  }

  int? _int(String value) => value.isEmpty ? null : int.parse(value);

  /// 指定状态的合集 ID，按 ID 排序，供测试选择订阅目标。
  Future<List<String>> collectionsWithStatus(String status) async {
    if (!_collectionStatuses.contains(status)) {
      throw ArgumentError.value(status, 'status');
    }
    final rows = await _rows(
      "select id from collections where status = '$status' order by id",
    );
    return [for (final row in rows) row.single];
  }

  Future<int> lastSeq() async {
    final rows = await _rows(
      "select last_seq from user_sync_state where user_id = '$_userId'",
    );
    return rows.isEmpty ? 0 : int.parse(rows.single.single);
  }

  Future<ServerSubscription?> subscription(String collectionId) async {
    final id = _checked(collectionId, _uuidPattern);
    final rows = await _rows(
      'select id, server_version, deleted_at is null '
      'from user_collection_subscriptions '
      "where user_id = '$_userId' and collection_id = '$id'",
    );
    if (rows.isEmpty) return null;
    final row = rows.single;
    return ServerSubscription(
      entityId: row[0],
      serverVersion: int.parse(row[1]),
      isActive: row[2] == 't',
    );
  }

  Future<Set<String>> activeSubscriptions() async {
    final rows = await _rows(
      'select collection_id from user_collection_subscriptions '
      "where user_id = '$_userId' and deleted_at is null",
    );
    return {for (final row in rows) row.single};
  }

  /// [afterSeq] 之后的变更，按 seq 升序。
  Future<List<ServerChange>> changesAfter(int afterSeq) async {
    final rows = await _rows(
      'select seq, entity_id, natural_key, operation, '
      "data->>'serverVersion', coalesce(client_id, ''), "
      "coalesce(mutation_id::text, '') from user_sync_changes "
      "where user_id = '$_userId' and seq > $afterSeq order by seq",
    );
    return [
      for (final row in rows)
        ServerChange(
          seq: int.parse(row[0]),
          entityId: row[1],
          collectionId: row[2],
          operation: row[3],
          serverVersion: int.parse(row[4]),
          clientId: row[5].isEmpty ? null : row[5],
          mutationId: _int(row[6]),
        ),
    ];
  }

  Future<ServerClient?> client(String clientId) async {
    final id = _checked(clientId, _clientIdPattern);
    final rows = await _rows(
      "select last_mutation_id, coalesce(last_mutation_seq::text, '') "
      'from user_sync_clients '
      "where user_id = '$_userId' and client_id = '$id'",
    );
    if (rows.isEmpty) return null;
    return ServerClient(
      lastMutationId: int.parse(rows.single[0]),
      lastMutationSeq: _int(rows.single[1]),
    );
  }
}
