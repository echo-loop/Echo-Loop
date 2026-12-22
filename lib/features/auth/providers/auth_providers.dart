library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../config/auth_config.dart' as auth_config;
import '../../../providers/startup_bootstrap_provider.dart';
import '../../../services/app_logger.dart';
import '../../../services/supabase_token_coordinator.dart';
import '../../../services/user_id_service.dart';
import '../apple_sign_in_credentials.dart';
import '../google_sign_in_credentials.dart';
import '../oauth_browser.dart';
import '../supabase_startup_gate.dart';
import '../third_party_sign_in_flow.dart';

/// 认证仓库接口。
///
/// 所有认证动作最终都应通过这层进入 Supabase，避免页面分散直连 SDK，
/// 从而保证登录方式再多，状态来源仍只有一份。
abstract class AuthRepository {
  Future<void> sendEmailOtp(String email);

  Future<AuthResponse> verifyEmailOtp({
    required String email,
    required String token,
  });

  Future<AuthResponse> signInWithApple();

  Future<AuthResponse> signInWithGoogle();

  /// 邮箱+密码登录。
  ///
  /// 仅用于审核员预建账号的隐藏入口，账号在 Supabase 后台手动创建。
  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  });

  Future<void> signOut();
}

class SupabaseAuthRepository implements AuthRepository {
  SupabaseAuthRepository(
    this._auth, {
    required this._signInFlows,
    this._oauthBrowser = const SystemOAuthBrowser(),
    this._appleCredentialsProvider =
        const NativeAppleSignInCredentialsProvider(),
    GoogleSignInCredentialsProvider? googleCredentialsProvider,
  }) : _googleCredentialsProvider =
           googleCredentialsProvider ?? NativeGoogleSignInCredentialsProvider();

  final GoTrueClient _auth;

  /// 由设备能力检测得出，登录入口展示前已完成，这里通常立即可用。
  final Future<ThirdPartySignInFlows> _signInFlows;
  final OAuthBrowser _oauthBrowser;
  final AppleSignInCredentialsProvider _appleCredentialsProvider;
  final GoogleSignInCredentialsProvider _googleCredentialsProvider;

  @override
  Future<void> sendEmailOtp(String email) {
    return _auth.signInWithOtp(email: email, shouldCreateUser: true);
  }

  @override
  Future<AuthResponse> verifyEmailOtp({
    required String email,
    required String token,
  }) {
    return _auth.verifyOTP(email: email, token: token, type: OtpType.email);
  }

  @override
  Future<AuthResponse> signInWithApple() async {
    return await switch ((await _signInFlows).apple) {
      ThirdPartySignInFlow.native => _signInWithNativeApple(),
      ThirdPartySignInFlow.browser => _signInWithAppleBrowser(),
      ThirdPartySignInFlow.unavailable => _throwUnavailable(
        OAuthProvider.apple,
        'Apple sign-in is not available in this build.',
      ),
    };
  }

  @override
  Future<AuthResponse> signInWithGoogle() async {
    return await switch ((await _signInFlows).google) {
      ThirdPartySignInFlow.native => _signInWithNativeGoogle(),
      ThirdPartySignInFlow.browser => _signInWithGoogleBrowser(),
      ThirdPartySignInFlow.unavailable => _throwUnavailable(
        OAuthProvider.google,
        'Google sign-in is not available in this build.',
      ),
    };
  }

  /// 入口已按授权方式隐藏，走到这里说明入口与规则不一致，需留痕排查。
  Never _throwUnavailable(OAuthProvider provider, String message) {
    AppLogger.log(
      'AuthFlow',
      'sign-in requested but unavailable provider=${provider.name}',
    );
    throw AuthException(message);
  }

  Future<AuthResponse> _signInWithAppleBrowser() {
    return _signInWithBrowser(OAuthProvider.apple);
  }

  Future<AuthResponse> _signInWithGoogleBrowser() {
    return _signInWithBrowser(
      OAuthProvider.google,
      // 浏览器会保留 Google 登录态，强制显示账号选择，避免无法换账号。
      queryParams: const {'prompt': 'select_account'},
    );
  }

