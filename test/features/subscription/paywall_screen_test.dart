import 'package:echo_loop/config/revenuecat_config.dart';
import 'package:echo_loop/config/paddle_config.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/remote_config/remote_config_providers.dart';
import 'package:echo_loop/features/remote_config/remote_config_service.dart';
import 'package:echo_loop/features/subscription/models/entitlement.dart';
import 'package:echo_loop/features/subscription/models/entitlement_source.dart';
import 'package:echo_loop/features/subscription/models/subscription_plan.dart';
import 'package:echo_loop/features/subscription/providers/subscription_availability.dart';
import 'package:echo_loop/features/subscription/providers/subscription_controller.dart';
import 'package:echo_loop/features/subscription/providers/subscription_identity.dart';
import 'package:echo_loop/features/subscription/providers/subscription_plans_provider.dart';
import 'package:echo_loop/features/subscription/screens/paywall_screen.dart';
import 'package:echo_loop/features/subscription/services/purchase_service.dart';
import 'package:echo_loop/features/subscription/state/entitlement_state.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

import '../../helpers/mock_providers.dart';

/// 固定权益态的 controller 替身（不跑对账 / 监听 / 订阅流）。
class _FixedController extends SubscriptionController {
  _FixedController(this._state);
  final EntitlementState _state;
  @override
  EntitlementState build() => _state;

  @override
  Future<void> refreshIfStale({
    Duration maxAge = const Duration(hours: 24),
  }) async {}
}

/// 记录购买 / 恢复调用次数的替身，用于验证登录门是否拦截了动作。
class _SpyController extends SubscriptionController {
  _SpyController(this._state);
  final EntitlementState _state;
  int purchaseCalls = 0;
  int restoreCalls = 0;
  int refreshCalls = 0;
  int checkoutCalls = 0;
  int portalCalls = 0;
  int refreshIfStaleCalls = 0;
  int managementRefreshCalls = 0;
  String? checkoutPlanId;
  bool? checkoutAllowStoreFallback;
  Object? restoreError;
  Object? checkoutError;
  EntitlementState? stateAfterCheckoutError;
  @override
  EntitlementState build() => _state;
  @override
  Future<void> purchase(String planId) async => purchaseCalls++;
  @override
  Future<void> restore() async {
    restoreCalls++;
    final error = restoreError;
    if (error != null) throw error;
  }

  @override
  Future<void> refresh({bool force = false}) async => refreshCalls++;
  @override
  Future<void> refreshIfStale({
    Duration maxAge = const Duration(hours: 24),
  }) async {
    refreshIfStaleCalls++;
  }

  @override
  Future<Uri> startPaddleCheckout(
    String planId, {
    bool allowStoreFallback = false,
  }) async {
    checkoutCalls++;
    checkoutPlanId = planId;
    checkoutAllowStoreFallback = allowStoreFallback;
    final error = checkoutError;
    if (error != null) {
      final next = stateAfterCheckoutError;
      if (next != null) state = next;
      throw error;
    }
    return Uri.parse(
      'https://sandbox-pay.paddle.io/hsc_test'
      '?transaction_id=txn_1&user_email=user%40example.com',
    );
  }

  @override
  Future<void> refreshAfterManagingSubscription() async =>
      managementRefreshCalls++;

  @override
  Future<Uri> createPaddlePortal() async {
    portalCalls++;
    return Uri.parse('https://customer-portal.paddle.test/session');
  }
}

class _FixedPlansController extends SubscriptionPlansController {
  _FixedPlansController(this._plans);

  final List<SubscriptionPlan> _plans;

  @override
  AsyncValue<List<SubscriptionPlan>> build() => AsyncData(_plans);

  @override
  Future<void> refresh({bool force = false}) async {}
}

class _ErrorPlansController extends SubscriptionPlansController {
  @override
  AsyncValue<List<SubscriptionPlan>> build() =>
      AsyncError(StateError('store plans unavailable'), StackTrace.current);
}

class _FixedPaddlePlansController extends PaddleSubscriptionPlansController {
  _FixedPaddlePlansController(this._plans);

  final List<SubscriptionPlan> _plans;

  @override
  AsyncValue<List<SubscriptionPlan>> build() => AsyncData(_plans);

  @override
  Future<void> refresh({bool force = false}) async {}
}

class _SpyPlansController extends SubscriptionPlansController {
  _SpyPlansController(this._plans);

  final List<SubscriptionPlan> _plans;
  final List<bool> forceCalls = [];

  @override
  AsyncValue<List<SubscriptionPlan>> build() => AsyncData(_plans);

  @override
  Future<void> refresh({bool force = false}) async {
    forceCalls.add(force);
  }
}

class _SpyPaddlePlansController extends PaddleSubscriptionPlansController {
  _SpyPaddlePlansController(this._plans);

  final List<SubscriptionPlan> _plans;
  final List<bool> forceCalls = [];

  @override
  AsyncValue<List<SubscriptionPlan>> build() => AsyncData(_plans);

  @override
  Future<void> refresh({bool force = false}) async {
    forceCalls.add(force);
  }
}

class _ErrorSpyPlansController extends _SpyPlansController {
  _ErrorSpyPlansController() : super(const []);

  @override
  AsyncValue<List<SubscriptionPlan>> build() =>
      AsyncError(StateError('store plans unavailable'), StackTrace.current);
}

/// Paywall 只需要触发 remote config 后台刷新；测试中用假 service 避免依赖 SP。
class _SpyRemoteConfigService implements RemoteConfigService {
  int fetchCalls = 0;

  @override
  DateTime? get lastFetchedAt => DateTime(2026, 7, 23, 14);

  @override
  Future<RemoteConfig> fetchRemote() async {
    fetchCalls++;
    return const RemoteConfig(
      version: RemoteConfig.currentVersion,
      ttlSeconds: RemoteConfig.defaultTtlSeconds,
      context: RemoteConfigContext(countryCode: 'CN'),
      features: RemoteConfigFeatures.defaults,
    );
  }

  @override
  Future<RemoteConfig> fetchRemoteFromBaseUrl(
    String baseUrl, {
    required Duration timeout,
  }) => fetchRemote();

  @override
  Future<RemoteConfig> load() async => fetchRemote();

