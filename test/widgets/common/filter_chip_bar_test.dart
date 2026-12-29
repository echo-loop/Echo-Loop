import 'package:echo_loop/widgets/common/filter_chip_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/test_app.dart';

void main() {
  final options = <FilterChipOption>[
    for (var index = 0; index < 12; index++)
      (id: 'tag-$index', name: 'Category $index', count: 3),
  ];

  Future<void> pumpBar(
    WidgetTester tester, {
    int collapsedLines = 1,
    Set<String> selectedIds = const {},
  }) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      createTestApp(
        Align(
          alignment: Alignment.topCenter,
          child: FilterChipBar(
            totalCount: 36,
            options: options,
            selectedIds: selectedIds,
            collapsedLines: collapsedLines,
            chipKeyPrefix: 'chip',
            onTap: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  double barHeight(WidgetTester tester) =>
      tester.getSize(find.byType(FilterChipBar)).height;

  testWidgets('收起时的行数可配置', (tester) async {
    await pumpBar(tester);
    expect(barHeight(tester), 48);
    await pumpBar(tester, collapsedLines: 2);
    expect(barHeight(tester), 96);
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
  });

  testWidgets('收起时优先显示已选项，放不下时箭头用主题色提示', (tester) async {
    await pumpBar(tester, selectedIds: {'tag-10'});
    expect(find.byKey(const ValueKey('chip-all')), findsOneWidget);
    expect(find.byKey(const ValueKey('chip-tag-10')), findsOneWidget);
    IconButton toggle() => tester.widget<IconButton>(find.byType(IconButton));
    expect(toggle().color, isNull);

    await pumpBar(
      tester,
      selectedIds: {'tag-7', 'tag-8', 'tag-9', 'tag-10', 'tag-11'},
    );
    expect(barHeight(tester), 48);
    expect(toggle().color, isNotNull);
    expect(tester.takeException(), isNull);
  });
}
