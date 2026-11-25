import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/screens/library_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/test_app.dart';

class _Service extends Mock implements UserSyncService {}

/// 两次点击间隔短于双击判定时长，模拟用户双击标题。
Future<void> doubleTapTitle(WidgetTester tester) async {
  await tester.tap(find.text('My Library'));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tap(find.text('My Library'));
}

void main() {
  group('资源库标题双击触发同步', () {
    Future<_Service> pumpLibrary(
      WidgetTester tester,
      UserSyncState state,
    ) async {
      final service = _Service();
      when(() => service.requestSync(reason: any(named: 'reason')))
          .thenAnswer((_) async {});
      await tester.pumpWidget(
        createTestScreen(
          const LibraryScreen(),
          overrides: [
            userSyncServiceProvider.overrideWithValue(service),
            userSyncStateProvider.overrideWithValue(AsyncData(state)),
          ],
        ),
      );
      // 同步中的旋转图标会持续排帧，不能 pumpAndSettle。
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      return service;
    }

    testWidgets('同步启用时双击标题触发手动同步', (tester) async {
      final service = await pumpLibrary(
        tester,
        const UserSyncState(userId: 'user-a', phase: SyncPhase.idle),
      );
      await doubleTapTitle(tester);
      await tester.pumpAndSettle();
      verify(() => service.requestSync(reason: any(named: 'reason'))).called(1);
    });

    testWidgets('同步未启用时双击标题不做任何事', (tester) async {
      final service = await pumpLibrary(
        tester,
        const UserSyncState(userId: 'user-a', phase: SyncPhase.stopped),
      );
      await doubleTapTitle(tester);
      await tester.pumpAndSettle();
      verifyNever(() => service.requestSync(reason: any(named: 'reason')));
    });

    testWidgets('同步进行中标题旁显示旋转图标，空闲时不显示', (tester) async {
      await pumpLibrary(
        tester,
        const UserSyncState(userId: 'user-a', phase: SyncPhase.syncing),
      );
      final spinner = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(RotationTransition),
      );
      expect(spinner, findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('空闲时标题旁没有旋转图标', (tester) async {
      await pumpLibrary(
        tester,
        const UserSyncState(userId: 'user-a', phase: SyncPhase.idle),
      );
      final spinner = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(RotationTransition),
      );
      expect(spinner, findsNothing);
    });
  });
}
