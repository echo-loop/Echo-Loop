import 'dart:async';

import 'package:echo_loop/analytics/analytics_channel.dart';
import 'package:echo_loop/analytics/analytics_providers.dart';
import 'package:echo_loop/analytics/analytics_service.dart';
import 'package:echo_loop/analytics/consent_manager.dart';
import 'package:echo_loop/analytics/models/event_names.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/subscription/models/cancellation_survey.dart';
import 'package:echo_loop/features/subscription/models/entitlement.dart';
import 'package:echo_loop/features/subscription/models/entitlement_source.dart';
import 'package:echo_loop/features/subscription/models/subscription_plan.dart';
import 'package:echo_loop/features/subscription/providers/subscription_controller.dart';
import 'package:echo_loop/features/subscription/providers/subscription_identity.dart';
import 'package:echo_loop/features/subscription/state/entitlement_state.dart';
import 'package:echo_loop/features/subscription/widgets/cancellation_survey_dialog.dart';
import 'package:echo_loop/features/subscription/widgets/cancellation_survey_presenter.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _MockChannel extends Mock implements AnalyticsChannel {}

class _TestController extends SubscriptionController {
  _TestController(this._initial);
  final EntitlementState _initial;

  @override
  EntitlementState build() => _initial;

  void emit(EntitlementState next) => state = next;
}

final _now = DateTime.now().toUtc();
final _expiresAt = _now.add(const Duration(days: 30));

EntitlementState _premium({
  bool willRenew = false,
  bool isStale = false,
  PurchaseType? purchaseType = PurchaseType.subscription,
  DateTime? expiresAt,
  bool lifetime = false,
  Duration? subscribedBeforeCancel = const Duration(days: 30),
  Duration? canceledAgo = const Duration(hours: 1),
}) => EntitlementState(
  status: EntitlementStatus.premium,
  isStale: isStale,
  entitlement: Entitlement(
    isPremium: true,
    period: SubscriptionPeriod.yearly,
    purchaseType: purchaseType,
    willRenew: willRenew,
    expiresAt: lifetime ? null : expiresAt ?? _expiresAt,
    source: EntitlementSource.apple,
    subscribedAt: subscribedBeforeCancel == null
        ? null
        : _now.subtract(
            (canceledAgo ?? Duration.zero) + subscribedBeforeCancel,
          ),
    canceledAt: willRenew || canceledAgo == null
        ? null
        : _now.subtract(canceledAgo),
  ),
);

