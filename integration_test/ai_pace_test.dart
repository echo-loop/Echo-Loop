import 'package:echo_loop/analytics/analytics_providers.dart';
import 'package:echo_loop/analytics/analytics_service.dart';
import 'package:echo_loop/analytics/models/event_names.dart';
import 'package:echo_loop/features/account_usage/ai_pace_presenter.dart';
import 'package:echo_loop/features/account_usage/data/account_usage_api.dart';
import 'package:echo_loop/features/account_usage/domain/account_usage.dart';
import 'package:echo_loop/features/account_usage/providers/account_usage_provider.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/providers/subscription_identity.dart';
import 'package:echo_loop/features/subscription/widgets/ai_quota_exceeded_dialog.dart';
import 'package:echo_loop/features/subscription/utils/ai_quota_copy.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/bookmark_review_settings_provider.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:integration_test/integration_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/helpers/mock_providers.dart';

class _RecordingAnalytics extends Fake implements AnalyticsService {
  final events = <String>[];

  @override
  Future<void> track(String name, [Map<String, Object>? properties]) async {
    events.add(name);
  }
}

class _Usage implements AccountUsageRemoteDataSource {
  int used = 100;
  final reset = DateTime.now().add(const Duration(days: 2));
  @override
  Future<AccountUsage> getUsage() async => AccountUsage(
    plan: 'plus',
    periods: [
      CreditPeriodUsage(type: 'weekly', limit: 700, used: used, resetAt: reset),
    ],
  );
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('付费用户返回首页才提醒，当日只显示一次，停用仍显示恢复时间', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final analytics = _RecordingAnalytics();
    final usage = _Usage();
    DateTime? recovery = usage.reset;
    final router = GoRouter(
      initialLocation: '/study',
      routes: [
        GoRoute(
          path: '/study',
          builder: (_, _) => Scaffold(
            body: Consumer(
              builder: (context, ref, _) => TextButton(
                onPressed: () => showAiQuotaExceededDialog(
                  context: context,
                  ref: ref,
                  rejection: AiQuotaRejection(plan: 'plus', resetAt: recovery),
                ),
                child: const Text('停用'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/practice',
          builder: (_, _) => const Scaffold(body: Text('练习')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          analyticsServiceProvider.overrideWithValue(analytics),
          sharedPreferencesProvider.overrideWithValue(prefs),
          subscriptionEntitlementOverride(),
          subscriptionIdentityProvider.overrideWithValue(
            const SubscriptionIdentity(userId: 'pace'),
          ),
          accountUsageApiProvider.overrideWithValue(usage),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (_, child) => AiPacePresenter(router: router, child: child!),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final title = find.text('按需查看 AI 讲解');
    for (final used in [250, 399, 400, 450]) {
      router.go('/practice');
      await tester.pumpAndSettle();
      usage.used = used;
      expect(title, findsNothing);
      router.go('/study');
      await tester.pumpAndSettle();
      if (used != 400) {
        expect(title, findsNothing);
        continue;
      }
      expect(title, findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(title),
        listen: false,
      );
      for (final label in ['翻译', '解析', '意群']) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      final settings = container.read(learningSettingsProvider);
      expect(settings.autoShowAiExplanation, isTrue);
      expect(settings.autoShowAiTranslation, isFalse);
      expect(settings.autoShowAiAnalysis, isTrue);
      expect(settings.autoShowAiSenseGroups, isTrue);
      expect(
        container.read(bookmarkReviewSettingsProvider).autoShowAiTranslation,
        isTrue,
      );
      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoShowAiExplanation(false);
      await tester.pumpAndSettle();
      for (final tile in tester.widgetList<SwitchListTile>(
        find.byType(SwitchListTile),
      )) {
        expect(tile.onChanged, isNull);
        expect(tile.value, isFalse);
      }
      await tester.tap(find.text('知道了'));
      await tester.pumpAndSettle();
    }
    expect(analytics.events, [Events.aiPaceReminderShown]);
    await tester.tap(find.text('停用'));
    await tester.pumpAndSettle();
    expect(find.text('AI 辅助暂时休息一下'), findsOneWidget);
    expect(analytics.events, [
      Events.aiPaceReminderShown,
      Events.aiPauseReminderShown,
    ]);
    expect(find.text('当前套餐'), findsNothing);
    expect(
      find.text(
        formatAiQuotaReset(
          AppLocalizations.of(tester.element(find.text('恢复时间')))!,
          usage.reset,
        ),
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    recovery = null;
    await tester.tap(find.text('停用'));
    await tester.pumpAndSettle();
    expect(find.text('AI 辅助暂时休息一下'), findsOneWidget);
    expect(analytics.events, [
      Events.aiPaceReminderShown,
      Events.aiPauseReminderShown,
      Events.aiPauseReminderShown,
    ]);
    expect(find.text('恢复时间'), findsNothing);
    expect(find.textContaining('积分'), findsNothing);
    expect(find.text('当前套餐'), findsNothing);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
  });
}
