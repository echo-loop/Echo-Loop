import 'dart:async';

import 'package:echo_loop/router/route_transition_observer.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

Future<void> _swipeBack(WidgetTester tester) async {
  const channel = SystemChannels.backGesture;
  for (final method in ['startBackGesture', 'commitBackGesture']) {
    final call = MethodCall(method, {
      'touchOffset': [0.0, 120.0],
      'progress': 0.0,
      'swipeEdge': 0,
    });
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(call),
      null,
    );
    await tester.pump();
  }
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Android 侧滑先触发精听退出，再依次返回学习计划和合集', (tester) async {
    final root = GlobalKey<NavigatorState>();
    var exitRequests = 0;
    // 保留真实的双层导航结构，隔离音频加载和进度保存。
    final collection = GoRoute(
      path: 'collection',
      builder: (_, _) => const Text('合集'),
      routes: [
        GoRoute(
          path: 'plan',
          parentNavigatorKey: root,
          builder: (_, _) => const Text('学习计划'),
        ),
        GoRoute(
          path: 'listen',
          parentNavigatorKey: root,
          builder: (context, _) => PopScope<void>(
            canPop: false,
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) return;
              exitRequests++;
              context.pop();
            },
            child: const Text('精听'),
          ),
        ),
      ],
    );
    final router = GoRouter(
      navigatorKey: root,
      observers: [RouteTransitionObserver()],
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, _, shell) => shell,
          branches: [
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/',
                  builder: (_, _) => const Text('资源库'),
                  routes: [collection],
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      MaterialApp.router(theme: AppTheme.light(), routerConfig: router),
    );
    await tester.pumpAndSettle();
    for (final path in [
      '/collection',
      '/collection/plan',
      '/collection/listen',
    ]) {
      unawaited(router.push<void>(path));
      await tester.pumpAndSettle();
    }
    expect(find.text('精听'), findsOneWidget);
    await _swipeBack(tester);
    expect(exitRequests, 1);
    expect(
      AppLogger.instance.entries.last.message,
      contains('stack=[/, collection, plan]'),
    );
    expect(find.text('学习计划'), findsOneWidget);
    await _swipeBack(tester);
    expect(find.text('合集'), findsOneWidget);
    await _swipeBack(tester);
    expect(find.text('资源库'), findsOneWidget);
    final exits = AppLogger.instance.entries
        .where((entry) => entry.message.startsWith('页面出栈'))
        .map((entry) => entry.message);
    expect(exits.toList().reversed.take(3), [
      contains('navigator=branch from=collection'),
      contains('navigator=root from=plan'),
      contains('navigator=root from=listen'),
    ]);
  });
}
