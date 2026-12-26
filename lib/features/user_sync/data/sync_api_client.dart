import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../../services/app_logger.dart';
import '../../../services/backend_dio.dart';
import '../../../services/runtime_endpoint_router.dart';
import '../../../services/supabase_token_coordinator.dart';
import '../domain/favorite_sync_model.dart';
import '../domain/sync_json.dart';
import '../domain/sync_protocol.dart';

/// 协议错误保留稳定错误码和重试提示；不将请求失败伪装成空数据。
class SyncApiException implements Exception {
  const SyncApiException({
    required this.statusCode,
    required this.code,
    required this.message,
    this.expectedMutationId,
    this.retryAfter,
  });

  final int statusCode;
  final String code;
  final String message;
  final int? expectedMutationId;
  final Duration? retryAfter;

  @override
  String toString() => 'SyncApiException(status=$statusCode, code=$code)';
}

/// [entityTypes] 为客户端声明支持的实体类型（契约 §2.4）；为 null 时不声明，
/// 服务端返回全部已注册的实体类型。
abstract interface class SyncRemoteDataSource {
  Future<SyncBootstrapResponse> bootstrap({
    String? pageToken,
    int limit = 200,
    Set<String>? entityTypes,
    CancelToken? cancelToken,
  });
  Future<SyncPullResponse> pull({
    required String clientId,
    required int cursor,
    int limit = 100,
    Set<String>? entityTypes,
    CancelToken? cancelToken,
  });
  Future<SyncPushResponse> push({
    required String clientId,
    required List<SyncMutation> mutations,
    CancelToken? cancelToken,
  });
}