  /// 在系统浏览器完成网页 OAuth（PKCE），再用回调中的授权码换取会话。
  Future<AuthResponse> _signInWithBrowser(
    OAuthProvider provider, {
    Map<String, String>? queryParams,
  }) async {
    final redirectUri = auth_config.oauthRedirectUri;
    AppLogger.log(
      'AuthOAuth',
      'browser sign-in start provider=${provider.name}',
    );
    try {
      final authorization = await _auth.getOAuthSignInUrl(
        provider: provider,
        redirectTo: redirectUri.toString(),
        queryParams: queryParams,
      );
      final callback = await _oauthBrowser.authorize(
        Uri.parse(authorization.url),
        callbackScheme: redirectUri.scheme,
      );
      // 只记录回调形态，不记录授权码。
      AppLogger.log(
        'AuthOAuth',
        'browser callback received provider=${provider.name} '
            'host=${callback.host} '
            'hasCode=${callback.queryParameters.containsKey('code')} '
            'error=${callback.queryParameters['error'] ?? 'none'} '
            'errorCode=${callback.queryParameters['error_code'] ?? 'none'}',
      );
      // 用户在授权页面点「取消」时，浏览器会带着 access_denied 正常回调。
      if (callback.queryParameters['error'] == 'access_denied') {
        throw const OAuthCanceledException();
      }
      final result = await _auth.getSessionFromUrl(callback);
      AppLogger.log(
        'AuthOAuth',
        'browser sign-in success provider=${provider.name} '
            'userId=${result.session.user.id}',
      );
      return AuthResponse(session: result.session);
    } on OAuthCanceledException {
      AppLogger.log(
        'AuthOAuth',
        'browser sign-in canceled provider=${provider.name}',
      );
      rethrow;
    } on AuthException catch (error) {
      AppLogger.log(
        'AuthOAuth',
        'browser sign-in failed provider=${provider.name} '
            'message=${error.message} status=${error.statusCode} '
            'code=${error.code}',
      );
      rethrow;
    } on PlatformException catch (error) {
      AppLogger.log(
        'AuthOAuth',
        'browser unavailable provider=${provider.name} '
            'code=${error.code} message=${error.message}',
      );
      rethrow;
    } catch (error) {
      AppLogger.log(
        'AuthOAuth',
        'browser sign-in error provider=${provider.name} '
            'errorType=${error.runtimeType} error=$error',
      );
      rethrow;
    }
  }

  Future<AuthResponse> _signInWithNativeApple() async {
    final rawNonce = _generateRawNonce();
    AppLogger.log('AuthApple', 'native sign-in start');
    final AuthorizationCredentialAppleID credential;
    try {
      credential = await _appleCredentialsProvider.getCredential(
        nonce: _sha256Hex(rawNonce),
      );
    } on SignInWithAppleException catch (error) {
      AppLogger.log(
        'AuthApple',
        'native credential failed errorType=${error.runtimeType} '
            'error=$error',
      );
      rethrow;
    }
    final idToken = credential.identityToken;
    if (idToken == null || idToken.isEmpty) {
      AppLogger.log('AuthApple', 'native credential returned empty idToken');
      throw const AuthException('Apple identity token is missing.');
    }

    final AuthResponse response;
    try {
      response = await _auth.signInWithIdToken(
        provider: OAuthProvider.apple,
        idToken: idToken,
        nonce: rawNonce,
      );
    } on AuthException catch (error) {
      AppLogger.log(
        'AuthApple',
        'Supabase signInWithIdToken failed message=${error.message} '
            'status=${error.statusCode} code=${error.code}',
      );
      rethrow;
    }
    AppLogger.log(
      'AuthApple',
      'native sign-in success userId=${response.user?.id}',
    );

    if (response.user?.email == null) {
      AppLogger.log(
        'Auth',
        'Apple sign-in without email claim: userId=${response.user?.id} '
            'credentialHasEmail=${credential.email?.isNotEmpty ?? false}',
      );
    }

    final userMetadata = _appleUserMetadata(credential);
    if (userMetadata.isNotEmpty) {
      try {
        await _auth.updateUser(UserAttributes(data: userMetadata));
      } catch (error, stackTrace) {
        AppLogger.log(
          'Auth',
          'Apple user metadata update failed: $error\n$stackTrace',
        );
      }
    }

    return response;
  }

