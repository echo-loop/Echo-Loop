/// 取消续费原因问卷的展示宿主。
library;

import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../analytics/analytics_service.dart';
import '../../../analytics/consent_manager.dart';
import '../../../analytics/models/event_names.dart';
import '../../../providers/media_playback/media_playback_provider.dart';
import '../../../providers/new_user_guide_provider.dart';
import '../../../router/app_router.dart';
import '../../../services/app_logger.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../models/cancellation_survey.dart';
import '../models/entitlement.dart';
import '../providers/subscription_controller.dart';
import '../providers/subscription_identity.dart';
import '../services/cancellation_survey_store.dart';
import 'cancellation_survey_dialog.dart';

/// 订阅满一段时间的用户刚关闭自动续费时，在主页面或会员页询问一次原因。
///
/// 学习、播放、新手引导或其他弹窗期间不展示，等下一次页面切换、回到前台或
/// 权益变化时再检查。
class CancellationSurveyPresenter extends ConsumerStatefulWidget {
  const CancellationSurveyPresenter({
    super.key,
    required this.router,
    required this.child,
  });

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<CancellationSurveyPresenter> createState() =>
      _CancellationSurveyPresenterState();
}

class _CancellationSurveyPresenterState
    extends ConsumerState<CancellationSurveyPresenter> {
  static const _tabRootPaths = {
    AppRoutes.collections,
    AppRoutes.study,
    AppRoutes.favorites,
    AppRoutes.settings,
  };

  late final AppLifecycleListener _lifecycleListener;

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(onResume: _scheduleCheck);
    widget.router.routerDelegate.addListener(_scheduleCheck);
    _scheduleCheck();
  }

  @override
  void didUpdateWidget(CancellationSurveyPresenter oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.router != widget.router) {
      oldWidget.router.routerDelegate.removeListener(_scheduleCheck);
      widget.router.routerDelegate.addListener(_scheduleCheck);
      _scheduleCheck();
    }
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    widget.router.routerDelegate.removeListener(_scheduleCheck);
    super.dispose();
  }

  void _scheduleCheck() {
    WidgetsBinding.instance.addPostFrameCallback((_) => _showIfNeeded());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _showIfNeeded() {
    if (!mounted) return;
    final entitlement = entitlementNeedingCancellationSurvey(
      ref.read(subscriptionControllerProvider),
      clock.now(),
    );
    final expiresAt = entitlement?.expiresAt;
    final userId = ref.read(subscriptionIdentityProvider).userId;
    if (entitlement == null || expiresAt == null || userId == null) return;

    final prefs = ref.read(sharedPreferencesProvider);
    // 用户关闭数据采集时回答无法上报，不打扰用户。
    if (!ConsentManager(prefs).hasConsented) return;
    final store = CancellationSurveyStore(prefs);
    if (store.wasShown(userId, expiresAt)) return;

    final navigator = _idleNavigator();
    if (navigator == null) return;
    unawaited(_markShown(store, userId, expiresAt));
    unawaited(_present(navigator, entitlement, expiresAt));
  }

  /// 当前适合弹窗时返回根 Navigator，否则返回 null。
  NavigatorState? _idleNavigator() {
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ref.read(guideControllerProvider).isActive ||
        (ref.exists(mediaPlaybackProvider) &&
            ref.read(mediaPlaybackProvider).isPlaying)) {
      return null;
    }
    final path = widget.router.state.uri.path;
    final isAtTabRoot = _tabRootPaths.contains(path) && !widget.router.canPop();
    if (!isAtTabRoot && path != AppRoutes.paywall) return null;

    final navigator = widget.router.routerDelegate.navigatorKey.currentState;
    if (navigator == null) return null;
    // 弹窗不改变路由地址，需确认根 Navigator 栈顶是页面而不是其他弹窗。
    // 首个路由即返回 true，因此只读取栈顶，不会真的弹出。
    var isPageOnTop = false;
    navigator.popUntil((route) {
      isPageOnTop = route is PageRoute<Object?>;
      return true;
    });
    return isPageOnTop ? navigator : null;
  }

  Future<void> _markShown(
    CancellationSurveyStore store,
    String userId,
    DateTime expiresAt,
  ) async {
    if (!await store.markShown(userId, expiresAt)) {
      AppLogger.log('CancellationSurvey', '展示记录保存失败');
    }
  }

  Future<void> _present(
    NavigatorState navigator,
    Entitlement entitlement,
    DateTime expiresAt,
  ) async {
    final AnalyticsService analytics = ref.read(analyticsServiceProvider);
    final properties = <String, Object>{
      EventParams.source: entitlement.source.name,
      EventParams.planPeriod: entitlement.period?.name ?? 'unknown',
      EventParams.daysUntilExpiry: expiresAt.difference(clock.now()).inDays,
    };
    AppLogger.log(
      'CancellationSurvey',
      '展示取消续费问卷: source=${entitlement.source.name}',
    );
    unawaited(analytics.track(Events.cancellationSurveyShown, {...properties}));
    final answer = await showDialog<CancellationSurveyAnswer>(
      context: navigator.context,
      // 每个周期只问一次，避免误触弹窗外部就失去回答机会。
      barrierDismissible: false,
      builder: (_) => CancellationSurveyDialog(expiresAt: expiresAt),
    );
    if (answer == null) {
      await analytics.track(Events.cancellationSurveyDismissed, properties);
      return;
    }
    await analytics.track(Events.cancellationSurveySubmitted, {
      ...properties,
      EventParams.reason: answer.reason.analyticsName,
      if (answer.comment.isNotEmpty) EventParams.comment: answer.comment,
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(subscriptionControllerProvider, (_, _) => _scheduleCheck());
    return widget.child;
  }
}
