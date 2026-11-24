import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';

/// 服务端上某个订阅的最新状态，由变更记录推导。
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

/// 服务端的一条订阅变更，只包含同步协议对客户端公开的字段。
class ServerChange {
  const ServerChange({
    required this.seq,
    required this.entityId,
    required this.collectionId,
    required this.operation,
    required this.serverVersion,
  });

  final int seq;
  final String entityId;
  final String collectionId;

  /// `upsert`（订阅）或 `delete`（取消订阅）。
  final String operation;
  final int serverVersion;
}

/// 通过公开同步接口读取测试账号的服务端状态（只读：bootstrap 与 pull）。
///
/// 只能看到协议公开的字段。变更的来源客户端、操作编号等服务端归属信息不在这里核对，
/// 由服务端的测试负责，客户端联调只断言客户端能观察到的结果。
class SyncServerView {
  SyncServerView(this._remote, {required this.observerClientId});

  static const _entityType = 'collection_subscription';

  final SyncRemoteDataSource _remote;

  /// 只读观察用的客户端标识，不会被用作设备身份。
  final String observerClientId;

  /// 当前有效的订阅合集（bootstrap 只返回未取消的订阅）。
  Future<Set<String>> activeSubscriptions() async {
    final keys = <String>{};
    String? pageToken;
    do {
      final page = await _remote.bootstrap(pageToken: pageToken);
      for (final item in page.items) {
        if (item.entityType == _entityType) keys.add(item.naturalKey);
      }
      pageToken = page.nextPageToken;
    } while (pageToken != null);
    return keys;
  }

  /// 服务端当前的变更水位，即 bootstrap 快照所在的序号。
  Future<int> lastSeq() async {
    final page = await _remote.bootstrap();
    return page.baseCursor;
  }

  /// [afterSeq] 之后的订阅变更，按 seq 升序。
  Future<List<ServerChange>> changesAfter(int afterSeq) async {
    final result = <ServerChange>[];
    var cursor = afterSeq;
    var hasMore = true;
    while (hasMore) {
      final page = await _remote.pull(
        clientId: observerClientId,
        cursor: cursor,
      );
      for (final change in page.changes) {
        if (change.record.entityType != _entityType) continue;
        result.add(_toServerChange(change));
      }
      cursor = page.nextCursor;
      hasMore = page.hasMore;
    }
    return result;
  }

  /// 某个合集在 [afterSeq] 之后的最新订阅状态；没有变更时返回 null。
  Future<ServerSubscription?> subscription(
    String collectionId, {
    required int afterSeq,
  }) async {
    final changes = await changesAfter(afterSeq);
    final latest = changes
        .where((change) => change.collectionId == collectionId)
        .lastOrNull;
    if (latest == null) return null;
    return ServerSubscription(
      entityId: latest.entityId,
      serverVersion: latest.serverVersion,
      isActive: latest.operation == 'upsert',
    );
  }

  static ServerChange _toServerChange(SyncChange change) {
    final record = change.record;
    return ServerChange(
      seq: change.seq,
      entityId: record.entityId,
      collectionId: record.naturalKey,
      operation: switch (record.operation) {
        SyncOperation.upsert => 'upsert',
        SyncOperation.delete => 'delete',
      },
      serverVersion: record.data['serverVersion']! as int,
    );
  }
}