void main() {
  group('entitlementNeedingCancellationSurvey', () {
    final now = _now;

    test('订阅满 7 天且取消不超过 3 天才询问，边界值包含在内', () {
      for (final (subscribed, canceledAgo, expected) in [
        (const Duration(days: 7), const Duration(days: 3), true),
        (const Duration(days: 7), Duration.zero, true),
        (const Duration(days: 6, hours: 23), Duration.zero, false),
        // 购买不久就取消，即使现在距购买已满 7 天也不询问。
        (const Duration(days: 5), const Duration(days: 3), false),
        (const Duration(days: 30), const Duration(days: 3, hours: 1), false),
        (null, Duration.zero, false),
        (const Duration(days: 30), null, false),
      ]) {
        expect(
          entitlementNeedingCancellationSurvey(
                _premium(
                  subscribedBeforeCancel: subscribed,
                  canceledAgo: canceledAgo,
                ),
                now,
              ) !=
              null,
          expected,
          reason: 'subscribed=$subscribed canceledAgo=$canceledAgo',
        );
      }
    });

    test('仅对在线确认、有效且已关闭续费的订阅返回权益', () {
      expect(entitlementNeedingCancellationSurvey(_premium(), now), isNotNull);
      for (final (label, state) in [
        ('续费中', _premium(willRenew: true)),
        ('缓存未确认', _premium(isStale: true)),
        ('一次性购买', _premium(purchaseType: PurchaseType.oneTime)),
        ('购买类型未知', _premium(purchaseType: null)),
        ('永久会员', _premium(lifetime: true)),
        ('已到期', _premium(expiresAt: now.subtract(const Duration(minutes: 1)))),
        ('免费', const EntitlementState.free()),
        ('未知', const EntitlementState.unknown()),
      ]) {
        expect(
          entitlementNeedingCancellationSurvey(state, now),
          isNull,
          reason: label,
        );
      }
    });
  });

  group('CancellationSurveyPresenter', () {
    late SharedPreferences prefs;
    late List<(String, Map<String, Object>?)> events;
    late AnalyticsService analytics;
    late _TestController controller;
    late GoRouter router;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      events = [];
      final channel = _MockChannel();
      when(() => channel.logEvent(any(), any())).thenAnswer((call) async {
        events.add((
          call.positionalArguments[0] as String,
          call.positionalArguments[1] as Map<String, Object>?,
        ));
      });
      analytics = AnalyticsService(
        channel: channel,
        consent: ConsentManager(prefs),
      );
    });

    Future<void> pump(
      WidgetTester tester, {
      required EntitlementState initial,
      String location = AppRoutes.study,
    }) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      controller = _TestController(initial);
      router = GoRouter(
        initialLocation: location,
        routes: [
          for (final path in [
            AppRoutes.study,
            AppRoutes.settings,
            AppRoutes.paywall,
            '/practice',
          ])
            GoRoute(
              path: path,
              builder: (_, _) => Scaffold(body: Text('page $path')),
            ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          key: UniqueKey(),
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            analyticsServiceProvider.overrideWithValue(analytics),
            subscriptionControllerProvider.overrideWith(() => controller),
            subscriptionIdentityProvider.overrideWithValue(
              const SubscriptionIdentity(userId: 'u1', accessToken: 't'),
            ),
          ],
          child: MaterialApp.router(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            routerConfig: router,
            builder: (_, child) =>
                CancellationSurveyPresenter(router: router, child: child!),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final dialog = find.byType(CancellationSurveyDialog);

    testWidgets('续费状态变为关闭后弹出，选择原因提交并上报', (tester) async {
      await pump(tester, initial: _premium(willRenew: true));
      expect(dialog, findsNothing);

      controller.emit(_premium());
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      final submit = find.widgetWithText(FilledButton, 'Submit');
      expect(tester.widget<FilledButton>(submit).onPressed, isNull);

      await tester.tap(find.text("It's too expensive"));
      await tester.enterText(find.byType(TextField), '  monthly please ');
      await tester.pump();
      await tester.tap(submit);
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(events.map((e) => e.$1), [
        Events.cancellationSurveyShown,
        Events.cancellationSurveySubmitted,
      ]);
      expect(events.last.$2, {
        EventParams.source: 'apple',
        EventParams.planPeriod: 'yearly',
        EventParams.daysUntilExpiry: 29,
        EventParams.reason: 'too_expensive',
        EventParams.comment: 'monthly please',
      });
    });

    testWidgets('跳过后同周期重启不再弹，新周期会再次询问', (tester) async {
      await pump(tester, initial: _premium());
      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      expect(events.last.$1, Events.cancellationSurveyDismissed);

      await pump(tester, initial: _premium());
      expect(dialog, findsNothing);

      controller.emit(
        _premium(expiresAt: _expiresAt.add(const Duration(days: 365))),
      );
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
    });

    testWidgets('练习页不弹，回到主页面后弹出', (tester) async {
      await pump(tester, initial: _premium(willRenew: true));
      unawaited(router.push<void>('/practice'));
      await tester.pumpAndSettle();
      controller.emit(_premium());
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);

      router.pop();
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
    });

    testWidgets('会员页可弹；已有其他弹窗时不叠加', (tester) async {
      await pump(tester, initial: _premium(willRenew: true));
      unawaited(router.push<void>(AppRoutes.paywall));
      await tester.pumpAndSettle();
      final navigator = router.routerDelegate.navigatorKey.currentState!;
      unawaited(
        showDialog<void>(
          context: navigator.context,
          builder: (_) => const AlertDialog(title: Text('other')),
        ),
      );
      await tester.pumpAndSettle();
      controller.emit(_premium());
      await tester.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(find.text('other'), findsOneWidget);

      navigator.pop();
      await tester.pumpAndSettle();
      controller.emit(_premium().copyWith(isRefreshing: true));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
    });

    testWidgets('关闭数据采集时不询问', (tester) async {
      await ConsentManager(prefs).revokeConsent();
      await pump(tester, initial: _premium());
      expect(dialog, findsNothing);
    });

    testWidgets('小屏大字号下不溢出', (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await pump(tester, initial: _premium());
      expect(dialog, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
