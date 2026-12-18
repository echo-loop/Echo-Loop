/// 收藏复习页被其它页面或弹窗盖住时，结束当前卡面的自动推进。
library;

import 'package:flutter/widgets.dart';

import '../../router/app_router.dart' show rootRouteObserver;

/// 复习页之上推入任何路由（设置面板、AI 助教、登录弹窗、来源句详情等）时，
/// 用户已离开复习卡面，倒计时不应在被遮挡时继续点击按钮。
///
/// 只有显式列出的入口（设置、AI 助教、查词等）在页面内直接调用接管；
/// 本守卫兜底其余会盖住复习页的路由，避免逐个入口补调用而遗漏。
mixin ReviewAutoAdvanceRouteGuard<T extends StatefulWidget> on State<T>
    implements RouteAware {
  ModalRoute<void>? _subscribedRoute;

  /// 交给复习 Notifier 进入用户接管；手动模式下由 Notifier 忽略。
  void takeOverAutoAdvance(String reason);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route == null || identical(route, _subscribedRoute)) return;
    rootRouteObserver.unsubscribe(this);
    rootRouteObserver.subscribe(this, route);
    _subscribedRoute = route;
  }

  @override
  void dispose() {
    rootRouteObserver.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPushNext() => takeOverAutoAdvance('route-covered');

  @override
  void didPush() {}

  @override
  void didPop() {}

  @override
  void didPopNext() {}
}
