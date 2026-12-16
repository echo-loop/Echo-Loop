import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../services/app_logger.dart';

/// 为调用方提供 root Navigator 指定路由的退场动画完成信号。
class RouteTransitionObserver extends RouteObserver<ModalRoute<void>> {
  final Set<RoutePopTransition> _pendingTransitions = {};
  bool _lastPushedIsPopup = false;
  bool _lastPoppedIsPopup = false;
  Route<dynamic>? _lastPoppedRoute;

  /// 最近一次弹出的路由。语义同 [lastPoppedIsPopup]，供 RouteAware 的 didPopNext 读取。
  Route<dynamic>? get lastPoppedRoute => _lastPoppedRoute;

  /// 最近一次推入的路由是否为弹窗类（菜单、对话框、底部面板）。
  ///
  /// RouteAware 回调只说明「有路由覆盖或离开」，不携带路由本身。订阅方需要
  /// 区分弹窗与页面时，在回调中读取此值：父类会在 [didPush] / [didPop] 内同步
  /// 调用订阅方，因此读到的一定是触发该回调的那条路由。
  bool get lastPushedIsPopup => _lastPushedIsPopup;

  /// 最近一次弹出的路由是否为弹窗类（菜单、对话框、底部面板）。语义同 [lastPushedIsPopup]。
  bool get lastPoppedIsPopup => _lastPoppedIsPopup;

  /// 监听下一次推入路由的弹出，调用方应在 push 之前创建并在 finally 中取消。
  RoutePopTransition watchNextPop() {
    final transition = RoutePopTransition._(this);
    _pendingTransitions.add(transition);
    return transition;
  }

  void _remove(RoutePopTransition transition) {
    _pendingTransitions.remove(transition);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _lastPushedIsPopup = route is PopupRoute<dynamic>;
    for (final transition in List<RoutePopTransition>.of(_pendingTransitions)) {
      transition._onPush(route);
    }
    super.didPush(route, previousRoute);
  }

  // go_router 会转发分支事件，按实际持有路由的 Navigator 区分出栈来源。
  void _logPageExit(
    String action,
    Route<dynamic> route,
    Route<dynamic>? previousRoute,
  ) {
    final root = navigator;
    if (root == null || route is! PageRoute<dynamic>) return;
    final source = route.navigator == root ? 'root' : 'branch';
    final from = route.settings.name ?? '未命名页';
    final previous = previousRoute?.settings.name ?? '未命名页或空栈';
    AppLogger.log(
      'Navigation',
      '页面$action navigator=$source from=$from previous=$previous',
    );

    // 等待同一帧的两层导航都更新完，再读取实际匹配的路由模板。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!root.mounted) return;
      final configuration = GoRouter.maybeOf(root.context)
          ?.routerDelegate
          .currentConfiguration;
      if (configuration == null) return;
      final paths = <String>[];
      void collectPaths(List<RouteMatchBase> matches) {
        for (final match in matches) {
          if (match is ShellRouteMatch) {
            collectPaths(match.matches);
          } else if (match is RouteMatch) {
            paths.add(match.route.path);
          }
        }
      }

      collectPaths(configuration.matches);
      AppLogger.log(
        'Navigation',
        '返回后 navigator=$source from=$from stack=$paths',
      );
    });
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _logPageExit('移除', route, previousRoute);
    super.didRemove(route, previousRoute);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _logPageExit('出栈', route, previousRoute);
    _lastPoppedIsPopup = route is PopupRoute<dynamic>;
    _lastPoppedRoute = route;
    for (final transition in List<RoutePopTransition>.of(_pendingTransitions)) {
      transition._onPop(route, previousRoute);
    }
    super.didPop(route, previousRoute);
  }
}

/// 表示一次 root 路由退场动画的等待句柄。
class RoutePopTransition {
  RoutePopTransition._(this._observer);

  final RouteTransitionObserver _observer;
  final Completer<Route<dynamic>> _poppedRoute = Completer<Route<dynamic>>();
  Route<dynamic>? _observedRoute;
  Route<dynamic>? _previousRoute;

  /// 路由弹出且退场动画完成时结束。
  Future<void> get completed async {
    final route = await _poppedRoute.future;
    if (route case final TransitionRoute<dynamic> transitionRoute) {
      await transitionRoute.completed;
    }
  }

  /// 退场完成后，原先被覆盖的 root 路由是否仍处于顶层。
  bool get returnedToPreviousRoute => _previousRoute?.isCurrent ?? false;

  /// 移除尚未完成的监听，避免导航取消或异常后保留等待器。
  void cancel() => _observer._remove(this);

  void _onPush(Route<dynamic> route) {
    _observedRoute ??= route;
  }

  void _onPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (identical(_observedRoute, route) && !_poppedRoute.isCompleted) {
      _previousRoute = previousRoute;
      _poppedRoute.complete(route);
    }
  }
}
