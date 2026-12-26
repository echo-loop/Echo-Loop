import 'dart:async';

import 'package:echo_loop/features/auth/oauth_browser.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/auth/screens/login_screen.dart';
import 'package:echo_loop/features/auth/third_party_sign_in_flow.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/toast_helpers.dart';

class _MockAuthRepository extends Mock implements AuthRepository {}

void main() {
  final authorizationUri = Uri.parse('https://auth.example.com/authorize');
  final redirectUri = Uri.parse('echo-loop://auth-callback');
  final callback = Uri.parse('echo-loop://auth-callback/?code=auth-code');
  late StreamController<Uri> links;

  setUp(() => links = StreamController<Uri>.broadcast(sync: true));
  tearDown(() => links.close());

  group('DeepLinkOAuthBrowser', () {
    test('忽略支付回跳，只接收登录回调，完成后不再监听', () async {
      final opened = <Uri>[];
      final browser = DeepLinkOAuthBrowser(
        uriStream: links.stream,
        launcher: (uri) async {
          opened.add(uri);
          return true;
        },
      );
      final result = browser.authorize(
        authorizationUri,
        redirectUri: redirectUri,
      );
      links.add(Uri.parse('echo-loop://paddle-success'));
      links.add(callback);

      expect(await result, callback);
      expect(opened, [authorizationUri]);
      expect(links.hasListener, isFalse);
    });

    test('取消后可重新发起；重新发起会放弃上一次等待', () async {
      final browser = DeepLinkOAuthBrowser(
        uriStream: links.stream,
        launcher: (_) async => true,
      );
      Future<Uri> authorize() =>
          browser.authorize(authorizationUri, redirectUri: redirectUri);

      final canceled = expectLater(
        authorize(),
        throwsA(isA<OAuthCanceledException>()),
      );
      browser.cancel();
      await canceled;

      final replaced = expectLater(
        authorize(),
        throwsA(isA<OAuthCanceledException>()),
      );
      final latest = authorize();
      await replaced;
      links.add(callback);
      expect(await latest, callback);
    });

    test('浏览器打不开时立即失败并停止监听', () async {
      final browser = DeepLinkOAuthBrowser(
        uriStream: links.stream,
        launcher: (_) async => false,
      );
      await expectLater(
        browser.authorize(authorizationUri, redirectUri: redirectUri),
        throwsA(isA<PlatformException>()),
      );
      expect(links.hasListener, isFalse);
    });
  });

  testWidgets('等待外部浏览器时可取消，取消后恢复全部登录方式', (tester) async {
    final browser = DeepLinkOAuthBrowser(
      uriStream: links.stream,
      launcher: (_) async => true,
    );
    final repository = _MockAuthRepository();
    when(repository.signInWithGoogle).thenAnswer((_) async {
      await browser.authorize(authorizationUri, redirectUri: redirectUri);
      return AuthResponse();
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: dedupeOverrides([
          analyticsOverride(),
          authRepositoryProvider.overrideWithValue(repository),
          oauthBrowserProvider.overrideWithValue(browser),
          thirdPartySignInFlowsProvider.overrideWith(
            (_) async => const ThirdPartySignInFlows(
              apple: ThirdPartySignInFlow.browser,
              google: ThirdPartySignInFlow.browser,
            ),
          ),
        ]),
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.light(),
          home: const LoginScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('使用 Apple 继续'), findsOneWidget);
    expect(find.text('请在浏览器中完成登录'), findsNothing);

    await tester.tap(find.text('使用 Google 继续'));
    await tester.pump();
    expect(find.text('请在浏览器中完成登录'), findsOneWidget);

    await tester.ensureVisible(find.text('取消'));
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('请在浏览器中完成登录'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(appToastFinder, findsNothing);
  });
}
