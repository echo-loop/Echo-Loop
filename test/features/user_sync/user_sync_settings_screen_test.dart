import 'dart:async';

import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/domain/user_sync_settings.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_settings_providers.dart';
import 'package:echo_loop/features/user_sync/screens/user_sync_settings_screen.dart';
import 'package:echo_loop/features/user_sync/widgets/user_sync_prompts.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:flutter/material.dart';
import 'package:mocktail/mocktail.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/mock_providers.dart';

class _SyncService extends Mock implements UserSyncService {}

final _session = Session(
  accessToken: 'token',
  tokenType: 'bearer',
  user: User(
    id: 'user-a',
    appMetadata: const {},
    userMetadata: const {},
    aud: 'authenticated',
    createdAt: '2026-01-01T00:00:00Z',
  ),
);

void main() {
  late ProviderContainer container;

  Future<void> pumpScreen(
    WidgetTester tester, {
    bool signedIn = true,
    bool member = true,
    UserSyncSettings? stored,
    UserSyncState syncState = const UserSyncState(),
    Stream<UserSyncState>? updates,
    UserSyncService? service,
    Widget home = const UserSyncSettingsScreen(),
  }) async {
    SharedPreferences.setMockInitialValues({
      if (stored != null) userSyncSettingsPreferenceKey: stored.encode(),
    });
    final preferences = await SharedPreferences.getInstance();
    container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        supabaseSessionProvider.overrideWithValue(
          AsyncData(signedIn ? _session : null),
        ),
        subscriptionEntitlementOverride(pro: member),
        remoteFeatureEnabledProvider(RemoteFeature.userSync)
            .overrideWithValue(true),
        if (service != null) userSyncServiceProvider.overrideWithValue(service),
        userSyncStateProvider.overrideWith(
          (ref) => updates ?? Stream.value(syncState),
        ),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: home,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  SwitchListTile switchOf(WidgetTester tester, String title) =>
      tester.widget<SwitchListTile>(find.widgetWithText(SwitchListTile, title));

  testWidgets('默认关闭；免费用户点击开启提示会员功能，设置不变', (tester) async {
    await pumpScreen(tester, member: false);
    expect(switchOf(tester, '开启多端同步').value, isFalse);
    expect(find.text('会员功能，开通后可在多台设备间同步'), findsOneWidget);
    // 未运行时同步内容不可修改，也不显示同步状态。
    expect(switchOf(tester, '收藏').onChanged, isNull);
    expect(find.text('同步状态'), findsNothing);

    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    expect(find.text('多端同步是会员功能'), findsOneWidget);
    expect(find.text('了解会员'), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(container.read(userSyncSettingsProvider).isEnabled, isFalse);
  });

  testWidgets('未登录时点击开启提示登录', (tester) async {
    await pumpScreen(tester, signedIn: false);
    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    expect(find.text('登录后开启同步'), findsOneWidget);
    expect(container.read(userSyncSettingsProvider).isEnabled, isFalse);
  });

  testWidgets('会员开启同步后可按类别关闭，设置持久化', (tester) async {
    await pumpScreen(tester);
    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    expect(container.read(userSyncSettingsProvider).isEnabled, isTrue);
    expect(container.read(userSyncRunEnabledProvider), isTrue);
    expect(find.text('同步状态'), findsOneWidget);
    expect(find.text('尚未同步'), findsOneWidget);

    expect(find.text('共享合集、播客和网盘合集'), findsOneWidget);
    await tester.tap(find.text('订阅的合集'));
    await tester.pumpAndSettle();
    final settings = container.read(userSyncSettingsProvider);
    expect(settings.categories, isNot(contains(UserSyncCategory.collections)));
    final stored = UserSyncSettings.decode(
      container
          .read(sharedPreferencesProvider)
          .getString(userSyncSettingsPreferenceKey)!,
    );
    expect(stored, settings);
  });

  testWidgets('开启后立即返回，云端检查完成时在上一级提示一次', (tester) async {
    final updates = StreamController<UserSyncState>();
    addTearDown(updates.close);
    final service = _SyncService();
    when(() => service.activeUserId).thenReturn('user-a');
    when(() => service.deferInitialChoice(expectedUserId: 'user-a'))
        .thenAnswer((_) async {});
    await pumpScreen(
      tester,
      service: service,
      updates: updates.stream,
      home: Builder(
        builder: (context) => Scaffold(
          body: UserSyncPromptListener(
            enabled: ModalRoute.isCurrentOf(context) == true,
          ),
        ),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const UserSyncSettingsScreen()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    const pending = UserSyncState(
      userId: 'user-a',
      phase: SyncPhase.idle,
      awaitingChoice: true,
      hasCloudHistory: true,
    );
    updates.add(pending);
    await tester.pumpAndSettle();
    expect(find.byType(UserSyncSettingsScreen), findsNothing);
    expect(find.text('以本机为准'), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    verify(() => service.deferInitialChoice(expectedUserId: 'user-a'))
        .called(1);

    // 已提示过，再次进出设置页不补弹。
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const UserSyncSettingsScreen()),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('开启后首次检查失败，重试成功时仍提示首次选择', (tester) async {
    final updates = StreamController<UserSyncState>();
    addTearDown(updates.close);
    final service = _SyncService();
    when(() => service.activeUserId).thenReturn('user-a');
    await pumpScreen(tester, service: service, updates: updates.stream);
    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    updates.add(
      const UserSyncState(userId: 'user-a', phase: SyncPhase.offline),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    updates.add(
      const UserSyncState(
        userId: 'user-a',
        phase: SyncPhase.idle,
        awaitingChoice: true,
        hasCloudHistory: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('以本机为准'), findsOneWidget);
  });

  testWidgets('开启后关闭同步，不再提示首次选择', (tester) async {
    final updates = StreamController<UserSyncState>();
    addTearDown(updates.close);
    await pumpScreen(tester, updates: updates.stream);
    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    updates.add(
      const UserSyncState(
        userId: 'user-a',
        phase: SyncPhase.idle,
        awaitingChoice: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('主动开启后在当前页等待首次选择，后续同步不重复提示', (tester) async {
    final updates = StreamController<UserSyncState>();
    addTearDown(updates.close);
    final service = _SyncService();
    when(() => service.activeUserId).thenReturn('user-a');
    when(() => service.deferInitialChoice(expectedUserId: 'user-a'))
        .thenAnswer((_) async {});
    await pumpScreen(tester, service: service, updates: updates.stream);
    await tester.tap(find.text('开启多端同步'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    const pending = UserSyncState(
      userId: 'user-a',
      phase: SyncPhase.idle,
      awaitingChoice: true,
      hasCloudHistory: true,
    );
    updates.add(pending);
    await tester.pumpAndSettle();
    expect(find.text('以本机为准'), findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    updates.add(
      const UserSyncState(userId: 'user-a', phase: SyncPhase.syncing),
    );
    updates.add(pending);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('启动同步'), findsOneWidget);
  });

  testWidgets('待选择首次同步方式时显示尚未同步，同一行只提供启动同步', (tester) async {
    await pumpScreen(
      tester,
      stored: const UserSyncSettings(isEnabled: true),
      syncState: UserSyncState(
        userId: 'user-a',
        phase: SyncPhase.idle,
        awaitingChoice: true,
        // 待选择期间只读检查云端也会刷新成功时间，不能据此显示「上次同步」。
        lastSuccess: DateTime.utc(2026, 12, 18, 15, 7),
      ),
    );
    expect(find.text('尚未同步'), findsOneWidget);
    expect(find.textContaining('上次同步'), findsNothing);
    expect(find.text('立即同步'), findsNothing);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, '尚未同步'),
        matching: find.text('启动同步'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('会员到期时同步暂停并提示，保留用户的开启选择', (tester) async {
    await pumpScreen(
      tester,
      member: false,
      stored: const UserSyncSettings(isEnabled: true),
    );
    expect(switchOf(tester, '开启多端同步').value, isFalse);
    expect(find.text('会员已到期，同步已暂停。续费后自动恢复。'), findsOneWidget);
    expect(container.read(userSyncRunEnabledProvider), isFalse);
    expect(container.read(userSyncSettingsProvider).isEnabled, isTrue);
  });
}
