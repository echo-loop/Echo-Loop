import 'dart:async';

import 'package:dio/dio.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:echo_loop/features/user_sync/domain/sync_json.dart';

const collectionId = '11111111-1111-4111-8111-111111111111';

Map<String, Object?> remoteRecord(int version, {bool deleted = false}) => {
  'entityType': 'collection_subscription',
  'entityId': 'server-1',
  'naturalKey': collectionId,
  'operation': deleted ? 'delete' : 'upsert',
  'data': {'collectionId': collectionId, 'serverVersion': version},
};

/// 模拟账号共享服务端，两个客户端各自持有真实 SQLite 数据库。
class MemoryServer implements SyncRemoteDataSource {
  final Map<String, int> committed = {};
  final List<Map<String, Object?>> changes = [];
  final List<SyncMutation> sent = [];
  final List<String> calls = [];
  Object? failure;
  bool unknownEntity = false;
  bool expireAfterPush = false;
  int expiredPulls = 0;
  bool reject = false;
  bool hideWatermark = false;
  bool failBeforeCommit = false;
  Future<void> Function()? onSecondBootstrapPage;
  int bootstrapBase = 0;
  void Function(SyncMutation)? beforePush;
  bool subscribed = false;
  int version = 0;
  bool loseResponse = false;
  bool offline = false;
  bool failBootstrapPage = false;
  bool pagedBootstrap = false;
  Completer<void>? pullGate;
  int activePushes = 0;
  int maxActivePushes = 0;
  int? acknowledgementOverride;

  void checkNetwork() {
    final error = failure;
    if (error != null) throw error;
    if (offline) {
      throw DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: '模拟离线',
      );
    }
  }

  @override
  Future<SyncBootstrapResponse> bootstrap({
    String? pageToken,
    int limit = 200,
    CancelToken? cancelToken,
  }) async {
    calls.add('bootstrap');
    checkNetwork();
    if (pageToken != null && failBootstrapPage) throw StateError('模拟第二页失败');
    if (pageToken == null) bootstrapBase = version;
    if (pageToken != null) await onSecondBootstrapPage?.call();
    return SyncBootstrapResponse.fromJson({
      'baseCursor': bootstrapBase,
      'items': subscribed && pageToken == null
          ? [
              {
                ...remoteRecord(version),
                if (unknownEntity) 'entityType': 'future_entity',
              },
            ]
          : [],
      'nextPageToken': pagedBootstrap && pageToken == null ? 'next' : null,
    });
  }

  @override
  Future<SyncPullResponse> pull({
    required String clientId,
    required int cursor,
    int limit = 100,
    CancelToken? cancelToken,
  }) async {
    calls.add('pull');
    checkNetwork();
    if (expiredPulls > 0) {
      expiredPulls--;
      throw const SyncApiException(
        statusCode: 410,
        code: 'SYNC_CURSOR_EXPIRED',
        message: '模拟过期',
      );
    }
    await pullGate?.future;
    final remaining = changes
        .where((change) => syncInteger(change['seq']) > cursor)
        .toList();
    final page = remaining.take(1).toList();
    final next = page.isEmpty ? version : page.last['seq'];
    final more = remaining.length > page.length;
    return SyncPullResponse.fromJson({
      'changes': page,
      'nextCursor': next,
      'hasMore': more,
      'serverLastMutationId': hideWatermark ? null : committed[clientId],
      'acknowledgedMutationId':
          !committed.containsKey(clientId) || hideWatermark
          ? null
          : acknowledgementOverride ?? (more ? null : committed[clientId]),
    });
  }

  @override
  Future<SyncPushResponse> push({
    required String clientId,
    required List<SyncMutation> mutations,
    CancelToken? cancelToken,
  }) async {
    calls.add('push');
    checkNetwork();
    activePushes++;
    if (activePushes > maxActivePushes) maxActivePushes = activePushes;
    try {
      final mutation = mutations.single;
      sent.add(mutation);
      beforePush?.call(mutation);
      if (failBeforeCommit) {
        failBeforeCommit = false;
        throw DioException.connectionError(
          requestOptions: RequestOptions(),
          reason: '模拟请求尚未提交',
        );
      }
      hideWatermark = false;
      final last = committed[clientId] ?? 0;
      Map<String, Object?> result;
      if (mutation.mutationId <= last) {
        result = {'mutationId': mutation.mutationId, 'status': 'duplicate'};
      } else {
        if (mutation.mutationId != last + 1) throw StateError('服务端编号缺口');
        final target = mutation.action == 'subscribe';
        if (reject) {
          result = {
            'mutationId': mutation.mutationId,
            'status': 'rejected',
            'naturalKey': collectionId,
            'code': 'COLLECTION_NOT_FOUND',
            'message': '模拟不存在',
          };
        } else if (target == subscribed) {
          result = {
            'mutationId': mutation.mutationId,
            'status': 'noop',
            'naturalKey': collectionId,
            'entityId': version == 0 ? null : 'server-1',
            'serverVersion': version == 0 ? null : version,
          };
        } else if (mutation.baseVersion != (version == 0 ? null : version)) {
          result = {
            'mutationId': mutation.mutationId,
            'status': 'conflict',
            'naturalKey': collectionId,
            'entityId': 'server-1',
            'currentState': subscribed ? 'subscribed' : 'unsubscribed',
            'currentServerVersion': version,
          };
        } else {
          subscribed = target;
          version++;
          changes.add({
            'seq': version,
            ...remoteRecord(version, deleted: !target),
          });
          result = {
            'mutationId': mutation.mutationId,
            'status': 'applied',
            'naturalKey': collectionId,
            'entityId': 'server-1',
            'serverVersion': version,
          };
        }
        committed[clientId] = mutation.mutationId;
      }
      if (expireAfterPush) {
        expiredPulls++;
        expireAfterPush = false;
      }
      if (loseResponse) {
        loseResponse = false;
        throw DioException.connectionError(
          requestOptions: RequestOptions(),
          reason: '模拟提交后响应丢失',
        );
      }
      return SyncPushResponse.fromJson({
        'committedMutationId': committed[clientId],
        'results': [result],
      });
    } finally {
      activePushes--;
    }
  }
}
