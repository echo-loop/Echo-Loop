/// 第三方登录集成测试：真实登录页、真实 Supabase Auth 客户端与 PKCE 流程，
/// 本机模拟授权服务，仅替换需要人工操作的系统授权窗口。不访问真实后端。
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:echo_loop/config/client_distribution.dart';
import 'package:echo_loop/features/auth/apple_sign_in_credentials.dart';
import 'package:echo_loop/features/auth/google_sign_in_credentials.dart';
import 'package:echo_loop/features/auth/oauth_browser.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/auth/screens/login_screen.dart';
import 'package:echo_loop/features/auth/supabase_startup_gate.dart';
import 'package:echo_loop/features/auth/third_party_sign_in_flow.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/startup_bootstrap_provider.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:echo_loop/services/user_id_service.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../test/helpers/mock_providers.dart';
import 'helpers/test_main_setup.dart';

const _appleLabel = '使用 Apple 继续';
const _googleLabel = '使用 Google 继续';
const _emailLabel = '使用邮箱验证码继续';

/// 模拟授权服务：校验 PKCE，并记录每次换取会话的授权类型。
class _FakeAuthServer {
  _FakeAuthServer._(this._server) {
    _server.listen(_respond);
  }

  static Future<_FakeAuthServer> start() async {
    return _FakeAuthServer._(
      await HttpServer.bind(InternetAddress.loopbackIPv4, 0),
    );
  }

  final HttpServer _server;
  final List<Uri> authorizeRequests = [];
  final List<String> grantTypes = [];

  /// 为 true 时模拟用户在授权页面点击取消。
  bool denyAuthorization = false;

  String get url => 'http://127.0.0.1:${_server.port}';

  Future<void> close() => _server.close(force: true);

  Future<void> _respond(HttpRequest request) async {
    final response = request.response;
    final query = request.uri.queryParameters;
    if (request.uri.path == '/authorize') {
      authorizeRequests.add(request.uri);
      final callback = Uri.parse(query['redirect_to']!).replace(
        queryParameters: denyAuthorization
            ? {'error': 'access_denied', 'error_description': 'denied'}
            : {'code': 'auth-code'},
      );
      response
        ..statusCode = HttpStatus.found
        ..headers.set(HttpHeaders.locationHeader, callback.toString());
      await response.close();
      return;
    }

    final body =
        jsonDecode(await utf8.decodeStream(request)) as Map<String, Object?>;
    final grantType = query['grant_type']!;
    grantTypes.add(grantType);
    response.headers.contentType = ContentType.json;
    if (grantType == 'pkce' && !_isVerifierValid(body)) {
      response
        ..statusCode = HttpStatus.badRequest
        ..write(jsonEncode({'code': 'bad_code_verifier', 'msg': 'invalid'}));
    } else {
      response.write(jsonEncode(_session));
    }
    await response.close();
  }

  bool _isVerifierValid(Map<String, Object?> body) {
    final digest = sha256.convert(
      ascii.encode(body['code_verifier']! as String),
    );
    final challenge = base64Url.encode(digest.bytes).replaceAll('=', '');
    return body['auth_code'] == 'auth-code' &&
        challenge == authorizeRequests.last.queryParameters['code_challenge'];
  }

  static final _session = {
    'access_token': 'access-token',
    'refresh_token': 'refresh-token',
    'token_type': 'bearer',
    'expires_in': 3600,
    'user': {
      'id': 'user-1',
      'aud': 'authenticated',
      'email': 'user@example.com',
      'app_metadata': <String, Object?>{},
      'user_metadata': <String, Object?>{},
      'created_at': '2026-12-21T00:00:00.000Z',
    },
  };
}

/// 访问授权地址并返回重定向结果，等价于用户在浏览器中完成授权。
class _RedirectingBrowser implements OAuthBrowser {
  bool isClosedByUser = false;
  int openCount = 0;

  @override
  bool get needsManualCancel => false;

  @override
  void cancel() {}

  @override
  Future<Uri> authorize(
    Uri authorizationUri, {
    required Uri redirectUri,
  }) async {
    openCount++;
    if (isClosedByUser) throw const OAuthCanceledException();
    final client = HttpClient();
    try {
      final request = await client.getUrl(authorizationUri);
      request.followRedirects = false;
      final response = await request.close();
      await response.drain<void>();
      final callback = Uri.parse(
        response.headers.value(HttpHeaders.locationHeader)!,
      );
      expect(callback.scheme, redirectUri.scheme);
      expect(callback.host, redirectUri.host);
      return callback;
    } finally {
      client.close();
    }
  }
}