  @override
  RemoteConfig loadInitialFromCache() => RemoteConfig.defaults;
}

/// 走完约 2 分钟的到账轮询，并等待超时提示出现。
Future<void> _waitForPollingTimeout(WidgetTester tester) async {
  // 按轮询间隔逐步推进：一次跳过全程会让 toast 的自动关闭定时器先于插入触发。
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(seconds: 5));
  }
  await _pumpToastIn(tester);
}

/// toast 经定时器延迟插入，需要推进几帧才可见。
Future<void> _pumpToastIn(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 等 toast 自动关闭，避免定时器残留到用例结束。
Future<void> _dismissToast(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 7));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
}

/// 记录 Web checkout 打开参数的假 url_launcher 平台实现。
class _FakeUrlLauncher extends UrlLauncherPlatform
    with MockPlatformInterfaceMixin {
  final List<String> launched = [];
  final List<LaunchOptions> options = [];
  bool launchReturns = true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> canLaunch(String url) async => true;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    launched.add(url);
    this.options.add(options);
    return launchReturns;
  }

  @override
  // ignore: deprecated_member_use
  Future<bool> launch(
    String url, {
    required bool useSafariVC,
    required bool useWebView,
    required bool enableJavaScript,
    required bool enableDomStorage,
    required bool universalLinksOnly,
    required Map<String, String> headers,
    String? webOnlyWindowName,
  }) async {
    launched.add(url);
    return launchReturns;
  }
}

const _plans = [
  SubscriptionPlan(
    planId: 'monthly',
    title: 'Monthly',
    priceString: r'$4.99',
    period: SubscriptionPeriod.monthly,
  ),
  SubscriptionPlan(
    planId: 'yearly',
    title: 'Yearly',
    priceString: r'$39.99',
    period: SubscriptionPeriod.yearly,
    hasFreeTrial: true,
    trialDays: 7,
  ),
];

const _paddlePlans = [
  SubscriptionPlan(
    planId: 'plus_monthly',
    title: 'Echo Loop Plus Monthly',
    priceString: r'$4.99',
    period: SubscriptionPeriod.monthly,
  ),
  SubscriptionPlan(
    planId: 'plus_yearly',
    title: 'Echo Loop Plus Yearly',
    priceString: r'$49.99',
    period: SubscriptionPeriod.yearly,
    introOffer: SubscriptionIntroOffer(
      priceString: r'$24.99',
      period: SubscriptionOfferPeriod.year,
      periodNumberOfUnits: 1,
      cycles: 1,
      isFreeTrial: false,
      renewalPriceString: r'$49.99',
    ),
  ),
  SubscriptionPlan(
    planId: 'plus_yearly_one_time',
    title: 'Echo Loop Plus One-time Year',
    priceString: r'$44.99',
    period: SubscriptionPeriod.yearly,
    purchaseType: PurchaseType.oneTime,
  ),
];

Widget _harness({
  required EntitlementState state,
  List<SubscriptionPlan> plans = _plans,
  List<SubscriptionPlan> paddlePlans = _paddlePlans,
  bool? authenticated,
  SubscriptionController Function()? controller,
  SubscriptionPlansController Function()? plansController,
  PaddleSubscriptionPlansController Function()? paddlePlansController,
  // 测试宿主（macOS/无 key）默认不支持订阅，这里默认置 true 以覆盖购买页 UI。
  bool available = true,
  // 网页支付渠道（侧载 APK / 桌面）：切换到浏览器结账购买态。
  bool webCheckout = false,
  bool showStoreWebCheckoutFallback = false,
  bool storePlansError = false,
  _SpyRemoteConfigService? remoteConfigService,
  SubscriptionIdentity? identity,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('en'),
}) {
  final remoteService = remoteConfigService ?? _SpyRemoteConfigService();
  return ProviderScope(
    overrides: dedupeOverrides([
      analyticsOverride(),
      remoteConfigServiceProvider.overrideWithValue(remoteService),
      subscriptionAvailabilityProvider.overrideWithValue(available),
      webCheckoutModeProvider.overrideWithValue(webCheckout),
      showStoreWebCheckoutFallbackProvider.overrideWithValue(
        showStoreWebCheckoutFallback,
      ),
      subscriptionControllerProvider.overrideWith(
        controller ?? () => _FixedController(state),
      ),
      subscriptionPlansProvider.overrideWith(
        plansController ??
            () => storePlansError
                ? _ErrorPlansController()
                : _FixedPlansController(plans),
      ),
      paddleSubscriptionPlansProvider.overrideWith(
        paddlePlansController ?? () => _FixedPaddlePlansController(paddlePlans),
      ),
      if (authenticated != null)
        isAuthenticatedProvider.overrideWithValue(authenticated),
      if (identity != null)
        subscriptionIdentityProvider.overrideWithValue(identity),
    ]),
    child: MaterialApp(
      themeMode: themeMode,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: [Locale('en'), Locale('zh')],
      locale: locale,
      home: const PaywallScreen(),
    ),
  );
}

