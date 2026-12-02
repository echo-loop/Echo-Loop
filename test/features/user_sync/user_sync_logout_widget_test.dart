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
  for (final discard in [true, false]) {
    testWidgets(discard ? '有待传修改可以取消或明确放弃后退出' : '同步后退出失败时保留账号页', (
      tester,
    ) async {
      Future<void> settlePrompt() async {
        // 确认期间按钮保持加载动画，只推进路由动画，不等待所有动画停止。
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
      }

      final service = _SyncService();
      final auth = _AuthController();
      when(() => service.activeUserId).thenReturn('user-a');
      when(() => service.pendingCount()).thenAnswer((_) async => 2);
      when(() => auth.signOut()).thenAnswer((_) async {});
      when(
        () => service.signOut(
          discardPending: any(named: 'discardPending'),
          expectedUserId: any(named: 'expectedUserId'),
          signOut: any(named: 'signOut'),
        ),
      ).thenAnswer((invocation) async {
        if (!discard) throw StateError('模拟同步失败');
        final callback = invocation.namedArguments[#signOut];
        if (callback is! Future<void> Function()) throw StateError('退出回调类型无效');
        await callback();
      });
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
      await settlePrompt();
      await tester.tap(find.text('退出登录'));
      await settlePrompt();
      expect(find.text('同步后退出'), findsOneWidget);
      expect(find.text('放弃修改并退出'), findsOneWidget);
      expect(
        find.textContaining('学习时长和订阅会在下次登录时从云端重新同步'),
        findsOneWidget,
      );
      await tester.tap(find.text('取消'));
      await settlePrompt();
      verifyNever(() => auth.signOut());
      await tester.tap(find.text('退出登录'));
      await settlePrompt();
      await tester.tap(find.text(discard ? '放弃修改并退出' : '同步后退出'));
      await settlePrompt();
      if (discard) {
        expect(find.text('Settings'), findsOneWidget);
        verify(() => auth.signOut()).called(1);
      } else {
        expect(find.byType(AccountScreen), findsOneWidget);
        verifyNever(() => auth.signOut());
        final toast = find.textContaining('同步失败');
        for (var i = 0; i < 40 && toast.evaluate().isEmpty; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(toast, findsOneWidget);
        // 等待提示自动消失，清理 toast 定时器。
        await tester.pump(const Duration(seconds: 5));
        await tester.pumpAndSettle();
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