  Future<AuthResponse> _signInWithNativeGoogle() async {
    final credential = await _googleCredentialsProvider.getCredentials();
    try {
      AppLogger.log('AuthGoogle', 'Supabase signInWithIdToken start');
      final response = await _auth.signInWithIdToken(
        provider: OAuthProvider.google,
        idToken: credential.idToken,
        accessToken: credential.accessToken,
      );
      AppLogger.log(
        'AuthGoogle',
        'Supabase signInWithIdToken success userId=${response.user?.id}',
      );
      return response;
    } on AuthException catch (error) {
      AppLogger.log(
        'AuthGoogle',
        'Supabase signInWithIdToken failed message=${error.message} '
            'status=${error.statusCode} code=${error.code}',
      );
      rethrow;
    }
  }

  @override
  Future<AuthResponse> signInWithPassword({
    required String email,
    required String password,
  }) async {
    try {
      AppLogger.log('AuthPassword', 'Supabase signInWithPassword start');
      final response = await _auth.signInWithPassword(
        email: email,
        password: password,
      );
      AppLogger.log(
        'AuthPassword',
        'Supabase signInWithPassword success userId=${response.user?.id}',
      );
      return response;
    } on AuthException catch (error) {
      AppLogger.log(
        'AuthPassword',
        'Supabase signInWithPassword failed message=${error.message} '
            'status=${error.statusCode} code=${error.code}',
      );
      rethrow;
    }
  }

  @override
  Future<void> signOut() {
    return _auth.signOut();
  }
}

const _nonceCharacters =
    '0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._';

String _generateRawNonce({int length = 32, Random? random}) {
  final generator = random ?? Random.secure();
  return List.generate(
    length,
    (_) => _nonceCharacters[generator.nextInt(_nonceCharacters.length)],
  ).join();
}

String _sha256Hex(String input) {
  return sha256.convert(utf8.encode(input)).toString();
}

/// 从 Apple 凭证提取需要回写到 `auth.users.raw_user_meta_data` 的字段。
///
Map<String, String> _appleUserMetadata(
  AuthorizationCredentialAppleID credential,
) {
  final givenName = credential.givenName?.trim();
  final familyName = credential.familyName?.trim();
  final parts = [
    if (givenName != null && givenName.isNotEmpty) givenName,
    if (familyName != null && familyName.isNotEmpty) familyName,
  ];
  final fullName = parts.join(' ').trim();
  final email = credential.email?.trim();

  return {
    if (fullName.isNotEmpty) 'full_name': fullName,
    if (givenName != null && givenName.isNotEmpty) 'given_name': givenName,
    if (familyName != null && familyName.isNotEmpty) 'family_name': familyName,
    if (email != null && email.isNotEmpty) 'apple_email': email,
  };
}

/// 默认认证仓库。
///
/// 未配置 Supabase 时调用动作会立刻抛错，避免页面误以为认证成功。
final authRepositoryProvider = Provider<AuthRepository>((ref) {
  if (!ref.watch(supabaseSdkReadyProvider)) {
    throw AuthException('Supabase auth is not configured.');
  }
  return SupabaseAuthRepository(
    Supabase.instance.client.auth,
    signInFlows: ref.watch(thirdPartySignInFlowsProvider.future),
    oauthBrowser: ref.watch(oauthBrowserProvider),
  );
});

/// 统一认证控制器。
///
/// 页面只调用这里暴露的方法，不直接操作 `Supabase.instance.client.auth`。
/// 真正的登录态仍以 `supabaseSessionProvider` 为唯一事实来源。
class AuthAnalyticsSync {
  AuthAnalyticsSync(this._ref);

