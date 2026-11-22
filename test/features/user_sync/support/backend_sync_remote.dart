import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:echo_loop/config/regional_service_endpoints.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:echo_loop/services/runtime_endpoint_router.dart';
import 'package:echo_loop/services/supabase_token_coordinator.dart';

/// 联调环境配置，全部来自环境变量；任一缺失时联调测试跳过。
///
/// 由 `scripts/test_user_sync_backend.sh` 为专用测试账号签发令牌后注入。
class BackendSyncConfig {
  const BackendSyncConfig({
    required this.apiBaseUrl,
    required this.accessToken,
    required this.userId,
    required this.databaseUri,
  });

  final String apiBaseUrl;
  final String accessToken;
  final String userId;

  /// 只读数据库连接串，仅用于核对同步相关表。
  final String databaseUri;

  static BackendSyncConfig? fromEnvironment() {
    final env = Platform.environment;
    final api = env['USER_SYNC_E2E_API'];
    final token = env['USER_SYNC_E2E_TOKEN'];
    final userId = env['USER_SYNC_E2E_USER_ID'];
    final database = env['ECHO_LOOP_DB_READ_ONLY_URI'];
    if ([api, token, userId, database].any((value) => value == null)) {
      return null;
    }
    return BackendSyncConfig(
      apiBaseUrl: api!,
      accessToken: token!,
      userId: userId!.toLowerCase(),
      databaseUri: database!,
    );
  }
}

/// 固定 access token 的会话源，让生产 Token Gate 与鉴权拦截器照常工作。
class _FixedSession implements AuthSessionSource {
  _FixedSession(this._snapshot);

  final AuthSessionSnapshot _snapshot;

  @override
  AuthSessionSnapshot? get currentSession => _snapshot;

  @override
  Stream<AuthSessionEvent> get onAuthStateChange => const Stream.empty();

  /// 测试令牌无法刷新；保持原令牌，让服务端的 401 原样返回给同步流程。
  @override
  Future<void> refreshSession() async {}
}

/// 从 JWT 的 `exp` 读取到期时间；Token Gate 对没有到期时间的令牌 fail closed。
///
/// 非 JWT 的无效令牌（模拟登录失效）给一小时有效期，让请求照常发出并由服务端返回 401。
DateTime _expiryOf(String token) {
  final parts = token.split('.');
  if (parts.length != 3) {
    return DateTime.now().toUtc().add(const Duration(hours: 1));
  }
  final payload = jsonDecode(
    utf8.decode(base64Url.decode(base64Url.normalize(parts[1]))),
  );
  final exp = (payload as Map<String, Object?>)['exp'];
  if (exp is! int) throw const FormatException('测试令牌缺少 exp');
  return DateTime.fromMillisecondsSinceEpoch(exp * 1000, isUtc: true);
}

/// 连接本地后端的生产同步客户端，并可注入网络故障。
///
/// 请求经由生产的 [SyncApiClient.authenticated]（Token Gate、client-info 头、
/// 401 单次重试、账号绑定校验）；故障只在客户端一侧模拟，服务端行为全部真实。
class BackendSyncRemote implements SyncRemoteDataSource {
  BackendSyncRemote(
    BackendSyncConfig config, {
    required String expectedUserId,
    required String? Function() currentUserId,
    String? accessToken,
  }) {
    final token = accessToken ?? config.accessToken;
    _coordinator = SupabaseTokenCoordinator(
      _FixedSession(
        AuthSessionSnapshot(
          userId: expectedUserId,
          accessToken: token,
          expiresAt: _expiryOf(token),
        ),
      ),
    );
    final api = config.apiBaseUrl;
    _client = SyncApiClient.authenticated(
      tokenCoordinator: _coordinator,
      endpointRouter: RuntimeEndpointRouter(
        endpoints: RegionalServiceEndpoints(
          globalApiBaseUrl: api,
          chinaApiBaseUrl: api,
          globalStaticCdnBaseUrl: api,
          chinaStaticCdnBaseUrl: api,
        ),
      ),
      expectedUserId: expectedUserId,
      currentUserId: currentUserId,
    );
  }

  late final SupabaseTokenCoordinator _coordinator;
  late final SyncApiClient _client;

  /// 为 true 时请求不发出，直接按连接失败处理。
  bool offline = false;

  /// 为 true 时下一次 Push 正常提交到服务端，但客户端收不到响应。
  bool loseNextPushResponse = false;

  /// 阻塞下一次 Push 的发送，模拟请求在途。
  Completer<void>? pushGate;

  /// 实际发出的 Mutation。
  final List<SyncMutation> sent = [];
  int requests = 0;

  void _checkNetwork() {
    if (offline) {
      throw DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: '模拟离线',
      );
    }
    requests++;
  }

  @override
  Future<SyncBootstrapResponse> bootstrap({
    String? pageToken,
    int limit = 200,
    CancelToken? cancelToken,
  }) {
    _checkNetwork();
    return _client.bootstrap(
      pageToken: pageToken,
      limit: limit,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<SyncPullResponse> pull({
    required String clientId,
    required int cursor,
    int limit = 100,
    CancelToken? cancelToken,
  }) {
    _checkNetwork();
    return _client.pull(
      clientId: clientId,
      cursor: cursor,
      limit: limit,
      cancelToken: cancelToken,
    );
  }

  @override
  Future<SyncPushResponse> push({
    required String clientId,
    required List<SyncMutation> mutations,
    CancelToken? cancelToken,
  }) async {
    _checkNetwork();
    await pushGate?.future;
    sent.addAll(mutations);
    final response = await _client.push(
      clientId: clientId,
      mutations: mutations,
      cancelToken: cancelToken,
    );
    if (loseNextPushResponse) {
      loseNextPushResponse = false;
      throw DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: '模拟提交后响应丢失',
      );
    }
    return response;
  }

  void dispose() => _coordinator.dispose();
}
