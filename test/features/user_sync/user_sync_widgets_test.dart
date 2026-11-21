import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/features/user_sync/widgets/user_sync_banner.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

class _Service extends Mock implements UserSyncService {}

void main() {
  setUpAll(() {
    registerFallbackValue(InitialSyncStrategy.merge);
  });
  for (final history in [false, true]) {
    testWidgets(history ? '三种策略展示数量并明确提示本地移除' : '新账号只显示同步范围说明，确认前不上传', (
      tester,
    ) async {
      final service = _Service();
      when(() => service.activeUserId).thenReturn('user-a');
      when(
        () => service.chooseInitialStrategy(
          any(),
          expectedUserId: any(named: 'expectedUserId'),
        ),
      ).thenAnswer((_) async {});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userSyncServiceProvider.overrideWithValue(service),
            userSyncStateProvider.overrideWithValue(
              AsyncData(
                UserSyncState(
                  phase: SyncPhase.idle,
                  awaitingChoice: true,
                  hasCloudHistory: history,
                  localCount: 2,
                  cloudCount: history ? 1 : 0,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const Scaffold(body: UserSyncBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, '选择同步方式'));
      await tester.pumpAndSettle();
      expect(find.textContaining('当前只同步订阅关系'), findsOneWidget);
      expect(find.text('本机 2 个 · 云端 ${history ? 1 : 0} 个'), findsOneWidget);
      verifyNever(
        () => service.chooseInitialStrategy(
          any(),
          expectedUserId: any(named: 'expectedUserId'),
        ),
      );
      if (history) {
        expect(find.text('合并两端'), findsOneWidget);
        expect(find.text('以本机为准'), findsOneWidget);
        await tester.tap(find.text('以云端为准'));
        await tester.pumpAndSettle();
        expect(find.textContaining('学习记录尚未上云'), findsOneWidget);
      } else {
        expect(find.text('以云端为准'), findsNothing);
      }
      await tester.tap(find.text('开始同步'));
      await tester.pumpAndSettle();
      verify(
        () => service.chooseInitialStrategy(
          history ? InitialSyncStrategy.cloud : InitialSyncStrategy.merge,
          expectedUserId: 'user-a',
        ),
      ).called(1);
    });
  }
  testWidgets('失败提示指明合集和原因，确认知晓后清除', (tester) async {
    final service = _Service();
    when(() => service.dismissFailures()).thenAnswer((_) async {});
    Future<void> pumpBanner(List<UserSyncFailure> failures) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userSyncServiceProvider.overrideWithValue(service),
            userSyncStateProvider.overrideWithValue(
              AsyncData(
                UserSyncState(
                  userId: 'user-a',
                  phase: SyncPhase.idle,
                  failures: failures,
                ),
              ),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: const Scaffold(body: UserSyncBanner()),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const unavailable = UserSyncFailure(
      collectionId: '11111111-1111-4111-8111-111111111111',
      collectionName: '经典短篇',
      reason: UserSyncFailureReason.unavailable,
    );
    await pumpBanner(const [unavailable]);
    expect(find.text('「经典短篇」已下架，已保留在本机，不会同步到其它设备'), findsOneWidget);
    expect(find.text('重试'), findsNothing);
    await tester.tap(find.text('知道了'));
    verify(() => service.dismissFailures()).called(1);

    await pumpBanner(const [
      UserSyncFailure(
        collectionId: '22222222-2222-4222-8222-222222222222',
        collectionName: null,
        reason: UserSyncFailureReason.conflict,
      ),
      unavailable,
    ]);
    expect(find.text('2 个合集的修改未能同步，包括「已移除的合集」'), findsOneWidget);
  });

  testWidgets('首次选择等待登录路由退出，返回主壳后自动提示', (tester) async {
    final service = _Service();
    when(() => service.activeUserId).thenReturn('user-a');
    final visible = ValueNotifier(false);
    addTearDown(visible.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          userSyncServiceProvider.overrideWithValue(service),
          userSyncStateProvider.overrideWithValue(
            const AsyncData(
              UserSyncState(
                userId: 'user-a',
                phase: SyncPhase.idle,
                awaitingChoice: true,
              ),
            ),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: visible,
              builder: (_, enabled, _) =>
                  UserSyncPromptListener(enabled: enabled),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    visible.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
  });
}
