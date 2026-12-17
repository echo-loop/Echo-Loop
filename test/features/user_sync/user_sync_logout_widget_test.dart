import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/auth/screens/account_screen.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _SyncService extends Mock implements UserSyncService {}

class _AuthController extends Mock implements AuthController {}

void main() {
  setUpAll(() {
    registerFallbackValue(() async {});
  });

  late _SyncService service;
  late _AuthController auth;

  Future<void> settle(WidgetTester tester) async {
    // 确认期间按钮保持加载动画，只推进路由动画，不等待所有动画停止。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<void> pumpAccount(WidgetTester tester, {required int pending}) async {
    service = _SyncService();
    auth = _AuthController();
    when(() => service.activeUserId).thenReturn('user-a');
    when(
      () => service.unsyncedCountBeforeSignOut(),
    ).thenAnswer((_) async => pending);
    when(() => auth.signOut()).thenAnswer((_) async {});
    final session = Session(
      accessToken: 'test-token',
      tokenType: 'bearer',
      user: User(
        id: 'user-a',
        appMetadata: const {},
        userMetadata: const {},
        aud: 'authenticated',
        email: 'user@example.test',
        createdAt: '2026-01-01T00:00:00Z',
      ),
    );
    final router = GoRouter(
      initialLocation: AppRoutes.account,
      routes: [
        GoRoute(
          path: AppRoutes.account,
          builder: (_, _) => const AccountScreen(),
        ),
        GoRoute(
          path: AppRoutes.settings,
          builder: (_, _) => const Scaffold(body: Text('Settings')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          supabaseSessionProvider.overrideWithValue(AsyncData(session)),
          userSyncServiceProvider.overrideWithValue(service),
          authControllerProvider.overrideWithValue(auth),
        ],
        child: MaterialApp.router(
          locale: const Locale('zh'),
          routerConfig: router,
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
        ),
      ),
    );
    await settle(tester);
  }

  void stubSignOut({Object? syncFailure}) {
    when(
      () => service.signOut(
        syncFirst: any(named: 'syncFirst'),
        expectedUserId: any(named: 'expectedUserId'),
        signOut: any(named: 'signOut'),
      ),
    ).thenAnswer((invocation) async {
      final syncFirst = invocation.namedArguments[#syncFirst] as bool;
      if (syncFirst && syncFailure != null) throw syncFailure;
      final callback = invocation.namedArguments[#signOut];
      if (callback is! Future<void> Function()) throw StateError('退出回调类型无效');
      await callback();
    });
  }

  testWidgets('没有未同步修改时直接退出，不弹窗', (tester) async {
    await pumpAccount(tester, pending: 0);
    stubSignOut();
    await tester.tap(find.text('退出登录'));
    await settle(tester);
    expect(find.text('同步并退出'), findsNothing);
    expect(find.text('Settings'), findsOneWidget);
    verify(
      () => service.signOut(
        syncFirst: false,
        expectedUserId: 'user-a',
        signOut: any(named: 'signOut'),
      ),
    ).called(1);
    verify(() => auth.signOut()).called(1);
  });

  testWidgets('有未同步修改时提示同步并退出、直接退出或取消', (tester) async {
    await pumpAccount(tester, pending: 2);
    stubSignOut();
    await tester.tap(find.text('退出登录'));
    await settle(tester);
    expect(find.text('部分学习数据尚未同步至云端。建议同步完成后再退出登录。'), findsOneWidget);
    expect(find.text('同步并退出'), findsOneWidget);
    expect(find.text('直接退出'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await settle(tester);
    verifyNever(() => auth.signOut());

    await tester.tap(find.text('退出登录'));
    await settle(tester);
    await tester.tap(find.text('直接退出'));
    await settle(tester);
    expect(find.text('Settings'), findsOneWidget);
    verify(
      () => service.signOut(
        syncFirst: false,
        expectedUserId: 'user-a',
        signOut: any(named: 'signOut'),
      ),
    ).called(1);
  });

  testWidgets('同步并退出失败时保留账号页并提示', (tester) async {
    await pumpAccount(tester, pending: 1);
    stubSignOut(syncFailure: StateError('模拟同步失败'));
    await tester.tap(find.text('退出登录'));
    await settle(tester);
    await tester.tap(find.text('同步并退出'));
    await settle(tester);
    expect(find.byType(AccountScreen), findsOneWidget);
    verifyNever(() => auth.signOut());
    final toast = find.text('同步未完成，请检查网络后重试');
    for (var i = 0; i < 40 && toast.evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(toast, findsOneWidget);
    // 等待提示自动消失，清理 toast 定时器。
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
