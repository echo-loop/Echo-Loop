/// `supabaseSessionProvider` / `isAuthenticatedProvider` 基线测试。
///
/// 步骤 0 阶段：Supabase 凭据未通过 `--dart-define` 注入，
/// 所选 Supabase 配置不完整时，provider 走 fallback 分支永远 emit `null`。
/// 验证 fallback 分支不崩、行为合理，避免后续步骤回归。
library;

import 'dart:async';

import 'package:echo_loop/analytics/analytics_providers.dart';
import 'package:echo_loop/analytics/analytics_service.dart';
import 'package:echo_loop/features/auth/apple_sign_in_credentials.dart';
import 'package:echo_loop/features/auth/google_sign_in_credentials.dart';
import 'package:echo_loop/features/auth/oauth_browser.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/auth/supabase_startup_gate.dart';
import 'package:echo_loop/features/auth/third_party_sign_in_flow.dart';
import 'package:echo_loop/providers/startup_bootstrap_provider.dart';
import 'package:echo_loop/services/user_id_service.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../helpers/mock_providers.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

class _MockAnalyticsService extends Mock implements AnalyticsService {}

class _MockGoTrueClient extends Mock implements GoTrueClient {}

class _FakeAppleCredentialsProvider implements AppleSignInCredentialsProvider {
  _FakeAppleCredentialsProvider(this.credential);

  final AuthorizationCredentialAppleID credential;
  String? receivedNonce;

  @override
  Future<AuthorizationCredentialAppleID> getCredential({
    required String nonce,
  }) async {
    receivedNonce = nonce;
    return credential;
  }
}

class _FakeGoogleCredentialsProvider
    implements GoogleSignInCredentialsProvider {
  _FakeGoogleCredentialsProvider(this.credentials);

  final GoogleSignInCredentials credentials;

  @override
  Future<GoogleSignInCredentials> getCredentials() async {
    return credentials;
  }
}

class _ThrowingGoogleCredentialsProvider
    implements GoogleSignInCredentialsProvider {
  @override
  Future<GoogleSignInCredentials> getCredentials() async {
    throw const AuthException('Google identity token is missing.');
  }
}

class _FakeOAuthBrowser implements OAuthBrowser {
  _FakeOAuthBrowser(this._onAuthorize);

  final Uri Function() _onAuthorize;
  Uri? openedUri;
  Uri? receivedRedirectUri;

  @override
  bool get needsManualCancel => false;

  @override
  void cancel() {}

  @override
  Future<Uri> authorize(
    Uri authorizationUri, {
    required Uri redirectUri,
  }) async {
    openedUri = authorizationUri;
    receivedRedirectUri = redirectUri;
    return _onAuthorize();
  }
}

const _nativeFlows = ThirdPartySignInFlows(
  apple: ThirdPartySignInFlow.native,
  google: ThirdPartySignInFlow.native,
);

const _browserFlows = ThirdPartySignInFlows(
  apple: ThirdPartySignInFlow.browser,
  google: ThirdPartySignInFlow.browser,
);

class _FakeUserAttributes extends Fake implements UserAttributes {}

/// 模拟 gotrue 的 `onAuthStateChange`：每个新订阅都会先回放最近一次认证状态。
class _ReplayingAuthStateChanges {
  final StreamController<AuthState> _broadcast =
      StreamController<AuthState>.broadcast();
  AuthState? _latest;

  Stream<AuthState> get stream => Stream<AuthState>.multi((controller) {
    final latest = _latest;
    if (latest != null) controller.add(latest);
    final subscription = _broadcast.stream.listen(
      controller.add,
      onError: controller.addError,
      onDone: controller.close,
    );
    controller.onCancel = subscription.cancel;
  });

  void emit(AuthState state) {
    _latest = state;
    _broadcast.add(state);
  }
}

