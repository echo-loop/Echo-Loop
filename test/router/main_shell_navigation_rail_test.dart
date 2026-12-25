import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/desktop_sidebar_provider.dart';
import 'package:echo_loop/router/widgets/main_shell_navigation_rail.dart';
import 'package:echo_loop/router/widgets/navigation_item_highlight.dart';
import 'package:echo_loop/theme/app_theme.dart';

import '../helpers/svg_icon_finder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SharedPreferences preferences;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
  });

  Widget buildApp({required ValueChanged<int> onDestinationSelected}) {
    return ProviderScope(
      overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      child: MaterialApp(
        locale: const Locale('zh'),
        supportedLocales: const [Locale('en'), Locale('zh')],
        theme: AppTheme.light(),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          body: Row(
            children: [
              MainShellNavigationRail(
                selectedIndex: 0,
                onDestinationSelected: onDestinationSelected,
              ),
              const Expanded(child: SizedBox()),
            ],
          ),
        ),
      ),
    );
  }

  testWidgets('wide rail toggles labels and remembers the collapsed state', (
    tester,
  ) async {
    var selectedIndex = 0;
    await tester.pumpWidget(
      buildApp(onDestinationSelected: (index) => selectedIndex = index),
    );
    await tester.pumpAndSettle();

    expect(find.byTooltip('收起侧边栏'), findsOneWidget);
    const railFinder = ValueKey('main-shell-navigation-rail');
    final railRect = tester.getRect(find.byKey(railFinder));
    expect(railRect.width, closeTo(172, 0.1));
    final selectedIconCenterX = tester
        .getCenter(svgIcon('assets/icon/library.svg'))
        .dx;
    final toggleRect = tester.getRect(
      find.byKey(const ValueKey('main-shell-sidebar-toggle')),
    );
    final expandedToggleCenterX = toggleRect.center.dx;
    expect(railRect.bottom - toggleRect.bottom, closeTo(16, 0.1));
    expect(railRect.right - toggleRect.right, closeTo(8, 0.1));
    expect(
      tester.widget<Material>(find.byKey(railFinder)).color,
      AppTheme.light().navigationRailTheme.backgroundColor,
    );

    await tester.tap(find.byKey(const ValueKey('main-shell-sidebar-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    var transitioningWidth = tester.getRect(find.byKey(railFinder)).width;
    expect(transitioningWidth, greaterThan(72));
    expect(transitioningWidth, lessThan(172));
    expect(
      tester.getCenter(svgIcon('assets/icon/library.svg')).dx,
      closeTo(selectedIconCenterX, 0.1),
    );
    var transitioningRailRect = tester.getRect(find.byKey(railFinder));
    var transitioningToggleRect = tester.getRect(
      find.byKey(const ValueKey('main-shell-sidebar-toggle')),
    );
    expect(transitioningToggleRect.center.dx, greaterThan(selectedIconCenterX));
    expect(transitioningToggleRect.center.dx, lessThan(expandedToggleCenterX));
    expect(
      transitioningRailRect.bottom - transitioningToggleRect.bottom,
      closeTo(16, 0.1),
    );

    await tester.pumpAndSettle();

    expect(tester.getRect(find.byKey(railFinder)).width, closeTo(72, 0.1));
    expect(
      tester.getCenter(svgIcon('assets/icon/library.svg')).dx,
      closeTo(selectedIconCenterX, 0.1),
    );
    final collapsedToggleRect = tester.getRect(
      find.byKey(const ValueKey('main-shell-sidebar-toggle')),
    );
    expect(collapsedToggleRect.center.dx, closeTo(selectedIconCenterX, 0.1));
    expect(
      tester.getRect(find.byKey(railFinder)).bottom -
          collapsedToggleRect.bottom,
      closeTo(16, 0.1),
    );
    expect(find.byTooltip('展开侧边栏'), findsOneWidget);
    expect(
      preferences.getBool(DesktopSidebarExpandedNotifier.storageKey),
      isFalse,
    );

    await tester.tap(find.byKey(const ValueKey('main-shell-sidebar-toggle')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    transitioningWidth = tester.getRect(find.byKey(railFinder)).width;
    expect(transitioningWidth, greaterThan(72));
    expect(transitioningWidth, lessThan(172));
    expect(
      tester.getCenter(svgIcon('assets/icon/library.svg')).dx,
      closeTo(selectedIconCenterX, 0.1),
    );
    transitioningRailRect = tester.getRect(find.byKey(railFinder));
    transitioningToggleRect = tester.getRect(
      find.byKey(const ValueKey('main-shell-sidebar-toggle')),
    );
    expect(transitioningToggleRect.center.dx, greaterThan(selectedIconCenterX));
    expect(transitioningToggleRect.center.dx, lessThan(expandedToggleCenterX));
    expect(
      transitioningRailRect.bottom - transitioningToggleRect.bottom,
      closeTo(16, 0.1),
    );

    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(railFinder)).width, closeTo(172, 0.1));
    expect(
      tester.getCenter(svgIcon('assets/icon/library.svg')).dx,
      closeTo(selectedIconCenterX, 0.1),
    );
    expect(
      preferences.getBool(DesktopSidebarExpandedNotifier.storageKey),
      isTrue,
    );

    await tester.tap(svgIcon('assets/icon/book-open.svg'));
    expect(selectedIndex, 1);
  });

  testWidgets('collapsed rail always offers a way to expand and view labels', (
    tester,
  ) async {
    await preferences.setBool(DesktopSidebarExpandedNotifier.storageKey, false);
    await tester.pumpWidget(buildApp(onDestinationSelected: (_) {}));
    await tester.pumpAndSettle();

    expect(
      tester
          .getRect(find.byKey(const ValueKey('main-shell-navigation-rail')))
          .width,
      closeTo(72, 0.1),
    );
    final railIconCenterX = tester
        .getCenter(svgIcon('assets/icon/library.svg'))
        .dx;
    final toggleRect = tester.getRect(
      find.byKey(const ValueKey('main-shell-sidebar-toggle')),
    );
    expect(toggleRect.center.dx, closeTo(railIconCenterX, 0.1));
    expect(
      tester
              .getRect(find.byKey(const ValueKey('main-shell-navigation-rail')))
              .bottom -
          toggleRect.bottom,
      closeTo(16, 0.1),
    );
    expect(find.byTooltip('展开侧边栏'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('main-shell-sidebar-toggle')));
    await tester.pumpAndSettle();

    expect(find.byTooltip('收起侧边栏'), findsOneWidget);
    expect(
      preferences.getBool(DesktopSidebarExpandedNotifier.storageKey),
      isTrue,
    );
  });

  testWidgets('展开时悬停高亮覆盖图标和文字，点击文字可切换', (tester) async {
    var selectedIndex = 0;
    await tester.pumpWidget(
      buildApp(onDestinationSelected: (index) => selectedIndex = index),
    );
    await tester.pumpAndSettle();
    final label = find.text('学习');
    final highlight = find.descendant(
      of: find.ancestor(
        of: label,
        matching: find.byType(NavigationItemHighlight),
      ),
      matching: find.byType(AnimatedContainer),
    );
    double opacity() {
      final container = tester.widget<AnimatedContainer>(highlight);
      return (container.decoration! as BoxDecoration).color!.a;
    }

    final area = tester.getRect(highlight);
    for (final content in [svgIcon('assets/icon/book-open.svg'), label]) {
      final rect = tester.getRect(content);
      expect(area.contains(rect.topLeft), isTrue);
      expect(area.contains(rect.bottomRight), isTrue);
    }
    expect(opacity(), 0);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(label));
    await tester.pump();
    expect(opacity(), greaterThan(0));

    await tester.tap(label);
    expect(selectedIndex, 1);
  });

  testWidgets('系统字号较大时侧栏变宽，不溢出', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(buildApp(onDestinationSelected: (_) {}));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester
          .getRect(find.byKey(const ValueKey('main-shell-navigation-rail')))
          .width,
      greaterThan(172),
    );
  });
}
