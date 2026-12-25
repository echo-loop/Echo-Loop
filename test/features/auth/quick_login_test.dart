import 'dart:async';

import 'package:echo_loop/features/auth/auth_display_provider.dart';
import 'package:echo_loop/features/auth/screens/email_sign_in_screen.dart';
import 'package:echo_loop/features/auth/screens/login_screen.dart';
import 'package:echo_loop/features/local_account/data/last_account_store.dart';
import 'package:echo_loop/features/local_account/domain/last_signed_in_account.dart';
import 'package:echo_loop/features/local_account/providers/local_account_providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/profile/widgets/user_avatar.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_providers.dart';

void main() {
  late ProviderContainer container;
  late int appleSignIns;
  late int resets;
  late GoRouter router;

  Future<void> pumpLogin(
    WidgetTester tester, {
    LastSignedInAccount? lastAccount,
    Object? resetFailure,
  }) async {
    appleSignIns = 0;
    resets = 0;
    SharedPreferences.setMockInitialValues({
      if (lastAccount != null)
        lastSignedInAccountPreferenceKey: lastAccount.encode(),
    });
    final preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: dedupeOverrides([
        sharedPreferencesProvider.overrideWithValue(preferences),
        analyticsOverride(),
      ]),
    );
    addTearDown(container.dispose);
    router = GoRouter(
      initialLocation: AppRoutes.settings,
      routes: [
        GoRoute(
          path: AppRoutes.login,
          builder: (_, _) => LoginScreen(
            onAppleSignIn: () async => appleSignIns++,
            isAppleSignInSupportedOverride: true,
            isGoogleSignInSupportedOverride: false,
            resetData: (_) async {
              resets++;
              if (resetFailure != null) throw resetFailure;
            },
          ),
        ),
        GoRoute(
          path: AppRoutes.emailSignIn,
          builder: (_, state) => EmailSignInScreen(
            initialEmail: state.extra is String ? state.extra! as String : '',
            onSendOtp: (_) async {},
          ),
        ),
        GoRoute(
          path: AppRoutes.settings,
          builder: (_, _) => const Scaffold(body: Text('Settings')),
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
    unawaited(router.push(AppRoutes.login));
    await tester.pumpAndSettle();
  }

  testWidgets('没有上次登录账号时显示全部登录方式', (tester) async {
    await pumpLogin(tester);
    expect(find.text('欢迎回来'), findsNothing);
    expect(find.text('继续登录'), findsNothing);
  });

  testWidgets('显示上次登录账号，邮箱账号继续登录时预填邮箱', (tester) async {
    await pumpLogin(
      tester,
      lastAccount: const LastSignedInAccount(
        userId: 'user-a',
        email: 'thomas@gmail.com',
        method: AuthDisplayProvider.email,
        avatarUrl: 'https://example.test/avatar.jpg',
      ),
    );
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(find.text('th***@gmail.com'), findsOneWidget);
    expect(find.text('thomas@gmail.com'), findsNothing);
    expect(find.text('上次登录的账号'), findsOneWidget);
    expect(
      tester.widget<UserAvatar>(find.byType(UserAvatar)).avatarUrl,
      'https://example.test/avatar.jpg',
    );

    await tester.tap(find.widgetWithText(FilledButton, '继续登录'));
    await tester.pumpAndSettle();
    expect(find.byType(EmailSignInScreen), findsOneWidget);
    expect(
      tester
          .widget<EmailSignInScreen>(find.byType(EmailSignInScreen))
          .initialEmail,
      'thomas@gmail.com',
    );
  });

  testWidgets('Apple 账号继续登录直接发起 Apple 登录', (tester) async {
    await pumpLogin(
      tester,
      lastAccount: const LastSignedInAccount(
        userId: 'user-a',
        method: AuthDisplayProvider.apple,
      ),
    );
    expect(find.text('Apple 账号'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, '继续登录'));
    await tester.pumpAndSettle();
    expect(appleSignIns, 1);
  });

  const emailAccount = LastSignedInAccount(
    userId: 'user-a',
    email: 'thomas@gmail.com',
    method: AuthDisplayProvider.email,
  );

  testWidgets('使用其他账号登录：取消不清空，确认后立即清空并进入全新登录页', (tester) async {
    await pumpLogin(tester, lastAccount: emailAccount);
    await tester.tap(find.widgetWithText(TextButton, '使用其他账号登录'));
    await tester.pumpAndSettle();
    expect(find.textContaining('清空本机所有学习数据'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(resets, 0);
    expect(container.read(localAccountProvider).owner, emailAccount);

    await tester.tap(find.widgetWithText(TextButton, '使用其他账号登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空并继续'));
    await tester.pumpAndSettle();
    expect(resets, 1);
    expect(container.read(localAccountProvider).owner, isNull);
    expect(find.text('正在清空本机数据…'), findsNothing);
    expect(find.byType(LoginScreen), findsOneWidget);
    expect(find.text('欢迎回来'), findsNothing);
    // 之前打开的页面仍显示旧数据，必须从导航栈移除。
    expect(router.canPop(), isFalse);
  });

  testWidgets('登录前清空失败时提示并留在快捷登录，归属账号不变', (tester) async {
    await pumpLogin(
      tester,
      lastAccount: emailAccount,
      resetFailure: StateError('模拟删除失败'),
    );
    await tester.tap(find.widgetWithText(TextButton, '使用其他账号登录'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清空并继续'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('清空本机数据失败，请重试'), findsOneWidget);
    expect(find.text('正在清空本机数据…'), findsNothing);
    expect(find.text('欢迎回来'), findsOneWidget);
    expect(container.read(localAccountProvider).owner, emailAccount);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
  });
}
