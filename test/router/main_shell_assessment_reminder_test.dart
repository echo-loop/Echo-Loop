import 'dart:async';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/daily_goal_check_in/providers/daily_check_in_share_provider.dart';
import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/new_user_guide_provider.dart';
import 'package:echo_loop/providers/startup_bootstrap_provider.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:echo_loop/router/main_shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_providers.dart';

class _PendingStartupController extends LocalStartupController {
  @override
  Future<StartupReport> build() => Completer<StartupReport>().future;
}

void main() {
  late AppDatabase database;
  late SharedPreferences preferences;
  late GoRouter router;
  late ProviderContainer container;

  setUp(() async {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    router = GoRouter(
      navigatorKey: rootNavigatorKey,
      observers: [rootRouteObserver],
      initialLocation: '/study',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => MainShell(navigationShell: shell),
          branches: [
            for (final path in [
              '/collections',
              '/study',
              '/favorites',
              '/settings',
            ])
              StatefulShellBranch(
                routes: [
                  GoRoute(
                    path: path,
                    builder: (_, _) => Scaffold(body: Text(path)),
                  ),
                ],
              ),
          ],
        ),
        GoRoute(
          path: '/practice',
          parentNavigatorKey: rootNavigatorKey,
          builder: (_, _) => const Scaffold(body: Text('练习页')),
        ),
      ],
    );
  });

  tearDown(() async {
    router.dispose();
    await database.close();
  });

  /// 主导航壳有周期任务，不能等待全部定时器结束。
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// 应用回到前台时会刷新学习页并检查提醒；[arrange] 在此之前执行。
  Future<void> pumpShell(
    WidgetTester tester, {
    bool isEnabled = true,
    FutureOr<void> Function()? arrange,
  }) async {
    container = ProviderContainer(
      overrides: dedupeOverrides([
        dailyShareUserIdProvider.overrideWithValue(null),
        appDatabaseProvider.overrideWithValue(database),
        localStartupProvider.overrideWith(_PendingStartupController.new),
        sharedPreferencesProvider.overrideWithValue(preferences),
        analyticsOverride(),
        remoteFeatureEnabledProvider.overrideWith(
          (_, feature) => feature == RemoteFeature.levelAssessment && isEnabled,
        ),
      ]),
    );
    addTearDown(container.dispose);
    await container.read(englishLevelProvider.notifier).onAccountChanged(null);
    await arrange?.call();
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          locale: const Locale('zh'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          routerConfig: router,
        ),
      ),
    );
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle(tester);
  }

  /// 从覆盖在首页之上的页面返回，会刷新学习页并检查提醒。
  Future<void> returnToHome(WidgetTester tester) async {
    unawaited(router.push<void>('/practice'));
    await tester.pumpAndSettle();
    router.pop();
    await settle(tester);
  }

  Future<void> disposeShell(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(minutes: 1));
  }

  final reminder = find.text('测测你的英语听力水平');

  testWidgets('在学习首页提醒没有水平的用户，稍后不再立即弹出', (tester) async {
    await pumpShell(tester);
    expect(reminder, findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    await returnToHome(tester);
    expect(reminder, findsNothing);
    await disposeShell(tester);
  });

  testWidgets('已有水平时不提醒', (tester) async {
    await pumpShell(
      tester,
      arrange: () => container
          .read(englishLevelProvider.notifier)
          .setManually(EnglishLevel.b1),
    );
    await returnToHome(tester);
    expect(reminder, findsNothing);
    await disposeShell(tester);
  });

  testWidgets('功能关闭时不提醒', (tester) async {
    await pumpShell(tester, isEnabled: false);
    await returnToHome(tester);
    expect(reminder, findsNothing);
    await disposeShell(tester);
  });

  testWidgets('新手引导进行中不提醒，引导结束后再提醒', (tester) async {
    late GuideController guide;
    await pumpShell(
      tester,
      arrange: () async {
        guide = container.read(guideControllerProvider.notifier);
        await guide.startFlow(GuideFlowIds.studyStatsStreak);
      },
    );
    expect(reminder, findsNothing);
    await guide.completeActiveFlow();
    await tester.pumpAndSettle();
    expect(reminder, findsOneWidget);
    await tester.tap(find.text('稍后'));
    await tester.pumpAndSettle();
    await disposeShell(tester);
  });
}
