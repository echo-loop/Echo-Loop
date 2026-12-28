import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/features/user_sync/widgets/user_sync_entry.dart';
import 'package:echo_loop/features/user_sync/widgets/user_sync_prompts.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import 'support/sync_test_tile.dart';

class _Service extends Mock implements UserSyncService {}

void main() {
  setUpAll(() {
    registerFallbackValue(InitialSyncStrategy.merge);
  });
  for (final history in [false, true]) {
    testWidgets(history ? '展示首次同步策略选项' : '新账号只显示同步范围说明，确认前不上传', (tester) async {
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
                ),
              ),
            ),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: ListView(children: [SyncTestTile()])),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ListTile, '同步数据'));
      await tester.pumpAndSettle();
      expect(find.text('开启同步'), findsOneWidget);
      expect(find.textContaining('共享合集、播客和网盘合集的订阅和学习数据可同步'), findsOneWidget);
      expect(find.textContaining('本机订阅'), findsNothing);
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
        expect(find.textContaining('学习统计不上云'), findsNothing);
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
  group('同步入口', () {
    Future<void> pumpEntry(
      WidgetTester tester,
      _Service service,
      UserSyncState state,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            userSyncServiceProvider.overrideWithValue(service),
            userSyncStateProvider.overrideWithValue(AsyncData(state)),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(body: ListView(children: [SyncTestTile()])),
          ),
        ),
      );
      // 旋转动画会持续排帧，不能 pumpAndSettle。
      await tester.pump();
    }

    test('同步未启用时入口不可见', () {
      final container = ProviderContainer(
        overrides: [
          userSyncStateProvider.overrideWithValue(
            const AsyncData(
              UserSyncState(userId: 'user-a', phase: SyncPhase.stopped),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(userSyncAvailableProvider), isFalse);
    });

    testWidgets('空闲时点击入口触发手动同步', (tester) async {
      final service = _Service();
      when(() => service.requestSync(reason: any(named: 'reason')))
          .thenAnswer((_) async {});
      await pumpEntry(
        tester,
        service,
        const UserSyncState(userId: 'user-a', phase: SyncPhase.idle),
      );
      await tester.tap(find.widgetWithText(ListTile, '同步数据'));
      await tester.pumpAndSettle();
      verify(() => service.requestSync(reason: any(named: 'reason'))).called(1);
    });

    testWidgets('同步进行中禁用入口，图标持续旋转', (tester) async {
      await pumpEntry(
        tester,
        _Service(),
        const UserSyncState(userId: 'user-a', phase: SyncPhase.syncing),
      );
      final tile = tester.widget<ListTile>(find.byType(ListTile));
      expect(tile.enabled, isFalse);
      final rotation = tester.widget<RotationTransition>(
        find.descendant(
          of: find.byType(UserSyncSpinningIcon),
          matching: find.byType(RotationTransition),
        ),
      );
      final start = rotation.turns.value;
      await tester.pump(const Duration(milliseconds: 200));
      expect(rotation.turns.value, isNot(start));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('空闲时入口图标保持静止', (tester) async {
      await pumpEntry(
        tester,
        _Service(),
        const UserSyncState(userId: 'user-a', phase: SyncPhase.idle),
      );
      final rotation = tester.widget<RotationTransition>(
        find.descendant(
          of: find.byType(UserSyncSpinningIcon),
          matching: find.byType(RotationTransition),
        ),
      );
      final start = rotation.turns.value;
      await tester.pump(const Duration(milliseconds: 200));
      expect(rotation.turns.value, start);
    });
  });

  testWidgets('首次选择等待登录路由退出，返回主壳后自动提示', (tester) async {
    final service = _Service();
    when(() => service.activeUserId).thenReturn('user-a');
    when(
      () => service.deferInitialChoice(
        expectedUserId: any(named: 'expectedUserId'),
      ),
    ).thenAnswer((_) async {});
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
    // 单纯从设置页返回时，即便仍在等待选择也不弹窗。
    visible.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    visible.value = false;
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byType(UserSyncPromptListener)),
    );
    final prompt = container.read(initialSyncPromptProvider.notifier);
    prompt.request('user-b');
    visible.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    visible.value = false;
    await tester.pumpAndSettle();
    prompt.request('user-a');
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    visible.value = true;
    await tester.pumpAndSettle();
    expect(container.read(initialSyncPromptProvider), isNull);
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('稍后可在设置中继续。'), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    verify(() => service.deferInitialChoice(expectedUserId: 'user-a'))
        .called(1);
  });

  testWidgets('已推迟首次选择后不再自动弹窗', (tester) async {
    final service = _Service();
    when(() => service.activeUserId).thenReturn('user-a');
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
                initialChoiceDeferred: true,
              ),
            ),
          ),
        ],
        child: const MaterialApp(
          home: Scaffold(body: UserSyncPromptListener()),
        ),
      ),
    );
    ProviderScope.containerOf(
      tester.element(find.byType(UserSyncPromptListener)),
    ).read(initialSyncPromptProvider.notifier).request('user-a');
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
