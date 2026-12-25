import 'package:echo_loop/features/auth/auth_display_provider.dart';
import 'package:echo_loop/features/auth/oauth_browser.dart';
import 'package:echo_loop/features/auth/screens/login_screen.dart';
import 'package:echo_loop/features/local_account/data/last_account_store.dart';
import 'package:echo_loop/features/local_account/domain/last_signed_in_account.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_providers.dart';

void main() {
  const desktop = {TargetPlatform.macOS, TargetPlatform.windows};

  Future<void> pumpLogin(
    WidgetTester tester, {
    required bool isChinaUser,
    LastSignedInAccount? lastAccount,
    Future<void> Function()? onGoogleSignIn,
  }) async {
    SharedPreferences.setMockInitialValues({
      if (lastAccount != null)
        lastSignedInAccountPreferenceKey: lastAccount.encode(),
    });
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      ProviderScope(
        overrides: dedupeOverrides([
          analyticsOverride(),
          sharedPreferencesProvider.overrideWithValue(preferences),
          isChinaUserProvider.overrideWithValue(isChinaUser),
        ]),
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          theme: AppTheme.light(),
          home: LoginScreen(
            onGoogleSignIn: onGoogleSignIn,
            isAppleSignInSupportedOverride: true,
            isGoogleSignInSupportedOverride: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    '桌面端中国用户不显示 Google 入口，移动端仍显示',
    (tester) async {
      await pumpLogin(tester, isChinaUser: true);
      expect(
        find.text('使用 Google 继续'),
        desktop.contains(defaultTargetPlatform) ? findsNothing : findsOneWidget,
      );
      expect(find.text('使用 Apple 继续'), findsOneWidget);
      expect(find.text('使用邮箱验证码继续'), findsOneWidget);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );

  testWidgets('桌面端非中国用户显示 Google 入口', (tester) async {
    await pumpLogin(tester, isChinaUser: false);
    expect(find.text('使用 Google 继续'), findsOneWidget);
  }, variant: const TargetPlatformVariant(desktop));

  testWidgets('桌面端中国用户上次用 Google 登录时仍可继续登录', (tester) async {
    var googleSignIns = 0;
    await pumpLogin(
      tester,
      isChinaUser: true,
      lastAccount: const LastSignedInAccount(
        userId: 'user-1',
        email: 'thomas@example.com',
        method: AuthDisplayProvider.google,
      ),
      onGoogleSignIn: () async {
        googleSignIns++;
        // 模拟取消，避免登录成功后离开页面。
        throw const OAuthCanceledException();
      },
    );
    await tester.tap(find.text('继续登录'));
    await tester.pumpAndSettle();
    expect(googleSignIns, 1);
  }, variant: const TargetPlatformVariant(desktop));
}
