import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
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

  testWidgets('图标在上、文字在下并居中，侧栏占满高度', (tester) async {
    await tester.pumpWidget(buildApp(onDestinationSelected: (_) {}));
    await tester.pumpAndSettle();

    final rail = tester.getRect(
      find.byKey(const ValueKey('main-shell-navigation-rail')),
    );
    expect(rail.width, closeTo(80, 0.1));
    expect(rail.height, tester.getSize(find.byType(Scaffold)).height);
    for (final (asset, label) in [
      ('library', '资源库'),
      ('book-open', '学习'),
      ('bookmark', '收藏'),
      ('account-round', '我的'),
    ]) {
      final icon = tester.getRect(svgIcon('assets/icon/$asset.svg'));
      final text = tester.getRect(find.text(label));
      expect(text.top, greaterThanOrEqualTo(icon.bottom));
      expect(icon.center.dx, closeTo(rail.center.dx, 0.1));
      expect(text.center.dx, closeTo(rail.center.dx, 0.1));
    }
  });

  testWidgets('悬停高亮覆盖图标和文字，点击文字可切换', (tester) async {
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

  testWidgets('系统字号较大且窗口较矮时侧栏变宽并可滚动，不溢出', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(buildApp(onDestinationSelected: (_) {}));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      tester
          .getRect(find.byKey(const ValueKey('main-shell-navigation-rail')))
          .width,
      greaterThan(80),
    );
  });
}