class _FakeAppleCredentials implements AppleSignInCredentialsProvider {
  @override
  Future<AuthorizationCredentialAppleID> getCredential({
    required String nonce,
  }) async {
    return const AuthorizationCredentialAppleID(
      userIdentifier: 'apple-user',
      givenName: null,
      familyName: null,
      authorizationCode: 'code',
      email: null,
      identityToken: 'apple-id-token',
      state: null,
    );
  }
}

class _FakeGoogleCredentials implements GoogleSignInCredentialsProvider {
  @override
  Future<GoogleSignInCredentials> getCredentials() async {
    return const GoogleSignInCredentials(
      idToken: 'google-id-token',
      accessToken: 'google-access-token',
    );
  }
}

class _MemoryAsyncStorage extends GotrueAsyncStorage {
  final Map<String, String> _values = {};

  @override
  Future<String?> getItem({required String key}) async => _values[key];

  @override
  Future<void> removeItem({required String key}) async => _values.remove(key);

  @override
  Future<void> setItem({required String key, required String value}) async {
    _values[key] = value;
  }
}

void main() {
  setupIntegrationTestBinding();
  registerCommonSetUpAll();

  late _FakeAuthServer server;
  late _RedirectingBrowser browser;
  late ProviderContainer container;

  setUp(() async {
    server = await _FakeAuthServer.start();
    browser = _RedirectingBrowser();
  });

  tearDown(() => server.close());

  Future<void> pumpLogin(
    WidgetTester tester,
    TargetPlatform platform,
    ClientDistribution distribution, {
    bool hasNativeSignIn = true,
  }) async {
    SharedPreferences.setMockInitialValues({});
    final preferences = await SharedPreferences.getInstance();
    // 本机是 macOS，用参数模拟设备是否具备原生登录能力（Play services 等）。
    final flows = thirdPartySignInFlowsFor(
      platform,
      distribution,
      isNativeAppleSignInAvailable: hasNativeSignIn,
      isGooglePlayServicesAvailable: hasNativeSignIn,
    );
    final auth = GoTrueClient(
      url: server.url,
      autoRefreshToken: false,
      asyncStorage: _MemoryAsyncStorage(),
    );
    addTearDown(auth.dispose);
    container = ProviderContainer(
      overrides: dedupeOverrides([
        sharedPreferencesProvider.overrideWithValue(preferences),
        analyticsOverride(),
        userIdProvider.overrideWithValue(Future.value('anonymous-id')),
        supabaseAuthConfiguredProvider.overrideWith((ref) async => true),
        thirdPartyStartupProvider.overrideWith(
          (ref) async => const ThirdPartyStartupReport(
            issues: [],
            isSupabaseReady: true,
            isRevenueCatReady: false,
          ),
        ),
        supabaseAuthClientProvider.overrideWithValue(auth),
        thirdPartySignInFlowsProvider.overrideWith((ref) async => flows),
        authRepositoryProvider.overrideWithValue(
          SupabaseAuthRepository(
            auth,
            signInFlows: Future.value(flows),
            oauthBrowser: browser,
            appleCredentialsProvider: _FakeAppleCredentials(),
            googleCredentialsProvider: _FakeGoogleCredentials(),
          ),
        ),
      ]),
    );
    addTearDown(container.dispose);
    final session = container.listen(supabaseSessionProvider, (_, _) {});
    addTearDown(session.close);

    final router = GoRouter(
      initialLocation: AppRoutes.login,
      routes: [
        GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginScreen()),
        GoRoute(
          path: AppRoutes.settings,
          builder: (_, _) => const Scaffold(body: Text('登录完成')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.light(),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// 点击登录方式并等待真实网络往返完成。
  Future<void> tapAndWait(
    WidgetTester tester,
    String label,
    bool Function() isDone,
  ) async {
    await tester.tap(find.text(label));
    final deadline = DateTime.now().add(const Duration(seconds: 10));
    while (!isDone() && DateTime.now().isBefore(deadline)) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.pumpAndSettle();
  }

  Future<void> expectSignsIn(WidgetTester tester, String label) async {
    await tapAndWait(
      tester,
      label,
      () => find.text('登录完成').evaluate().isNotEmpty,
    );
    expect(find.text('登录完成'), findsOneWidget);
    expect(container.read(isAuthenticatedProvider), isTrue);
  }

  final builds =
      <
        ({
          String name,
          TargetPlatform platform,
          ClientDistribution distribution,
          bool hasNativeSignIn,
          String? appleGrant,
          String? googleGrant,
        })
      >[
        (
          name: 'macOS 直装包',
          platform: TargetPlatform.macOS,
          distribution: ClientDistribution.direct,
          hasNativeSignIn: true,
          appleGrant: 'pkce',
          googleGrant: 'pkce',
        ),
        (
          name: 'iOS App Store 包',
          platform: TargetPlatform.iOS,
          distribution: ClientDistribution.appStore,
          hasNativeSignIn: true,
          appleGrant: 'id_token',
          googleGrant: 'pkce',
        ),
        (
          name: 'macOS App Store 包',
          platform: TargetPlatform.macOS,
          distribution: ClientDistribution.appStore,
          hasNativeSignIn: true,
          appleGrant: 'id_token',
          googleGrant: 'pkce',
        ),
        (
          name: 'Android 直装包',
          platform: TargetPlatform.android,
          distribution: ClientDistribution.direct,
          hasNativeSignIn: true,
          appleGrant: 'pkce',
          googleGrant: 'id_token',
        ),
        (
          name: 'Android Play 包',
          platform: TargetPlatform.android,
          distribution: ClientDistribution.play,
          hasNativeSignIn: true,
          appleGrant: null,
          googleGrant: 'id_token',
        ),
        (
          name: 'Android 直装包（无 Play services）',
          platform: TargetPlatform.android,
          distribution: ClientDistribution.direct,
          hasNativeSignIn: false,
          appleGrant: 'pkce',
          googleGrant: 'pkce',
        ),
        (
          name: 'Android Play 包（无 Play services）',
          platform: TargetPlatform.android,
          distribution: ClientDistribution.play,
          hasNativeSignIn: false,
          appleGrant: null,
          googleGrant: null,
        ),
      ];

  for (final build in builds) {
    for (final (label, grant, provider) in [
      (_appleLabel, build.appleGrant, 'apple'),
      (_googleLabel, build.googleGrant, 'google'),
    ]) {
      if (grant == null) {
        testWidgets('${build.name}不提供 $provider 登录', (tester) async {
          await pumpLogin(
            tester,
            build.platform,
            build.distribution,
            hasNativeSignIn: build.hasNativeSignIn,
          );
          expect(find.text(label), findsNothing);
          expect(find.text(_emailLabel), findsOneWidget);
        });
        continue;
      }
      testWidgets('${build.name}使用 $provider 登录（$grant）', (tester) async {
        await pumpLogin(
          tester,
          build.platform,
          build.distribution,
          hasNativeSignIn: build.hasNativeSignIn,
        );
        expect(find.text(_emailLabel), findsOneWidget);

        await expectSignsIn(tester, label);

        expect(server.grantTypes, [grant]);
        final usesBrowser = grant == 'pkce';
        expect(browser.openCount, usesBrowser ? 1 : 0);
        if (usesBrowser) {
          final query = server.authorizeRequests.single.queryParameters;
          expect(query['provider'], provider);
          expect(query['redirect_to'], 'echo-loop://auth-callback');
        }
      });
    }
  }

  testWidgets('取消授权后留在登录页且不报错，可再次登录', (tester) async {
    await pumpLogin(tester, TargetPlatform.macOS, ClientDistribution.direct);

    browser.isClosedByUser = true;
    await tapAndWait(tester, _googleLabel, () => browser.openCount == 1);
    expect(find.byKey(appToastKey), findsNothing);
    expect(container.read(isAuthenticatedProvider), isFalse);

    browser.isClosedByUser = false;
    server.denyAuthorization = true;
    await tapAndWait(
      tester,
      _appleLabel,
      () => server.authorizeRequests.isNotEmpty,
    );
    expect(find.byKey(appToastKey), findsNothing);
    expect(server.grantTypes, isEmpty);

    server.denyAuthorization = false;
    await expectSignsIn(tester, _googleLabel);
  });

  testWidgets('浏览器授权插件已在本机平台注册', (tester) async {
    const channel = MethodChannel('flutter_web_auth_2');
    // 原生端未注册时会抛 MissingPluginException。
    await channel.invokeMethod<void>('cleanUpDanglingCalls');
  });
}
