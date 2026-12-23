import 'package:echo_loop/widgets/common/download_progress_ring.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget buildRing(double? progress) => MaterialApp(
    home: Center(
      child: DownloadProgressRing(progress: progress, color: Colors.blue),
    ),
  );

  double turns(WidgetTester tester) => tester
      .widget<RotationTransition>(
        find.descendant(
          of: find.byType(DownloadProgressRing),
          matching: find.byType(RotationTransition),
        ),
      )
      .turns
      .value;

  CircularProgressIndicator indicator(WidgetTester tester) =>
      tester.widget(find.byType(CircularProgressIndicator));

  testWidgets('进度不变时进度环仍持续旋转，弧长保持当前进度', (tester) async {
    await tester.pumpWidget(buildRing(0.42));
    await tester.pump(const Duration(milliseconds: 100));
    final before = turns(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(turns(tester), isNot(before));
    expect(indicator(tester).value, 0.42);
  });

  testWidgets('进度为 0 或 1 时弧长仍能看出旋转，读屏保留真实进度', (tester) async {
    await tester.pumpWidget(buildRing(0));
    expect(indicator(tester).value, greaterThan(0));
    expect(indicator(tester).semanticsValue, '0%');

    await tester.pumpWidget(buildRing(1));
    expect(indicator(tester).value, lessThan(1));
    expect(indicator(tester).semanticsValue, '100%');
  });

  testWidgets('进度从未知变为已知后开始旋转', (tester) async {
    await tester.pumpWidget(buildRing(-1));
    expect(indicator(tester).value, isNull);

    await tester.pumpWidget(buildRing(0.3));
    await tester.pump(const Duration(milliseconds: 100));
    final before = turns(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(turns(tester), isNot(before));
  });
}
