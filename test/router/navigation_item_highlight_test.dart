import 'package:echo_loop/router/widgets/navigation_item_highlight.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('悬停和按下时高亮同时覆盖图标与文字，且不影响切换', (tester) async {
    var selectedIndex = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: NavigationBar(
            onDestinationSelected: (index) => selectedIndex = index,
            destinations: const [
              NavigationItemHighlight(
                child: NavigationDestination(
                  icon: Icon(Icons.home),
                  label: 'A',
                ),
              ),
              NavigationItemHighlight(
                child: NavigationDestination(
                  icon: Icon(Icons.star),
                  label: 'B',
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final highlight = find.descendant(
      of: find.byType(NavigationItemHighlight).last,
      matching: find.byType(AnimatedContainer),
    );
    double opacity() {
      final container = tester.widget<AnimatedContainer>(highlight);
      return (container.decoration! as BoxDecoration).color!.a;
    }

    expect(opacity(), 0);
    final area = tester.getRect(highlight);
    for (final content in [find.byIcon(Icons.star), find.text('B')]) {
      final rect = tester.getRect(content);
      expect(area.contains(rect.topLeft), isTrue);
      expect(area.contains(rect.bottomRight), isTrue);
    }

    // 悬停后 Tooltip 会出现同名文字，先取好坐标。
    final labelCenter = tester.getCenter(find.text('B'));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(labelCenter);
    await tester.pump();
    final hovered = opacity();
    expect(hovered, greaterThan(0));

    await mouse.down(labelCenter);
    await tester.pump();
    expect(opacity(), greaterThan(hovered));
    await mouse.up();
    await tester.pumpAndSettle();
    expect(selectedIndex, 1);

    await mouse.moveTo(Offset.zero);
    await tester.pumpAndSettle();
    expect(opacity(), 0);

    final touch = await tester.startGesture(labelCenter);
    await tester.pump();
    expect(opacity(), greaterThan(hovered));
    await touch.moveTo(Offset.zero);
    await tester.pump();
    expect(opacity(), 0);
    await touch.up();

    final rightClick = await tester.startGesture(
      labelCenter,
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryButton,
    );
    await tester.pump();
    expect(opacity(), lessThanOrEqualTo(hovered));
    await rightClick.up();
    await tester.pumpAndSettle();
  });

  testWidgets('包裹后导航项的语义信息保持不变', (tester) async {
    Future<String> semanticsOf({required bool wrapped}) async {
      Widget item(IconData icon, String label) {
        final destination = NavigationDestination(
          icon: Icon(icon),
          label: label,
        );
        return wrapped
            ? NavigationItemHighlight(child: destination)
            : destination;
      }

      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          home: Scaffold(
            bottomNavigationBar: NavigationBar(
              onDestinationSelected: (_) {},
              destinations: [item(Icons.home, 'A'), item(Icons.star, 'B')],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester
          .getSemantics(find.text('B'))
          .toStringDeep()
          .replaceAll(RegExp(r'#[0-9a-f]+'), '');
    }

    final original = await semanticsOf(wrapped: false);
    expect(await semanticsOf(wrapped: true), original);
  });
}