  final Ref _ref;

  /// 将当前登录用户同步到分析系统。
  ///
  /// 匿名阶段不应调用；调用方需先确保 [user] 非空。
  Future<void> syncSignedInUser(User user) async {
    final analytics = _ref.read(analyticsServiceProvider);
    await analytics.setUserId(user.id);
    await analytics.registerSuperProperties({'supabase_user_id': user.id});

    final resolvedEmail = user.email;
    if (resolvedEmail != null && resolvedEmail.isNotEmpty) {
      await analytics.setUserProperty('email', resolvedEmail);
    }

    final anonymousId = await _ref.read(userIdProvider);
    await analytics.setUserProperty('app_anonymous_id', anonymousId);
  }

  /// 根据 session 变化同步分析身份。
  ///
  /// 仅在"已登录 -> 已登出"时 reset，避免匿名启动阶段反复生成新 distinct id。
  Future<void> syncSessionChange({
    required Session? previous,
    required Session? current,
  }) async {
    final previousUser = previous?.user;
    final currentUser = current?.user;

    if (currentUser != null) {
      await syncSignedInUser(currentUser);
      return;
    }

    if (previousUser != null) {
      await _ref
          .read(analyticsServiceProvider)
          .unregisterSuperProperty('supabase_user_id');
      await _ref.read(analyticsServiceProvider).setUserId(null);
    }
  }
}

final authAnalyticsSyncProvider = Provider<AuthAnalyticsSync>((ref) {
  return AuthAnalyticsSync(ref);
});

class AuthController {
  AuthController(this._ref);

  final Ref _ref;

  AuthRepository get _repository => _ref.read(authRepositoryProvider);

  Future<void> requestEmailOtp(String email) {
    return _repository.sendEmailOtp(email);
  }

  Future<void> verifyEmailOtp({
    required String email,
    required String token,
  }) async {
    final response = await _repository.verifyEmailOtp(
      email: email,
      token: token,
    );
    final user = response.user;
    if (user != null) {
      await _ref.read(authAnalyticsSyncProvider).syncSignedInUser(user);
    }
  }

  Future<void> signInWithApple() async {
    final response = await _repository.signInWithApple();
    final user = response.user;
    if (user != null) {
      await _ref.read(authAnalyticsSyncProvider).syncSignedInUser(user);
    }
  }

  Future<void> signInWithGoogle() async {
    final response = await _repository.signInWithGoogle();
    final user = response.user;
    if (user != null) {
      await _ref.read(authAnalyticsSyncProvider).syncSignedInUser(user);
    }
  }

  Future<void> signInWithPassword({
    required String email,
    required String password,
  }) async {
    final response = await _repository.signInWithPassword(
      email: email,
      password: password,
    );
    final user = response.user;
    if (user != null) {
      await _ref.read(authAnalyticsSyncProvider).syncSignedInUser(user);
    }
  }

  Future<void> signOut() async {
    await _repository.signOut();
    await _ref.read(analyticsServiceProvider).setUserId(null);
  }
}

final authControllerProvider = Provider<AuthController>((ref) {
  return AuthController(ref);
});

/// 当前 Supabase Session 的响应式来源。
///
/// 首值：SDK 启动完成后 `onAuthStateChange` 发出的 `initialSession` 事件。
/// 后续：该流的每个认证事件（signedIn / signedOut / tokenRefreshed 等都会带
/// `session`）。不会把 SDK 恢复期间暂时为空的 `currentSession` 当作匿名首值。
///
/// 地区与配置尚未解析时保持 pending；确定当前进程所选 Supabase 配置不完整后
/// emit `null`，等价于匿名态，调用方无需特殊判断。
final supabaseSessionProvider = StreamProvider<Session?>((ref) {
  final authConfiguration = ref.watch(supabaseAuthConfiguredProvider.future);
  return _sessionAfterStartup(ref, authConfiguration);
});

/// Supabase Auth 客户端入口；测试可替换为内存实现。
final supabaseAuthClientProvider = Provider<GoTrueClient>((ref) {
  return Supabase.instance.client.auth;
});