Session _sessionFor(String userId) => Session(
  accessToken: 'token-$userId',
  tokenType: 'bearer',
  user: User(
    id: userId,
    appMetadata: const {},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-11-03T00:00:00.000Z',
  ),
);

void main() {
  setUpAll(() {
    registerFallbackValue(_FakeUserAttributes());
    registerFallbackValue(OAuthProvider.apple);
    registerFallbackValue(Uri());
  });

  group('supabaseSessionProvider（Supabase 未配置 fallback 分支）', () {
    test('首值 emit null（匿名态）', () async {
      final container = ProviderContainer(
        overrides: dedupeOverrides([
          supabaseAuthConfiguredProvider.overrideWith((ref) async => false),
        ]),
      );
      addTearDown(container.dispose);

      await _sessionFuture(container);

      final value = container.read(supabaseSessionProvider).value;
      expect(value, isNull);
    });

    test('Supabase 配置解析失败时回退为匿名 Session', () async {
      final container = ProviderContainer(
        overrides: dedupeOverrides([
          supabaseAuthConfiguredProvider.overrideWith(
            (ref) async => throw StateError('region resolution failed'),
          ),
        ]),
      );
      addTearDown(container.dispose);

      expect(await _sessionFuture(container), isNull);
    });
  });

  group('isAuthenticatedProvider', () {
    test('未配置时为 false', () async {
      final container = _unconfiguredSupabaseContainer();
      addTearDown(container.dispose);

      await _sessionFuture(container);

      expect(container.read(isAuthenticatedProvider), isFalse);
    });

    test('地区配置尚未解析时 .future 保持 pending，解析后发出匿名值', () async {
      final configGate = Completer<bool>();
      final container = ProviderContainer(
        overrides: dedupeOverrides([
          supabaseAuthConfiguredProvider.overrideWith(
            (ref) => configGate.future,
          ),
        ]),
      );
      addTearDown(container.dispose);

      final sessionFuture = _sessionFuture(container);

      expect(container.read(supabaseSessionProvider).isLoading, isTrue);

      configGate.complete(false);
      expect(await sessionFuture, isNull);

      expect(container.read(supabaseSessionProvider).hasValue, isTrue);
      expect(container.read(supabaseSessionProvider).value, isNull);
    });

    test('第三方启动失败时回退为匿名 Session', () async {
      final container = ProviderContainer(
        overrides: dedupeOverrides([
          supabaseAuthConfiguredProvider.overrideWith((ref) async => true),
          thirdPartyStartupProvider.overrideWith(
            (ref) async => throw StateError('Supabase initialization failed'),
          ),
        ]),
      );
      addTearDown(container.dispose);

      expect(await _sessionFuture(container), isNull);
    });

    test('Supabase SDK 未就绪时回退为匿名 Session', () async {
      final container = ProviderContainer(
        overrides: dedupeOverrides([
          supabaseAuthConfiguredProvider.overrideWith((ref) async => true),
          thirdPartyStartupProvider.overrideWith(
            (ref) async => const ThirdPartyStartupReport(
              issues: [],
              isSupabaseReady: false,
              isRevenueCatReady: false,
            ),
          ),
        ]),
      );
      addTearDown(container.dispose);

      expect(await _sessionFuture(container), isNull);
    });
  });

  group('startSupabaseSessionTracking（启动期常驻监听）', () {
    late _MockGoTrueClient auth;
    late _ReplayingAuthStateChanges authStates;
    late ProviderContainer container;

    setUp(() {
      auth = _MockGoTrueClient();
      authStates = _ReplayingAuthStateChanges();
      when(() => auth.onAuthStateChange).thenAnswer((_) => authStates.stream);
      when(() => auth.currentSession).thenReturn(null);
      container = ProviderContainer(
        overrides: dedupeOverrides([
          supabaseAuthConfiguredProvider.overrideWith((ref) async => true),
          thirdPartyStartupProvider.overrideWith(
            (ref) async => const ThirdPartyStartupReport(
              issues: [],
              isSupabaseReady: true,
              isRevenueCatReady: false,
            ),
          ),
          supabaseAuthClientProvider.overrideWithValue(auth),
        ]),
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('无 widget 监听时，仍能等到已恢复的 session', () async {
      authStates.emit(
        AuthState(AuthChangeEvent.initialSession, _sessionFor('restored-user')),
      );

      final tracking = startSupabaseSessionTracking(
        container,
        onChanged: (_, __) {},
      );
      addTearDown(tracking.subscription.close);

      final session = await tracking.initialSession.timeout(
        const Duration(seconds: 2),
      );
      expect(session?.user.id, 'restored-user');
    });

    test('接管后，无其它监听者时的登录与登出都会反映到 isAuthenticatedProvider', () async {
      authStates.emit(const AuthState(AuthChangeEvent.initialSession, null));

      final tracking = startSupabaseSessionTracking(
        container,
        onChanged: (_, __) {},
      );
      addTearDown(tracking.subscription.close);
      await tracking.initialSession;
      expect(container.read(isAuthenticatedProvider), isFalse);

      authStates.emit(
        AuthState(AuthChangeEvent.signedIn, _sessionFor('user-1')),
      );
      await Future<void>.delayed(Duration.zero);
      expect(container.read(isAuthenticatedProvider), isTrue);

      authStates.emit(const AuthState(AuthChangeEvent.signedOut, null));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(isAuthenticatedProvider), isFalse);
    });
  });

  group('AuthController', () {
    late _MockAuthRepository repository;
    late _MockAnalyticsService analytics;
    late ProviderContainer container;

    setUp(() {
      repository = _MockAuthRepository();
      analytics = _MockAnalyticsService();
      container = ProviderContainer(
        overrides: dedupeOverrides([
          authRepositoryProvider.overrideWithValue(repository),
          analyticsServiceProvider.overrideWithValue(analytics),
          userIdProvider.overrideWithValue(Future<String>.value('anon-123')),
        ]),
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('requestEmailOtp 通过统一仓库发送验证码', () async {
      when(
        () => repository.sendEmailOtp('user@example.com'),
      ).thenAnswer((_) async {});

      await container
          .read(authControllerProvider)
          .requestEmailOtp('user@example.com');

      verify(() => repository.sendEmailOtp('user@example.com')).called(1);
    });

    test('verifyEmailOtp 通过统一仓库验证并同步 analytics 身份属性', () async {
      final user = User(
        id: 'user-1',
        email: 'user@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-03T00:00:00.000Z',
      );
      final response = AuthResponse(session: null, user: user);

      when(
        () => repository.verifyEmailOtp(
          email: 'user@example.com',
          token: '123456',
        ),
      ).thenAnswer((_) async => response);
      when(() => analytics.setUserId('user-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({'supabase_user_id': 'user-1'}),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('email', 'user@example.com'),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container
          .read(authControllerProvider)
          .verifyEmailOtp(email: 'user@example.com', token: '123456');

      verify(
        () => repository.verifyEmailOtp(
          email: 'user@example.com',
          token: '123456',
        ),
      ).called(1);
      verify(() => analytics.setUserId('user-1')).called(1);
      verify(
        () => analytics.registerSuperProperties({'supabase_user_id': 'user-1'}),
      ).called(1);
      verify(
        () => analytics.setUserProperty('email', 'user@example.com'),
      ).called(1);
      verify(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).called(1);
    });

    test('verifyEmailOtp 无邮箱时跳过 email 属性，但仍绑定匿名 ID', () async {
      final user = User(
        id: 'user-1',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-03T00:00:00.000Z',
      );
      final response = AuthResponse(session: null, user: user);

      when(
        () => repository.verifyEmailOtp(
          email: 'user@example.com',
          token: '123456',
        ),
      ).thenAnswer((_) async => response);
      when(() => analytics.setUserId('user-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({'supabase_user_id': 'user-1'}),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container
          .read(authControllerProvider)
          .verifyEmailOtp(email: 'user@example.com', token: '123456');

      verify(() => analytics.setUserId('user-1')).called(1);
      verify(
        () => analytics.registerSuperProperties({'supabase_user_id': 'user-1'}),
      ).called(1);
      verify(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).called(1);
      verifyNever(() => analytics.setUserProperty('email', any()));
    });

    test('signInWithApple 通过统一仓库登录并同步 analytics 身份属性', () async {
      final user = User(
        id: 'apple-user-1',
        email: 'apple@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-04T00:00:00.000Z',
      );
      final response = AuthResponse(session: null, user: user);

      when(
        () => repository.signInWithApple(),
      ).thenAnswer((_) async => response);
      when(() => analytics.setUserId('apple-user-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({
          'supabase_user_id': 'apple-user-1',
        }),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('email', 'apple@example.com'),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container.read(authControllerProvider).signInWithApple();

      verify(() => repository.signInWithApple()).called(1);
      verify(() => analytics.setUserId('apple-user-1')).called(1);
      verify(
        () => analytics.registerSuperProperties({
          'supabase_user_id': 'apple-user-1',
        }),
      ).called(1);
      verify(
        () => analytics.setUserProperty('email', 'apple@example.com'),
      ).called(1);
      verify(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).called(1);
    });

    test('signInWithApple 无邮箱时跳过 email 属性，但仍绑定匿名 ID', () async {
      final user = User(
        id: 'apple-user-1',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-04T00:00:00.000Z',
      );
      final response = AuthResponse(session: null, user: user);

      when(
        () => repository.signInWithApple(),
      ).thenAnswer((_) async => response);
      when(() => analytics.setUserId('apple-user-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({
          'supabase_user_id': 'apple-user-1',
        }),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container.read(authControllerProvider).signInWithApple();

      verify(() => repository.signInWithApple()).called(1);
      verify(() => analytics.setUserId('apple-user-1')).called(1);
      verify(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).called(1);
      verifyNever(() => analytics.setUserProperty('email', any()));
    });

    test('signInWithGoogle 通过统一仓库登录并同步 analytics 身份属性', () async {
      final user = User(
        id: 'google-user-1',
        email: 'google@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-04T00:00:00.000Z',
      );
      final response = AuthResponse(session: null, user: user);

      when(
        () => repository.signInWithGoogle(),
      ).thenAnswer((_) async => response);
      when(() => analytics.setUserId('google-user-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({
          'supabase_user_id': 'google-user-1',
        }),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('email', 'google@example.com'),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container.read(authControllerProvider).signInWithGoogle();

      verify(() => repository.signInWithGoogle()).called(1);
      verify(() => analytics.setUserId('google-user-1')).called(1);
      verify(
        () => analytics.registerSuperProperties({
          'supabase_user_id': 'google-user-1',
        }),
      ).called(1);
      verify(
        () => analytics.setUserProperty('email', 'google@example.com'),
      ).called(1);
      verify(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).called(1);
    });

    test('signInWithPassword 通过统一仓库登录并同步 analytics 身份属性', () async {
      final user = User(
        id: 'reviewer-1',
        email: 'reviewer@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-10T00:00:00.000Z',
      );
      final response = AuthResponse(session: null, user: user);

      when(
        () => repository.signInWithPassword(
          email: 'reviewer@example.com',
          password: 'secret123',
        ),
      ).thenAnswer((_) async => response);
      when(() => analytics.setUserId('reviewer-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({
          'supabase_user_id': 'reviewer-1',
        }),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('email', 'reviewer@example.com'),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container
          .read(authControllerProvider)
          .signInWithPassword(
            email: 'reviewer@example.com',
            password: 'secret123',
          );

      verify(
        () => repository.signInWithPassword(
          email: 'reviewer@example.com',
          password: 'secret123',
        ),
      ).called(1);
      verify(() => analytics.setUserId('reviewer-1')).called(1);
      verify(
        () => analytics.setUserProperty('email', 'reviewer@example.com'),
      ).called(1);
    });

    test('signOut 通过统一仓库退出并清理 analytics userId', () async {
      when(() => repository.signOut()).thenAnswer((_) async {});
      when(() => analytics.setUserId(null)).thenAnswer((_) async {});

      await container.read(authControllerProvider).signOut();

      verify(() => repository.signOut()).called(1);
      verify(() => analytics.setUserId(null)).called(1);
    });
  });

  group('SupabaseAuthRepository Google 登录', () {
    late _MockGoTrueClient auth;
    late User user;

    setUp(() {
      auth = _MockGoTrueClient();
      user = User(
        id: 'google-user-1',
        email: 'google@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-04T00:00:00.000Z',
      );
    });

    test('用 Google id token 和 access token 交换 Supabase session', () async {
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        googleCredentialsProvider: _FakeGoogleCredentialsProvider(
          const GoogleSignInCredentials(
            idToken: 'google-id-token',
            accessToken: 'google-access-token',
          ),
        ),
      );

      when(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          accessToken: any(named: 'accessToken'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: null, user: user));

      final response = await repository.signInWithGoogle();

      expect(response.user?.id, 'google-user-1');
      verify(
        () => auth.signInWithIdToken(
          provider: OAuthProvider.google,
          idToken: 'google-id-token',
          accessToken: 'google-access-token',
        ),
      ).called(1);
    });

    test('凭证获取失败时不调用 Supabase', () async {
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        googleCredentialsProvider: _ThrowingGoogleCredentialsProvider(),
      );

      expect(repository.signInWithGoogle(), throwsA(isA<AuthException>()));
      verifyNever(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          accessToken: any(named: 'accessToken'),
        ),
      );
    });
  });

  group('SupabaseAuthRepository 密码登录', () {
    late _MockGoTrueClient auth;
    late User user;

    setUp(() {
      auth = _MockGoTrueClient();
      user = User(
        id: 'reviewer-1',
        email: 'reviewer@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-10T00:00:00.000Z',
      );
    });

    test('透传邮箱密码到 GoTrueClient.signInWithPassword', () async {
      final repository = SupabaseAuthRepository(auth, signInFlows: Future.value(_nativeFlows));

      when(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: null, user: user));

      final response = await repository.signInWithPassword(
        email: 'reviewer@example.com',
        password: 'secret123',
      );

      expect(response.user?.id, 'reviewer-1');
      verify(
        () => auth.signInWithPassword(
          email: 'reviewer@example.com',
          password: 'secret123',
        ),
      ).called(1);
    });

    test('凭据错误时向上抛出 AuthException', () async {
      final repository = SupabaseAuthRepository(auth, signInFlows: Future.value(_nativeFlows));

      when(
        () => auth.signInWithPassword(
          email: any(named: 'email'),
          password: any(named: 'password'),
        ),
      ).thenThrow(const AuthException('Invalid login credentials'));

      expect(
        repository.signInWithPassword(
          email: 'reviewer@example.com',
          password: 'wrong',
        ),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('SupabaseAuthRepository Apple 登录', () {
    late _MockGoTrueClient auth;
    late User user;

    setUp(() {
      auth = _MockGoTrueClient();
      user = User(
        id: 'apple-user-1',
        email: 'apple@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-04T00:00:00.000Z',
      );
    });

    AuthorizationCredentialAppleID appleCredential({
      String? identityToken = 'apple-id-token',
      String? givenName = ' Ada ',
      String? familyName = ' Lovelace ',
      String? email = ' apple@example.com ',
    }) {
      return AuthorizationCredentialAppleID(
        userIdentifier: 'apple-user-id',
        givenName: givenName,
        familyName: familyName,
        authorizationCode: 'authorization-code',
        email: email,
        identityToken: identityToken,
        state: null,
      );
    }

    test('将 hashed nonce 传给 Apple，并用 raw nonce 交换 Supabase session', () async {
      final appleProvider = _FakeAppleCredentialsProvider(appleCredential());
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        appleCredentialsProvider: appleProvider,
      );

      when(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          nonce: any(named: 'nonce'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: null, user: user));
      when(
        () => auth.updateUser(any()),
      ).thenAnswer((_) async => UserResponse.fromJson(user.toJson()));

      final response = await repository.signInWithApple();

      expect(response.user?.id, 'apple-user-1');
      final rawNonce =
          verify(
                () => auth.signInWithIdToken(
                  provider: OAuthProvider.apple,
                  idToken: 'apple-id-token',
                  nonce: captureAny(named: 'nonce'),
                ),
              ).captured.single
              as String;
      expect(rawNonce, hasLength(32));
      expect(appleProvider.receivedNonce, isNot(rawNonce));
      expect(appleProvider.receivedNonce, matches(RegExp(r'^[0-9a-f]{64}$')));
    });

    test('首次返回姓名和邮箱时一并写入 user metadata', () async {
      final appleProvider = _FakeAppleCredentialsProvider(appleCredential());
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        appleCredentialsProvider: appleProvider,
      );

      when(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          nonce: any(named: 'nonce'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: null, user: user));
      when(
        () => auth.updateUser(any()),
      ).thenAnswer((_) async => UserResponse.fromJson(user.toJson()));

      await repository.signInWithApple();

      final attributes =
          verify(() => auth.updateUser(captureAny())).captured.single
              as UserAttributes;
      expect(attributes.data, {
        'full_name': 'Ada Lovelace',
        'given_name': 'Ada',
        'family_name': 'Lovelace',
        'apple_email': 'apple@example.com',
      });
      expect(attributes.email, isNull);
    });

    test('凭证只返回邮箱时仍写入 apple_email', () async {
      final appleProvider = _FakeAppleCredentialsProvider(
        appleCredential(givenName: null, familyName: null),
      );
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        appleCredentialsProvider: appleProvider,
      );

      when(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          nonce: any(named: 'nonce'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: null, user: user));
      when(
        () => auth.updateUser(any()),
      ).thenAnswer((_) async => UserResponse.fromJson(user.toJson()));

      await repository.signInWithApple();

      final attributes =
          verify(() => auth.updateUser(captureAny())).captured.single
              as UserAttributes;
      expect(attributes.data, {'apple_email': 'apple@example.com'});
    });

    test('凭证无姓名无邮箱时不调用 updateUser', () async {
      final appleProvider = _FakeAppleCredentialsProvider(
        appleCredential(givenName: null, familyName: null, email: null),
      );
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        appleCredentialsProvider: appleProvider,
      );

      when(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          nonce: any(named: 'nonce'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: null, user: user));

      final response = await repository.signInWithApple();

      expect(response.user?.id, 'apple-user-1');
      verifyNever(() => auth.updateUser(any()));
    });

    test('缺少 identity token 时抛认证异常且不调用 Supabase', () async {
      final appleProvider = _FakeAppleCredentialsProvider(
        appleCredential(identityToken: null),
      );
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        appleCredentialsProvider: appleProvider,
      );

      expect(repository.signInWithApple(), throwsA(isA<AuthException>()));
      verifyNever(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          nonce: any(named: 'nonce'),
        ),
      );
      verifyNever(() => auth.updateUser(any()));
    });

    test('metadata 更新失败不撤销已建立 session', () async {
      final appleProvider = _FakeAppleCredentialsProvider(appleCredential());
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_nativeFlows),
        appleCredentialsProvider: appleProvider,
      );

      when(
        () => auth.signInWithIdToken(
          provider: any(named: 'provider'),
          idToken: any(named: 'idToken'),
          nonce: any(named: 'nonce'),
        ),
      ).thenAnswer((_) async => AuthResponse(session: null, user: user));
      when(
        () => auth.updateUser(any()),
      ).thenThrow(const AuthException('metadata update failed'));

      final response = await repository.signInWithApple();

      expect(response.user?.id, 'apple-user-1');
      verify(() => auth.updateUser(any())).called(1);
    });
  });

  group('SupabaseAuthRepository 浏览器 OAuth 登录', () {
    late _MockGoTrueClient auth;
    final callback = Uri.parse('echo-loop://auth-callback?code=auth-code');

    setUp(() {
      auth = _MockGoTrueClient();
      when(
        () => auth.getOAuthSignInUrl(
          provider: any(named: 'provider'),
          redirectTo: any(named: 'redirectTo'),
          queryParams: any(named: 'queryParams'),
        ),
      ).thenAnswer(
        (invocation) async => OAuthResponse(
          provider: invocation.namedArguments[#provider] as OAuthProvider,
          url: 'https://auth.example.com/authorize',
        ),
      );
      when(() => auth.getSessionFromUrl(any())).thenAnswer(
        (_) async => AuthSessionUrlResponse(
          session: _sessionFor('oauth-user'),
          redirectType: null,
        ),
      );
    });

    test('Apple 与 Google 都用回调地址换取会话，不调用原生 SDK', () async {
      final browser = _FakeOAuthBrowser(() => callback);
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(_browserFlows),
        oauthBrowser: browser,
        googleCredentialsProvider: _ThrowingGoogleCredentialsProvider(),
      );

      expect((await repository.signInWithApple()).user?.id, 'oauth-user');
      expect((await repository.signInWithGoogle()).user?.id, 'oauth-user');

      expect(browser.openedUri, Uri.parse('https://auth.example.com/authorize'));
      expect(
        browser.receivedRedirectUri,
        Uri.parse('echo-loop://auth-callback'),
      );
      verify(
        () => auth.getOAuthSignInUrl(
          provider: OAuthProvider.apple,
          redirectTo: 'echo-loop://auth-callback',
          queryParams: null,
        ),
      ).called(1);
      verify(
        () => auth.getOAuthSignInUrl(
          provider: OAuthProvider.google,
          redirectTo: 'echo-loop://auth-callback',
          queryParams: {'prompt': 'select_account'},
        ),
      ).called(1);
      verify(() => auth.getSessionFromUrl(callback)).called(2);
    });

    test('关闭浏览器或授权页点取消都视为取消，不换取会话', () async {
      for (final onAuthorize in <Uri Function()>[
        () => throw const OAuthCanceledException(),
        () => Uri.parse('echo-loop://auth-callback?error=access_denied'),
      ]) {
        final repository = SupabaseAuthRepository(
          auth,
          signInFlows: Future.value(_browserFlows),
          oauthBrowser: _FakeOAuthBrowser(onAuthorize),
        );

        await expectLater(
          repository.signInWithGoogle(),
          throwsA(isA<OAuthCanceledException>()),
        );
      }
      verifyNever(() => auth.getSessionFromUrl(any()));
    });

    test('当前构建不提供的登录方式抛认证异常', () async {
      final repository = SupabaseAuthRepository(
        auth,
        signInFlows: Future.value(
          const ThirdPartySignInFlows(
            apple: ThirdPartySignInFlow.unavailable,
            google: ThirdPartySignInFlow.unavailable,
          ),
        ),
      );

      await expectLater(
        repository.signInWithApple(),
        throwsA(isA<AuthException>()),
      );
      await expectLater(
        repository.signInWithGoogle(),
        throwsA(isA<AuthException>()),
      );
    });
  });

  group('AuthAnalyticsSync', () {
    late _MockAnalyticsService analytics;
    late ProviderContainer container;

    setUp(() {
      analytics = _MockAnalyticsService();
      when(() => analytics.setUserId(any())).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties(any()),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty(any(), any()),
      ).thenAnswer((_) async {});
      when(
        () => analytics.unregisterSuperProperty(any()),
      ).thenAnswer((_) async {});
      container = ProviderContainer(
        overrides: dedupeOverrides([
          analyticsServiceProvider.overrideWithValue(analytics),
          userIdProvider.overrideWithValue(Future<String>.value('anon-123')),
        ]),
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('syncSignedInUser 同步真实 ID、邮箱和匿名 ID', () async {
      final user = User(
        id: 'user-1',
        email: 'user@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-03T00:00:00.000Z',
      );

      when(() => analytics.setUserId('user-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({'supabase_user_id': 'user-1'}),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('email', 'user@example.com'),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container.read(authAnalyticsSyncProvider).syncSignedInUser(user);

      verify(() => analytics.setUserId('user-1')).called(1);
      verify(
        () => analytics.registerSuperProperties({'supabase_user_id': 'user-1'}),
      ).called(1);
      verify(
        () => analytics.setUserProperty('email', 'user@example.com'),
      ).called(1);
      verify(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).called(1);
    });

    test('syncSessionChange 首次恢复已登录 session 也会同步身份', () async {
      final user = User(
        id: 'user-1',
        email: 'user@example.com',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-03T00:00:00.000Z',
      );
      final session = Session(
        accessToken: 'access',
        refreshToken: 'refresh',
        tokenType: 'bearer',
        user: user,
      );

      when(() => analytics.setUserId('user-1')).thenAnswer((_) async {});
      when(
        () => analytics.registerSuperProperties({'supabase_user_id': 'user-1'}),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('email', 'user@example.com'),
      ).thenAnswer((_) async {});
      when(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).thenAnswer((_) async {});

      await container
          .read(authAnalyticsSyncProvider)
          .syncSessionChange(previous: null, current: session);

      verify(() => analytics.setUserId('user-1')).called(1);
      verify(
        () => analytics.setUserProperty('email', 'user@example.com'),
      ).called(1);
      verify(
        () => analytics.setUserProperty('app_anonymous_id', 'anon-123'),
      ).called(1);
    });

    test('syncSessionChange 仅在已登录 -> 已登出时 reset analytics', () async {
      final user = User(
        id: 'user-1',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        createdAt: '2026-06-03T00:00:00.000Z',
      );
      final session = Session(
        accessToken: 'access',
        refreshToken: 'refresh',
        tokenType: 'bearer',
        user: user,
      );

      when(() => analytics.setUserId(null)).thenAnswer((_) async {});
      when(
        () => analytics.unregisterSuperProperty('supabase_user_id'),
      ).thenAnswer((_) async {});

      await container
          .read(authAnalyticsSyncProvider)
          .syncSessionChange(previous: session, current: null);

      verify(
        () => analytics.unregisterSuperProperty('supabase_user_id'),
      ).called(1);
      verify(() => analytics.setUserId(null)).called(1);
    });

    test('syncSessionChange 匿名启动时不 reset analytics', () async {
      await container
          .read(authAnalyticsSyncProvider)
          .syncSessionChange(previous: null, current: null);

      verifyNever(() => analytics.setUserId(null));
    });
  });
}

ProviderContainer _unconfiguredSupabaseContainer() {
  return ProviderContainer(
    overrides: dedupeOverrides([
      supabaseAuthConfiguredProvider.overrideWith((ref) async => false),
    ]),
  );
}

/// 读取 session 的首值 future。
///
/// Riverpod 3：无监听者的 StreamProvider 会被暂停、不再投递事件，裸 `read(.future)`
/// 会永远挂起。先挂一个监听，保证 provider 保持活跃直到首值落定。
Future<Session?> _sessionFuture(ProviderContainer container) {
  container.listen(supabaseSessionProvider, (_, __) {});
  return container.read(supabaseSessionProvider.future);
}