void main() {
  late _FakeUrlLauncher urlLauncher;

  // manageSubscriptionsUrl 依赖 Platform（Linux CI 恒为 null），固定为商店链接使
  // 「管理订阅」按钮的断言不随宿主平台漂移。
  setUp(() {
    urlLauncher = _FakeUrlLauncher();
    UrlLauncherPlatform.instance = urlLauncher;
    debugIsPaddleCheckoutChannelOverride = true;
    debugManageSubscriptionsUrlOverride = () =>
        'https://apps.apple.com/account/subscriptions';
  });
  tearDown(() {
    debugIsPaddleCheckoutChannelOverride = null;
    debugManageSubscriptionsUrlOverride = null;
  });

  test('Hosted Checkout 不追加邮箱 fragment，旧支付链接仍预填邮箱', () {
    final hosted = paddleCheckoutUriWithEmail(
      Uri.parse(
        'https://sandbox-pay.paddle.io/hsc_test'
        '?transaction_id=txn_1',
      ),
      ' user@example.com ',
    );
    expect(hosted.fragment, isEmpty);

    final legacy = paddleCheckoutUriWithEmail(
      Uri.parse(
        'https://sandbox-checkout.paddle.com/checkout/txn_1#source=app',
      ),
      ' user@example.com ',
    );
    expect(legacy.toString(), contains('#source=app&email=user%40example.com'));
  });

  testWidgets('平台未启用订阅：渲染占位页，不展示套餐与购买 CTA', (tester) async {
    await tester.pumpWidget(
      _harness(state: const EntitlementState.free(), available: false),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Subscriptions are not yet available on this platform'),
      findsOneWidget,
    );
    expect(find.text('Monthly'), findsNothing);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.text('Restore Purchases'), findsNothing);
  });

  testWidgets('打开 Paywall 时后台强制刷新 remote config', (tester) async {
    final remoteConfigService = _SpyRemoteConfigService();
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        remoteConfigService: remoteConfigService,
      ),
    );

    await tester.pump();
    await tester.pump();

    expect(remoteConfigService.fetchCalls, 1);
  });

  testWidgets('Direct Paywall 进入时强制刷新 Paddle 价格', (tester) async {
    final storeController = _SpyPlansController(_plans);
    final paddleController = _SpyPaddlePlansController(_paddlePlans);
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plansController: () => storeController,
        paddlePlansController: () => paddleController,
        webCheckout: true,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(paddleController.forceCalls, [true]);
    expect(storeController.forceCalls, isEmpty);
    expect(find.text(r'$24.99'), findsOneWidget);
    expect(find.text(r'$39.99'), findsNothing);
  });

  testWidgets('商店 Paywall 进入时强制刷新原生价格', (tester) async {
    final storeController = _SpyPlansController(_plans);
    final paddleController = _SpyPaddlePlansController(_paddlePlans);
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plansController: () => storeController,
        paddlePlansController: () => paddleController,
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(storeController.forceCalls, [true]);
    expect(paddleController.forceCalls, isEmpty);
    expect(find.text(r'$39.99'), findsOneWidget);
  });

  testWidgets('商店包切换 Web 兜底时强制刷新 Paddle 且不清空当前价格', (tester) async {
    final storeController = _SpyPlansController(_plans);
    final paddleController = _SpyPaddlePlansController(_paddlePlans);
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plansController: () => storeController,
        paddlePlansController: () => paddleController,
        showStoreWebCheckoutFallback: true,
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(r'$39.99'), findsOneWidget);

    await tester.tap(
      find.widgetWithText(
        OutlinedButton,
        'Store payment not working? Use web checkout',
      ),
    );
    await tester.pump();

    expect(paddleController.forceCalls, [true]);
    expect(find.text(r'$24.99'), findsOneWidget);
  });

  testWidgets('价格错误态重试直接刷新原 Controller，不 invalidate Provider', (tester) async {
    final storeController = _ErrorSpyPlansController();
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plansController: () => storeController,
      ),
    );
    await tester.pumpAndSettle();
    expect(storeController.forceCalls, [true]);

    await tester.tap(find.text('Retry'));
    await tester.pump();

    expect(storeController.forceCalls, [true, true]);
  });

  testWidgets('direct 渠道：展示 Paddle 订阅与一次性年付，默认仍选中年订', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plans: _paddlePlans,
        webCheckout: true,
      ),
    );
    await tester.pumpAndSettle();

    // 权益列表仍展示
    expect(find.text('AI Subtitle Generation'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Subscribe'), findsOneWidget);
    expect(find.textContaining('RevenueCat'), findsNothing);
    expect(find.textContaining('Paddle'), findsNothing);
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Yearly'), findsOneWidget);
    expect(find.text('1 year · One-time'), findsOneWidget);
    expect(
      find.text('One payment, 1 year of access, no auto-renewal'),
      findsOneWidget,
    );
    expect(find.text('One-time'), findsOneWidget);
    expect(find.text(r'$24.99'), findsOneWidget);
    expect(find.text('/first yr'), findsOneWidget);
    // direct/Web 渠道同样用用户语义「恢复购买」，底层走后端权益同步。
    expect(find.text('Restore Purchases'), findsOneWidget);
    expect(find.text('Refresh'), findsNothing);
  });

  testWidgets('direct 渠道：一次性年付原样创建 checkout', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    final oneTimePlan = find.text('1 year · One-time');
    await tester.ensureVisible(oneTimePlan);
    await tester.tap(oneTimePlan);
    await tester.pump();
    expect(find.widgetWithText(FilledButton, 'Buy one year'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Buy one year'));
    await tester.pump();

    expect(spy.checkoutPlanId, 'plus_yearly_one_time');
    expect(spy.checkoutAllowStoreFallback, isFalse);
    expect(urlLauncher.launched, [
      'https://sandbox-pay.paddle.io/hsc_test'
          '?transaction_id=txn_1&user_email=user%40example.com',
    ]);
    expect(Uri.parse(urlLauncher.launched.single).fragment, isEmpty);

    await _waitForPollingTimeout(tester);
    await _dismissToast(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('商店 Web 兜底：一次性 planId 不映射成年订阅', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        showStoreWebCheckoutFallback: true,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(
        OutlinedButton,
        'Store payment not working? Use web checkout',
      ),
    );
    await tester.pumpAndSettle();
    final oneTimePlan = find.text('1 year · One-time');
    await tester.ensureVisible(oneTimePlan);
    await tester.tap(oneTimePlan);
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Buy one year'));
    await tester.pump();

    expect(spy.checkoutPlanId, 'plus_yearly_one_time');
    expect(spy.checkoutAllowStoreFallback, isTrue);

    await _waitForPollingTimeout(tester);
    await _dismissToast(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('商店包：切换到 Web 支付后展示 Paddle 套餐并创建 Paddle checkout', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        showStoreWebCheckoutFallback: true,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(
        OutlinedButton,
        'Store payment not working? Use web checkout',
      ),
      findsOneWidget,
    );
    expect(
      find.widgetWithText(FilledButton, 'Start 7-day free trial'),
      findsOneWidget,
    );
    expect(find.text(r'$39.99'), findsOneWidget);
    expect(find.text(r'$24.99'), findsNothing);

    await tester.tap(
      find.widgetWithText(
        OutlinedButton,
        'Store payment not working? Use web checkout',
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Continue with store payment'), findsOneWidget);
    expect(find.textContaining('secure browser'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Subscribe'), findsOneWidget);
    expect(find.text(r'$24.99'), findsOneWidget);
    expect(find.text('/first yr'), findsOneWidget);
    expect(find.text(r'$39.99'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
    await tester.pump();

    expect(spy.checkoutCalls, 1);
    expect(spy.checkoutPlanId, 'plus_yearly');
    expect(spy.checkoutAllowStoreFallback, isTrue);
    expect(urlLauncher.launched, [
      'https://sandbox-pay.paddle.io/hsc_test'
          '?transaction_id=txn_1&user_email=user%40example.com',
    ]);

    await _waitForPollingTimeout(tester);
    await _dismissToast(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('商店包：切换到 Web 支付后可返回商店支付', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        showStoreWebCheckoutFallback: true,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(
        OutlinedButton,
        'Store payment not working? Use web checkout',
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continue with store payment'));
    await tester.pumpAndSettle();

    expect(
      find.widgetWithText(
        OutlinedButton,
        'Store payment not working? Use web checkout',
      ),
      findsOneWidget,
    );
    expect(find.text('Continue with store payment'), findsNothing);
    expect(find.text(r'$39.99'), findsOneWidget);
    expect(find.text(r'$24.99'), findsNothing);
  });

  testWidgets('商店包：远程开关关闭时不展示 Web 支付切换入口', (tester) async {
    await tester.pumpWidget(_harness(state: const EntitlementState.free()));
    await tester.pumpAndSettle();

    expect(
      find.text('Store payment not working? Use web checkout'),
      findsNothing,
    );
    expect(find.text('Continue with store payment'), findsNothing);
  });

  testWidgets('商店套餐为空时仍展示 Web 支付兜底入口', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plans: const [],
        showStoreWebCheckoutFallback: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Store payment not working? Use web checkout'),
      findsOneWidget,
    );

    await tester.tap(find.text('Store payment not working? Use web checkout'));
    await tester.pumpAndSettle();

    expect(find.text('Continue with store payment'), findsOneWidget);
    expect(find.text(r'$24.99'), findsOneWidget);
  });

  testWidgets('商店套餐获取失败时仍展示 Web 支付兜底入口', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        storePlansError: true,
        showStoreWebCheckoutFallback: true,
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Store payment not working? Use web checkout'),
      findsOneWidget,
    );
  });

  testWidgets('direct 渠道：未登录点击订阅不创建 Paddle checkout', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: false,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
    await tester.pumpAndSettle();

    expect(find.text('Sign in to Echo Loop'), findsOneWidget);
    expect(urlLauncher.launched, isEmpty);
    expect(spy.refreshCalls, 0);
    expect(spy.checkoutCalls, 0);
  });

  testWidgets('direct 渠道：创建 Paddle checkout 后进入权益确认等待态', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user 1',
          accessToken: 'token',
        ),
        controller: () => spy,
        themeMode: ThemeMode.dark,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
    await tester.pump();

    expect(spy.checkoutCalls, 1);
    expect(spy.checkoutPlanId, 'plus_yearly');
    expect(urlLauncher.launched, [
      'https://sandbox-pay.paddle.io/hsc_test'
          '?transaction_id=txn_1&user_email=user%40example.com',
    ]);
    expect(
      urlLauncher.options.single.mode,
      PreferredLaunchMode.externalApplication,
    );
    final waitingButton = find.widgetWithText(
      FilledButton,
      'Waiting for payment to be confirmed…',
    );
    expect(waitingButton, findsOneWidget);
    final button = tester.widget<FilledButton>(waitingButton);
    expect(button.onPressed, isNull);
    expect(
      button.style?.backgroundColor?.resolve({WidgetState.disabled}),
      AppTheme.premiumAccent(Brightness.dark),
    );
    final progress = tester.widget<CircularProgressIndicator>(
      find.descendant(
        of: waitingButton,
        matching: find.byType(CircularProgressIndicator),
      ),
    );
    expect(progress.color, AppTheme.onPremiumAccent(Brightness.dark));
    expect(
      find.widgetWithText(OutlinedButton, 'I\'ve completed payment'),
      findsNothing,
    );
    await tester.tap(waitingButton);
    await tester.pump();
    expect(spy.checkoutCalls, 1);
    expect(spy.refreshCalls, 1);
    await tester.pump(const Duration(seconds: 4));
    expect(spy.refreshCalls, 1);
    await tester.pump(const Duration(seconds: 1));
    expect(spy.refreshCalls, 2);

    await _waitForPollingTimeout(tester);
    await _dismissToast(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('direct 渠道：到账轮询超时', () {
    const timeoutHint =
        "Payment not confirmed yet. If you've paid, your membership will "
        "activate shortly. Please don't pay again.";

    Future<_SpyController> startCheckout(WidgetTester tester) async {
      final spy = _SpyController(const EntitlementState.free());
      await tester.pumpWidget(
        _harness(
          state: const EntitlementState.free(),
          plans: _paddlePlans,
          webCheckout: true,
          authenticated: true,
          identity: const SubscriptionIdentity(
            userId: 'user-1',
            accessToken: 'token',
          ),
          controller: () => spy,
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
      await tester.pump();
      return spy;
    }

    testWidgets('App 在前台时直接提示并恢复订阅按钮', (tester) async {
      await startCheckout(tester);
      expect(find.text(timeoutHint), findsNothing);

      await _waitForPollingTimeout(tester);

      expect(find.text(timeoutHint), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Subscribe'), findsOneWidget);
      await _dismissToast(tester);
    });

    testWidgets('App 不在前台时，切回并补查后才提示一次', (tester) async {
      final spy = await startCheckout(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await _waitForPollingTimeout(tester);
      expect(find.text(timeoutHint), findsNothing);
      final checksBeforeResume = spy.refreshIfStaleCalls;

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpToastIn(tester);
      expect(spy.refreshIfStaleCalls, checksBeforeResume + 1);
      expect(find.text(timeoutHint), findsOneWidget);
      await _dismissToast(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await _pumpToastIn(tester);
      expect(find.text(timeoutHint), findsNothing);
    });
  });

  testWidgets('direct 渠道：Paddle 页面打不开时提示失败且不进入等待态', (tester) async {
    urlLauncher.launchReturns = false;
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
    await tester.pumpAndSettle();

    expect(urlLauncher.launched, [
      'https://sandbox-pay.paddle.io/hsc_test'
          '?transaction_id=txn_1&user_email=user%40example.com',
    ]);
    expect(
      find.text('Couldn\'t open the checkout page. Please try again.'),
      findsOneWidget,
    );
    expect(find.text('Waiting for payment to be confirmed…'), findsNothing);
    expect(spy.refreshCalls, 0);
    await _dismissToast(tester);
  });

  testWidgets('权益 unknown 时自动尝试刷新并禁止 checkout', (tester) async {
    final spy = _SpyController(const EntitlementState.unknown());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.unknown(),
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: true,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    expect(spy.refreshIfStaleCalls, 1);
    expect(
      find.text(
        'We couldn\'t confirm your membership status. Retry before purchasing.',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Subscribe'), findsNothing);
    expect(spy.checkoutCalls, 0);
  });

  testWidgets('已确认 fresh Free 后台刷新时保持套餐购买区', (tester) async {
    const refreshingFree = EntitlementState(
      status: EntitlementStatus.free,
      entitlement: Entitlement(isPremium: false),
      isRefreshing: true,
    );
    final spy = _SpyController(refreshingFree);
    await tester.pumpWidget(
      _harness(
        state: refreshingFree,
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: true,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Subscribe'), findsOneWidget);
    expect(find.text('Checking your membership status…'), findsNothing);
  });

  testWidgets('checkout already_entitled 不打开浏览器并提示权益已更新', (tester) async {
    final spy = _SpyController(const EntitlementState.free())
      ..checkoutError = PurchaseException(
        'already entitled',
        alreadyEntitled: true,
      )
      ..stateAfterCheckoutError = const EntitlementState(
        status: EntitlementStatus.premium,
        entitlement: Entitlement(
          isPremium: true,
          source: EntitlementSource.paddle,
        ),
      );
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Subscribe'));
    await tester.pumpAndSettle();

    expect(spy.checkoutCalls, 1);
    expect(urlLauncher.launched, isEmpty);
    expect(
      find.text('Your membership status has been updated.'),
      findsOneWidget,
    );
    expect(
      find.text('Couldn\'t open the checkout page. Please try again.'),
      findsNothing,
    );
    await _dismissToast(tester);
  });

  testWidgets('direct Premium 用户：管理订阅打开 Paddle Customer Portal', (
    tester,
  ) async {
    final spy = _SpyController(
      const EntitlementState(
        status: EntitlementStatus.premium,
        entitlement: Entitlement(isPremium: true),
      ),
    );
    await tester.pumpWidget(
      _harness(
        state: spy._state,
        plans: _paddlePlans,
        webCheckout: true,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Manage Subscription'), 300);
    await tester.tap(find.text('Manage Subscription'));
    await tester.pumpAndSettle();

    expect(spy.portalCalls, 1);
    expect(urlLauncher.launched, [
      'https://customer-portal.paddle.test/session',
    ]);
    expect(
      urlLauncher.options.single.mode,
      PreferredLaunchMode.externalApplication,
    );
  });

  testWidgets('从外部订阅管理页返回后确认一次续费状态，普通切前台不触发', (tester) async {
    final spy = _SpyController(
      const EntitlementState(
        status: EntitlementStatus.premium,
        entitlement: Entitlement(
          isPremium: true,
          source: EntitlementSource.paddle,
        ),
      ),
    );
    await tester.pumpWidget(
      _harness(
        state: spy._state,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();
    void leaveAndReturn() {
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
    }

    leaveAndReturn();
    expect(spy.managementRefreshCalls, 0);

    await tester.scrollUntilVisible(find.text('Manage Subscription'), 300);
    await tester.tap(find.text('Manage Subscription'));
    await tester.pumpAndSettle();
    expect(spy.managementRefreshCalls, 0);

    leaveAndReturn();
    leaveAndReturn();
    expect(spy.managementRefreshCalls, 1);
  });

  testWidgets('商店包 Paddle Premium 用户：管理订阅打开 Paddle Customer Portal', (
    tester,
  ) async {
    final spy = _SpyController(
      const EntitlementState(
        status: EntitlementStatus.premium,
        entitlement: Entitlement(
          isPremium: true,
          productId: 'plus_yearly',
          source: EntitlementSource.paddle,
        ),
      ),
    );
    await tester.pumpWidget(
      _harness(
        state: spy._state,
        authenticated: true,
        identity: const SubscriptionIdentity(
          userId: 'user-1',
          accessToken: 'token',
        ),
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Manage Subscription'), 300);
    await tester.tap(find.text('Manage Subscription'));
    await tester.pumpAndSettle();

    expect(spy.portalCalls, 1);
    expect(urlLauncher.launched, [
      'https://customer-portal.paddle.test/session',
    ]);
    expect(
      urlLauncher.options.single.mode,
      PreferredLaunchMode.externalApplication,
    );
  });

  testWidgets('一次性年付会员：展示固定期限且不显示管理订阅入口', (tester) async {
    final expiry = DateTime.now().toUtc().add(const Duration(days: 300));
    final state = EntitlementState(
      status: EntitlementStatus.premium,
      entitlement: Entitlement(
        isPremium: true,
        productId: 'pri_one_time',
        period: SubscriptionPeriod.yearly,
        purchaseType: PurchaseType.oneTime,
        expiresAt: expiry,
        source: EntitlementSource.paddle,
      ),
    );
    await tester.pumpWidget(
      _harness(state: state, plans: _paddlePlans, webCheckout: true),
    );
    await tester.pumpAndSettle();

    expect(find.text('One-year membership'), findsOneWidget);
    expect(find.text('One-time purchase'), findsOneWidget);
    expect(find.textContaining('Valid until'), findsOneWidget);
    expect(find.text('Manage Subscription'), findsNothing);
  });

  testWidgets('free 用户：展示权益、套餐卡片、试用 CTA 与恢复购买', (tester) async {
    await tester.pumpWidget(_harness(state: const EntitlementState.free()));
    await tester.pumpAndSettle();

    // 权益列表
    expect(find.text('Echo Loop Premium'), findsWidgets);
    expect(find.text('Subscription'), findsOneWidget);
    expect(find.text('Enjoy AI. Learn worry-free.'), findsOneWidget);
    expect(
      find.text(
        'Fair use limits apply to prevent abuse and ensure a reliable experience for everyone. Normal learning is unaffected.',
      ),
      findsOneWidget,
    );
    expect(find.text('AI Translation'), findsOneWidget);
    expect(find.text('AI Vocabulary Explanation'), findsOneWidget);
    expect(find.text('AI Sentence Analysis'), findsOneWidget);
    expect(find.text('AI Chat Assistant'), findsOneWidget);
    expect(find.text('Priority Support'), findsOneWidget);
    expect(find.text('AI Sentence Chunking'), findsOneWidget);
    expect(find.text('AI Subtitle Generation'), findsOneWidget);
    expect(find.text('Multi-device sync'), findsOneWidget);
    expect(find.text('Real-Time Speech Recognition'), findsOneWidget);
    expect(find.text('AI Shadowing Assessment'), findsOneWidget);
    expect(find.byKey(const ValueKey('paywall_header_logo')), findsNothing);
    expect(
      tester.getTopLeft(find.text('AI Shadowing Assessment')).dy <
          tester.getTopLeft(find.text('AI Retelling Assessment')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI Retelling Assessment')).dy <
          tester.getTopLeft(find.text('Real-Time Speech Recognition')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('Real-Time Speech Recognition')).dy <
          tester.getTopLeft(find.text('AI Translation')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI Translation')).dy <
          tester.getTopLeft(find.text('AI Vocabulary Explanation')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI Vocabulary Explanation')).dy <
          tester.getTopLeft(find.text('AI Sentence Analysis')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI Sentence Analysis')).dy <
          tester.getTopLeft(find.text('AI Sentence Chunking')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI Sentence Chunking')).dy <
          tester.getTopLeft(find.text('AI Chat Assistant')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI Chat Assistant')).dy <
          tester.getTopLeft(find.text('AI Subtitle Generation')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI Subtitle Generation')).dy <
          tester.getTopLeft(find.text('Multi-device sync')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('Multi-device sync')).dy <
          tester.getTopLeft(find.text('Priority Support')).dy,
      isTrue,
    );
    // 套餐卡片用派生简洁名（非冗长商店标题）
    expect(find.text('Monthly'), findsOneWidget);
    expect(find.text('Yearly'), findsOneWidget);
    expect(find.text(r'$39.99'), findsOneWidget);
    // 价格周期后缀
    expect(find.text('/mo'), findsOneWidget);
    expect(find.text('/yr'), findsOneWidget);
    // 年付折算：每月折合价 + 推荐徽标含立省百分比（$4.99 vs $39.99 → 33%、$3.33/mo）
    expect(find.text(r'≈ $3.33/mo'), findsOneWidget);
    expect(find.text('Save 33%'), findsOneWidget);
    final saveBadge = tester.widget<Text>(find.text('Save 33%'));
    expect(saveBadge.style?.color, const Color(0xFF111111));
    // 默认选中年付（带试用）→ CTA 为试用文案
    expect(
      find.widgetWithText(FilledButton, 'Start 7-day free trial'),
      findsOneWidget,
    );
    // 恢复购买入口（合规必需）
    expect(find.text('Restore Purchases'), findsOneWidget);
    // 购买相关信息固定在底部，避免权益列表变长时 CTA 被挤出首屏。
    expect(find.text('Terms'), findsOneWidget);
    expect(find.text('Privacy'), findsOneWidget);
    expect(
      find.text('Auto-renews. Manage or cancel in your App Store account.'),
      findsNothing,
    );
    expect(
      find.ancestor(
        of: find.text('Terms'),
        matching: find.byKey(const ValueKey('paywall_fixed_purchase_panel')),
      ),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: find.text('Yearly'), matching: find.byType(ListView)),
      findsNothing,
    );
  });

  testWidgets('中文 Paywall 权益列表展示 AI 助手和优先客户支持', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        locale: const Locale('zh'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('会员与订阅'), findsOneWidget);
    expect(find.text('AI 助手对话'), findsOneWidget);
    expect(find.text('AI 句子解析'), findsOneWidget);
    expect(find.text('AI 字幕生成'), findsOneWidget);
    expect(find.text('多端同步'), findsOneWidget);
    expect(find.text('优先客户支持'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('AI 跟读评估')).dy <
          tester.getTopLeft(find.text('AI 复述评估')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI 复述评估')).dy <
          tester.getTopLeft(find.text('实时语音识别')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('AI 字幕生成')).dy <
          tester.getTopLeft(find.text('多端同步')).dy,
      isTrue,
    );
    expect(
      tester.getTopLeft(find.text('多端同步')).dy <
          tester.getTopLeft(find.text('优先客户支持')).dy,
      isTrue,
    );
  });

  testWidgets('选中月付套餐后 CTA 变为订阅', (tester) async {
    await tester.pumpWidget(_harness(state: const EntitlementState.free()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Monthly'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(FilledButton, 'Subscribe'), findsOneWidget);
  });

  testWidgets('已是会员（终身/无到期）：展示会员态、永久状态与管理订阅，不展示套餐卡', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState(
          status: EntitlementStatus.premium,
          entitlement: Entitlement(isPremium: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text("You're already on the Premium plan."), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Manage Subscription'), 300);
    expect(find.text('Manage Subscription'), findsOneWidget);
    // 无到期时间 → 永久状态 + 永久说明；套餐无法判定 → 兜底「会员」徽章
    expect(find.text('Lifetime'), findsOneWidget);
    expect(find.text('Lifetime access, no renewal needed'), findsOneWidget);
    expect(find.text('Membership'), findsOneWidget);
    // 购买套餐卡不应出现
    expect(find.widgetWithText(FilledButton, 'Subscribe'), findsNothing);
    expect(find.text('Terms'), findsNothing);
    expect(find.text('Privacy'), findsNothing);
    // 恢复购买已移到 AppBar，两态均可用（已订阅用户偶尔也需恢复）
    expect(find.text('Restore Purchases'), findsOneWidget);
  });

  testWidgets('年付 intro offer：展示首年价、续费价与相对月付折扣', (tester) async {
    const promoPlans = [
      SubscriptionPlan(
        planId: 'monthly',
        title: 'Monthly',
        priceString: r'$8.99',
        period: SubscriptionPeriod.monthly,
      ),
      SubscriptionPlan(
        planId: 'yearly',
        title: 'Yearly',
        priceString: r'$59.99',
        period: SubscriptionPeriod.yearly,
        introOffer: SubscriptionIntroOffer(
          priceString: r'US$30.00',
          period: SubscriptionOfferPeriod.year,
          periodNumberOfUnits: 1,
          cycles: 1,
          isFreeTrial: false,
          renewalPriceString: r'US$59.99',
        ),
      ),
    ];
    await tester.pumpWidget(
      _harness(state: const EntitlementState.free(), plans: promoPlans),
    );
    await tester.pumpAndSettle();

    expect(find.text(r'First year US$30.00, then US$59.99/yr'), findsOneWidget);
    final offerSubtitle = tester.widget<Text>(
      find.text(r'First year US$30.00, then US$59.99/yr'),
    );
    expect(offerSubtitle.maxLines, 1);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('paywall_special_offer')),
        matching: find.byKey(const ValueKey('paywall_benefit_card')),
      ),
      findsNothing,
    );
    expect(
      tester
              .getTopLeft(find.byKey(const ValueKey('paywall_special_offer')))
              .dy <
          tester
              .getTopLeft(find.byKey(const ValueKey('paywall_benefit_card')))
              .dy,
      isTrue,
    );
    expect(find.text(r'US$30.00'), findsOneWidget);
    expect(find.text('/first yr'), findsOneWidget);
    expect(find.text('Save 72%'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Subscribe'), findsOneWidget);
  });

  testWidgets('顶部优惠条：monthly/yearly 都有优惠时只展示 yearly', (tester) async {
    const promoPlans = [
      SubscriptionPlan(
        planId: 'monthly',
        title: 'Monthly',
        priceString: r'$12.00',
        period: SubscriptionPeriod.monthly,
        introOffer: SubscriptionIntroOffer(
          priceString: r'$3.00',
          period: SubscriptionOfferPeriod.month,
          periodNumberOfUnits: 1,
          cycles: 1,
          isFreeTrial: false,
          renewalPriceString: r'$12.00',
        ),
      ),
      SubscriptionPlan(
        planId: 'yearly',
        title: 'Yearly',
        priceString: r'$60.00',
        period: SubscriptionPeriod.yearly,
        introOffer: SubscriptionIntroOffer(
          priceString: r'$30.00',
          period: SubscriptionOfferPeriod.year,
          periodNumberOfUnits: 1,
          cycles: 1,
          isFreeTrial: false,
          renewalPriceString: r'$60.00',
        ),
      ),
    ];
    await tester.pumpWidget(
      _harness(state: const EntitlementState.free(), plans: promoPlans),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('paywall_special_offer')), findsOneWidget);
  });

  testWidgets('顶部优惠条：yearly 没有优惠时展示 monthly', (tester) async {
    const promoPlans = [
      SubscriptionPlan(
        planId: 'monthly',
        title: 'Monthly',
        priceString: r'$12.00',
        period: SubscriptionPeriod.monthly,
        introOffer: SubscriptionIntroOffer(
          priceString: r'$3.00',
          period: SubscriptionOfferPeriod.month,
          periodNumberOfUnits: 1,
          cycles: 1,
          isFreeTrial: false,
          renewalPriceString: r'$12.00',
        ),
      ),
    ];
    await tester.pumpWidget(
      _harness(state: const EntitlementState.free(), plans: promoPlans),
    );
    await tester.pumpAndSettle();

    expect(find.text(r'$3.00'), findsOneWidget);
    expect(find.text('/first mo'), findsOneWidget);
    expect(find.text(r'First month $3.00, then $12.00/mo'), findsOneWidget);
  });

  testWidgets('顶部优惠条：monthly/yearly 都没有优惠时不显示', (tester) async {
    await tester.pumpWidget(
      _harness(state: const EntitlementState.free(), plans: _plans),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('paywall_special_offer')), findsNothing);
  });

  testWidgets('顶部优惠条：intro offer 价格不低于续费价时不显示', (tester) async {
    const promoPlans = [
      SubscriptionPlan(
        planId: 'yearly',
        title: 'Yearly',
        priceString: r'$98.00',
        period: SubscriptionPeriod.yearly,
        introOffer: SubscriptionIntroOffer(
          priceString: r'$98.00',
          period: SubscriptionOfferPeriod.year,
          periodNumberOfUnits: 1,
          cycles: 1,
          isFreeTrial: false,
          renewalPriceString: r'$98.00',
        ),
      ),
    ];
    await tester.pumpWidget(
      _harness(state: const EntitlementState.free(), plans: promoPlans),
    );
    await tester.pumpAndSettle();

    // 优惠价不低于续费价时没有真实优惠，顶部优惠条必须隐藏。
    expect(find.byKey(const ValueKey('paywall_special_offer')), findsNothing);
  });

  testWidgets('小屏购买区保持紧凑，CTA 可见且法律链接弱化显示', (tester) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(_harness(state: const EntitlementState.free()));
    await tester.pumpAndSettle();

    final panel = find.byKey(const ValueKey('paywall_fixed_purchase_panel'));
    expect(tester.getSize(panel).height, lessThan(360));
    expect(
      find.widgetWithText(FilledButton, 'Start 7-day free trial').hitTestable(),
      findsOneWidget,
    );

    final terms = tester.widget<Text>(find.text('Terms'));
    final privacy = tester.widget<Text>(find.text('Privacy'));
    expect(terms.style?.color, isNot(ThemeData().colorScheme.primary));
    expect(privacy.style?.color, terms.style?.color);
    final panelTop = tester.getTopLeft(panel).dy;
    final monthlyTop = tester.getTopLeft(find.text('Monthly')).dy;
    final yearlyTop = tester.getTopLeft(find.text('Yearly')).dy;
    final monthlyHeight = tester.getSize(find.text('Monthly')).height;
    final termsRight = tester.getTopRight(find.text('Terms')).dx;
    final privacyLeft = tester.getTopLeft(find.text('Privacy')).dx;
    expect(monthlyTop - panelTop, lessThan(32));
    expect(yearlyTop - (monthlyTop + monthlyHeight), greaterThanOrEqualTo(24));
    expect(privacyLeft - termsRight, greaterThanOrEqualTo(24));
    expect(tester.takeException(), isNull);
  });

  testWidgets('购买面板背景贴底且法律链接紧邻系统手势区', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);

    await tester.pumpWidget(_harness(state: const EntitlementState.free()));
    await tester.pumpAndSettle();

    final panel = tester.getRect(
      find.byKey(const ValueKey('paywall_fixed_purchase_panel')),
    );
    final screenBottom =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;

    expect(panel.bottom, screenBottom);
    final termsRect = tester.getRect(find.text('Terms'));
    final privacyRect = tester.getRect(find.text('Privacy'));
    final termsButtonRect = tester.getRect(
      find.ancestor(of: find.text('Terms'), matching: find.byType(TextButton)),
    );

    // 链接文字进入完整 SafeArea 范围，消除过大的视觉留白；按钮点击区域仍保留 12pt。
    expect(termsRect.bottom, greaterThan(screenBottom - 34));
    expect(privacyRect.bottom, greaterThan(screenBottom - 34));
    expect(termsButtonRect.bottom, screenBottom - 12);
  });

  testWidgets('会员（年付续订中）：展示年度会员套餐、有效状态与续订日期', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: EntitlementState(
          status: EntitlementStatus.premium,
          entitlement: Entitlement(
            isPremium: true,
            productId: 'yearly', // 匹配 _plans 的 yearly → 年度会员
            expiresAt: DateTime.utc(2027, 1, 1),
            willRenew: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Annual membership'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.textContaining('Renews on'), findsOneWidget);
  });

  testWidgets('会员（月付不再续订）：展示月度会员、即将到期状态与到期日期', (tester) async {
    await tester.pumpWidget(
      _harness(
        state: EntitlementState(
          status: EntitlementStatus.premium,
          entitlement: Entitlement(
            isPremium: true,
            productId: 'monthly', // 匹配 _plans 的 monthly → 月度会员
            expiresAt: DateTime.utc(2026, 8, 1),
            willRenew: false,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Monthly membership'), findsOneWidget);
    expect(find.text('Expiring'), findsOneWidget);
    expect(find.textContaining('Expires on'), findsOneWidget);
  });

  testWidgets('未登录点订阅：弹统一登录引导、不发起购买', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        authenticated: false,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    // 默认选中年付（试用）→ 点主 CTA 发起购买
    await tester.tap(
      find.widgetWithText(FilledButton, 'Start 7-day free trial'),
    );
    await tester.pumpAndSettle();

    // 走通用 ensureSignedInForAction 登录引导弹窗，且未真正发起购买
    expect(find.text('Sign in to Echo Loop'), findsOneWidget);
    expect(find.text('Please sign in before subscribing.'), findsOneWidget);
    expect(
      find.text('Please sign in before restoring purchases.'),
      findsNothing,
    );
    expect(spy.purchaseCalls, 0);
  });

  testWidgets('未登录点恢复购买：弹统一登录引导、不发起恢复', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        authenticated: false,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restore Purchases'));
    await tester.pumpAndSettle();

    expect(find.text('Sign in to Echo Loop'), findsOneWidget);
    expect(
      find.text('Please sign in before restoring purchases.'),
      findsOneWidget,
    );
    expect(find.text('Please sign in before subscribing.'), findsNothing);
    expect(spy.restoreCalls, 0);
  });

  testWidgets('恢复购买归属冲突：展示登录原账号提示', (tester) async {
    final spy = _SpyController(const EntitlementState.free())
      ..restoreError = PurchaseException(
        'owner mismatch',
        ownershipConflict: true,
      );
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        authenticated: true,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restore Purchases'));
    await tester.pumpAndSettle();

    expect(spy.restoreCalls, 1);
    expect(
      find.text(
        'This subscription is linked to another Echo Loop account. '
        'Sign in to the original account and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('Purchase failed. Please try again.'), findsNothing);
    await _dismissToast(tester);
  });

  testWidgets('Paddle 会员：按钮文案为刷新会员状态，点击走统一 restore', (tester) async {
    final spy = _SpyController(
      const EntitlementState(
        status: EntitlementStatus.premium,
        entitlement: Entitlement(
          isPremium: true,
          productId: 'plus_yearly',
          source: EntitlementSource.paddle,
        ),
      ),
    );
    await tester.pumpWidget(
      _harness(state: spy._state, authenticated: true, controller: () => spy),
    );
    await tester.pumpAndSettle();

    expect(find.text('Refresh premium status'), findsOneWidget);
    expect(find.text('Restore Purchases'), findsNothing);

    await tester.tap(find.text('Refresh premium status'));
    await tester.pumpAndSettle();

    // 统一走 controller.restore()（无 webMode 分流）。
    expect(spy.restoreCalls, 1);
    expect(spy.refreshCalls, 0);
    await _dismissToast(tester);
  });

  testWidgets('购买成功但权益未收敛：提示同步中，不提示购买失败', (tester) async {
    // spy.purchase 成功返回但 state 仍为 free（模拟成交后收敛未确认）。
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        authenticated: true,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(FilledButton, 'Start 7-day free trial'),
    );
    await tester.pumpAndSettle();

    expect(spy.purchaseCalls, 1);
    expect(
      find.text(
        'Purchase successful. Your membership is syncing '
        'and will activate shortly.',
      ),
      findsOneWidget,
    );
    expect(find.text('Purchase failed. Please try again.'), findsNothing);
    await _dismissToast(tester);
  });

  testWidgets('已登录点订阅：不弹登录、直接发起购买', (tester) async {
    final spy = _SpyController(const EntitlementState.free());
    await tester.pumpWidget(
      _harness(
        state: const EntitlementState.free(),
        authenticated: true,
        controller: () => spy,
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(
      find.widgetWithText(FilledButton, 'Start 7-day free trial'),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sign in to Echo Loop'), findsNothing);
    expect(spy.purchaseCalls, 1);
    await _dismissToast(tester);
  });
}