/// 启动期接管 [supabaseSessionProvider]：先挂常驻监听，再等待首个 session。
///
/// 顺序是契约，不可颠倒。Riverpod 3 会暂停没有监听者的 StreamProvider，连带暂停
/// 底层 Supabase 订阅、缓冲事件而不投递。若先 `read(.future)`，在没有 widget 监听时
/// 会永久挂起，常驻监听也就装不上；会话状态只能停在 loading，直到某个页面 watch 才恢复，
/// 期间登录成功也不会被感知（表现为已登录却仍提示未登录）。
///
/// 返回的订阅需由调用方持有到应用退出；之后每次认证状态变化都会回调 [onChanged]。
({
  ProviderSubscription<AsyncValue<Session?>> subscription,
  Future<Session?> initialSession,
})
startSupabaseSessionTracking(
  ProviderContainer container, {
  required void Function(
    AsyncValue<Session?>? previous,
    AsyncValue<Session?> next,
  )
  onChanged,
}) {
  final subscription = container.listen(
    supabaseSessionProvider,
    onChanged,
    fireImmediately: true,
  );
  return (
    subscription: subscription,
    initialSession: container.read(supabaseSessionProvider.future),
  );
}

Stream<Session?> _sessionAfterStartup(
  Ref ref,
  Future<bool> authConfiguration,
) async* {
  bool isConfigured;
  try {
    isConfigured = await authConfiguration;
  } catch (error) {
    AppLogger.log(
      'AuthSession',
      'Supabase config resolution failed; use anonymous fallback '
          'errorType=${error.runtimeType}',
    );
    yield null;
    return;
  }
  if (!isConfigured) {
    yield null;
    return;
  }

  // SDK 尚未完成第三方启动时，不能把「尚未解析」误当成「确认匿名」。
  // 否则订阅控制器会提前以匿名身份对账，登录用户随后会出现 free 闪烁。
  ThirdPartyStartupReport startup;
  try {
    startup = await ref.read(thirdPartyStartupProvider.future);
  } catch (error) {
    AppLogger.log(
      'AuthSession',
      'Supabase startup failed; use anonymous fallback '
          'errorType=${error.runtimeType}',
    );
    yield null;
    return;
  }
  if (!startup.isSupabaseReady) {
    yield null;
    return;
  }

  final auth = ref.read(supabaseAuthClientProvider);
  final initialSession = auth.currentSession;
  AppLogger.log(
    'AuthSession',
    'provider_created currentSession=${initialSession == null ? "unresolved_or_anonymous" : "signedIn"} '
        'userId=${initialSession?.user.id ?? "none"}',
  );

  // currentSession 可能在 Supabase.initialize() 返回时仍为空；必须先监听
  // onAuthStateChange，等待 initialSession 事件作为首次认证结果。
  yield* auth.onAuthStateChange.map((event) {
    final session = event.session;
    AppLogger.log(
      'AuthSession',
      'auth_state_changed event=${event.event.name} '
          'session=${session == null ? "anonymous" : "signedIn"} '
          'userId=${session?.user.id ?? "none"}',
    );
    return session;
  });
}

/// 自建后端鉴权请求共享的 Token Gate。
///
/// 未配置 Supabase 的离线构建返回 null；生产 API client 只在非空时安装鉴权拦截器。
final supabaseTokenCoordinatorProvider = Provider<SupabaseTokenCoordinator?>((
  ref,
) {
  if (!ref.watch(supabaseSdkReadyProvider)) {
    return null;
  }
  final coordinator = SupabaseTokenCoordinator(
    SupabaseAuthSessionSource(Supabase.instance.client.auth),
  );
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// 当前是否已登录的便捷 Provider。
///
/// UI 层 `ref.watch(isAuthenticatedProvider)` 比 `watch(supabaseSessionProvider)
/// .value != null` 更直观。
final isAuthenticatedProvider = Provider<bool>((ref) {
  final session = ref.watch(supabaseSessionProvider).value;
  return session != null;
});
