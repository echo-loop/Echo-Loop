import 'package:echo_loop/widgets/common/app_sliding_segmented_control.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

enum _Option { first, second, third }

Widget _host({
  required _Option selected,
  required ValueChanged<_Option> onSelected,
  AppSlidingSegmentIconPlacement iconPlacement =
      AppSlidingSegmentIconPlacement.leading,
}) => MaterialApp(
  home: Scaffold(
    body: Center(
      child: SizedBox(
        width: 360,
        child: AppSlidingSegmentedControl<_Option>(
          semanticsLabel: '选项',
          iconPlacement: iconPlacement,
          segments: const [
            AppSlidingSegment(
              key: Key('segment-first'),
              value: _Option.first,
              label: 'A',
              icon: Icons.bolt_rounded,
            ),
            AppSlidingSegment(
              key: Key('segment-second'),
              value: _Option.second,
              label: 'A much longer label',
            ),
            AppSlidingSegment(
              key: Key('segment-third'),
              value: _Option.third,
              label: 'C',
            ),
          ],
          selected: selected,
          onSelected: onSelected,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('点击未选中的分段回调新值，点击已选中的分段不回调', (tester) async {
    final selections = <_Option>[];
    await tester.pumpWidget(
      _host(selected: _Option.first, onSelected: selections.add),
    );

    await tester.tap(find.byKey(const Key('segment-first')));
    await tester.tap(find.byKey(const Key('segment-third')));

    expect(selections, [_Option.third]);
  });

  testWidgets('分段宽度随文案变化，选中块滑到新选中的分段', (tester) async {
    await tester.pumpWidget(_host(selected: _Option.first, onSelected: (_) {}));
    final first = tester.getRect(find.byKey(const Key('segment-first')));
    final second = tester.getRect(find.byKey(const Key('segment-second')));
    expect(second.width, greaterThan(first.width));
    expect(first.height, 40);

    final thumb = find.byType(AnimatedPositioned);
    expect(tester.getRect(thumb), first);

    await tester.pumpWidget(
      _host(selected: _Option.second, onSelected: (_) {}),
    );
    await tester.pump(const Duration(milliseconds: 100));
    final midway = tester.getRect(thumb);
    expect(midway.left, greaterThan(first.left));
    expect(midway.left, lessThan(second.left));

    await tester.pumpAndSettle();
    expect(tester.getRect(thumb), second);
  });

  testWidgets('图标在上时各段同一行，图标位于文案上方', (tester) async {
    await tester.pumpWidget(
      _host(
        selected: _Option.first,
        onSelected: (_) {},
        iconPlacement: AppSlidingSegmentIconPlacement.top,
      ),
    );

    final first = tester.getRect(find.byKey(const Key('segment-first')));
    final second = tester.getRect(find.byKey(const Key('segment-second')));
    final third = tester.getRect(find.byKey(const Key('segment-third')));
    expect(second.top, first.top);
    expect(third.top, first.top);
    expect(first.height, 60);
    expect(
      tester.getCenter(find.byIcon(Icons.bolt_rounded)).dy,
      lessThan(tester.getCenter(find.text('A')).dy),
    );
  });

  testWidgets('选中状态通过无障碍语义暴露', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(_host(selected: _Option.third, onSelected: (_) {}));

    expect(
      tester.getSemantics(find.byKey(const Key('segment-third'))),
      matchesSemantics(
        label: 'C',
        isButton: true,
        hasSelectedState: true,
        isSelected: true,
        isInMutuallyExclusiveGroup: true,
        hasTapAction: true,
        hasFocusAction: true,
        isFocusable: true,
        hasEnabledState: false,
      ),
    );
    semantics.dispose();
  });
}