class SyncApiClient implements SyncRemoteDataSource {
  SyncApiClient(
    this._dio, {
    DateTime Function()? now,
    void Function(String)? log,
    String? expectedUserId,
    String? Function()? currentUserId,
  }) : _now = now ?? DateTime.now,
       _log = log ?? ((message) => AppLogger.log('UserSyncApi', message)) {
    if (expectedUserId != null) {
      if (currentUserId == null) throw ArgumentError('账号绑定需要当前身份读取器');
      _dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            if (currentUserId() != expectedUserId ||
                (options.cancelToken?.isCancelled ?? false)) {
              handler.reject(
                DioException.requestCancelled(
                  requestOptions: options,
                  reason: '同步账号已变化',
                ),
              );
            } else {
              handler.next(options);
            }
          },
        ),
      );
    }
  }

  /// 生产入口沿用统一后端工厂和 Token Gate，仅关闭本接口的业务正文日志。
  factory SyncApiClient.authenticated({
    required SupabaseTokenCoordinator tokenCoordinator,
    required RuntimeEndpointRouter endpointRouter,
    required String expectedUserId,
    required String? Function() currentUserId,
    void Function(String)? log,
  }) {
    final client = SyncApiClient(
      createAuthenticatedBackendDio(
        tokenCoordinator: tokenCoordinator,
        endpointRouter: endpointRouter,
        apiLogTag: 'USER_SYNC',
        apiLogPrint: log,
        logBodies: false,
      ),
      log: log,
      expectedUserId: expectedUserId,
      currentUserId: currentUserId,
    );
    return client;
  }

  /// 随每次拉取声明的音频来源。服务端不会向未声明的客户端下发其无法解码的来源。
  static final _audioSources = (syncedAudioSources.toList()..sort()).join(',');

  final Dio _dio;
  final DateTime Function() _now;
  final void Function(String) _log;

  @override
  Future<SyncBootstrapResponse> bootstrap({
    String? pageToken,
    int limit = 200,
    Set<String>? entityTypes,
    CancelToken? cancelToken,
  }) async {
    _validateLimit(limit, 500);
    if (pageToken != null) syncString(pageToken, maxLength: 512);
    final response = await _request(
      () => _dio.get<Object?>(
        '/api/v1/me/sync/bootstrap',
        queryParameters: {
          if (pageToken != null) 'pageToken': pageToken,
          'limit': limit,
          ...?_entityTypesQuery(entityTypes),
          'audioSources': _audioSources,
        },
        options: authRetryOnceOptions(),
        cancelToken: cancelToken,
      ),
    );
    final page = SyncBootstrapResponse.fromJson(response.data);
    _log(
      'Bootstrap 分页已读取 count=${page.items.length} baseCursor=${page.baseCursor} hasMore=${page.nextPageToken != null}',
    );
    return page;
  }

  @override
  Future<SyncPullResponse> pull({
    required String clientId,
    required int cursor,
    int limit = 100,
    Set<String>? entityTypes,
    CancelToken? cancelToken,
  }) async {
    syncClientId(clientId);
    syncInteger(cursor);
    _validateLimit(limit, 200);
    final response = await _request(
      () => _dio.get<Object?>(
        '/api/v1/me/sync/pull',
        queryParameters: {
          'clientId': clientId,
          'cursor': cursor,
          'limit': limit,
          ...?_entityTypesQuery(entityTypes),
          'audioSources': _audioSources,
        },
        options: authRetryOnceOptions(),
        cancelToken: cancelToken,
      ),
    );
    final page = SyncPullResponse.fromJson(response.data);
    if (page.nextCursor < cursor ||
        page.changes.any((change) => change.seq <= cursor)) {
      throw const FormatException('Pull 返回了已应用范围内的数据或倒退的 Cursor');
    }
    _log(
      'Pull 分页已读取 count=${page.changes.length} cursor=$cursor nextCursor=${page.nextCursor} '
      'hasMore=${page.hasMore} serverLast=${page.serverLastMutationId} acknowledged=${page.acknowledgedMutationId}',
    );
    return page;
  }

  @override
  Future<SyncPushResponse> push({
    required String clientId,
    required List<SyncMutation> mutations,
    CancelToken? cancelToken,
  }) async {
    syncClientId(clientId);
    final batch = List<SyncMutation>.of(mutations, growable: false);
    if (batch.isEmpty || batch.length > 200) {
      throw ArgumentError.value(
        batch.length,
        'mutations',
        '每次必须提交 1 至 200 条操作',
      );
    }
    for (var index = 0; index < batch.length; index++) {
      if (batch[index].mutationId != batch.first.mutationId + index) {
        throw ArgumentError('同一 Push 批次的 Mutation ID 必须连续');
      }
    }
    final body = {
      'schemaVersion': syncSchemaVersion,
      'clientId': clientId,
      'mutations': batch
          .map((mutation) => mutation.toJson())
          .toList(growable: false),
    };
    if (utf8.encode(jsonEncode(body)).length > 1024 * 1024) {
      throw ArgumentError('Push 请求体超过服务端 1 MiB 上限');
    }
    final response = await _request(
      () => _dio.post<Object?>(
        '/api/v1/me/sync/push',
        data: body,
        options: authRetryOnceOptions(
          headers: {Headers.contentTypeHeader: Headers.jsonContentType},
        ),
        cancelToken: cancelToken,
      ),
    );
    final result = SyncPushResponse.fromJson(response.data);
    if (result.results.length != batch.length ||
        result.results.indexed.any(
          (entry) => entry.$2.mutationId != batch[entry.$1].mutationId,
        )) {
      throw const FormatException('Push 处理结果与提交的操作不匹配');
    }
    _log(
      'Push 已处理 first=${batch.first.mutationId} last=${batch.last.mutationId} '
      'committed=${result.committedMutationId} statuses=${result.results.map((item) => item.status).join(",")}',
    );
    return result;
  }

  Future<Response<Object?>> _request(
    Future<Response<Object?>> Function() send,
  ) async {
    try {
      return await send();
    } on DioException catch (error) {
      final response = error.response;
      final body = response?.data;
      if (response == null ||
          body is! Map<String, Object?> ||
          body['error'] is! String ||
          body['message'] is! String) {
        rethrow;
      }
      final failure = SyncApiException(
        statusCode: response.statusCode ?? 500,
        code: syncString(body['error']),
        message: syncString(body['message']),
        expectedMutationId: body.containsKey('expectedMutationId')
            ? syncNullableInteger(body, 'expectedMutationId', minimum: 1)
            : null,
        retryAfter: _retryAfter(response.headers.value('retry-after')),
      );
      _log(
        '同步请求失败 status=${failure.statusCode} code=${failure.code} retryAfterSeconds=${failure.retryAfter?.inSeconds}',
      );
      throw failure;
    }
  }

  Duration? _retryAfter(String? header) {
    if (header == null) return null;
    final seconds = int.tryParse(header.trim());
    if (seconds != null) return seconds < 0 ? null : Duration(seconds: seconds);
    try {
      final delay = HttpDate.parse(header).difference(_now());
      return delay.isNegative ? Duration.zero : delay;
    } on HttpException {
      return null;
    }
  }

  /// 逗号分隔、排序后的实体类型，请求内容与声明顺序无关。
  Map<String, Object?>? _entityTypesQuery(Set<String>? entityTypes) {
    if (entityTypes == null) return null;
    final types = entityTypes.toList()..sort();
    if (types.isEmpty ||
        types.any((type) => syncString(type, maxLength: 64).contains(','))) {
      throw ArgumentError.value(entityTypes, 'entityTypes', '实体类型声明无效');
    }
    return {'entityTypes': types.join(',')};
  }

  void _validateLimit(int value, int max) {
    if (value < 1 || value > max) throw ArgumentError.value(value, 'limit');
  }

  void dispose() => _dio.close(force: true);
}
