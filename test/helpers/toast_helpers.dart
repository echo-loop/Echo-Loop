/// toast 相关测试辅助。
library;

import 'package:echo_loop/widgets/app_toast.dart';
import 'package:flutter_test/flutter_test.dart';

/// 当前显示的应用 toast。
final Finder appToastFinder = find.byKey(appToastKey);

/// toast 在后续帧才挂入 Overlay，逐帧推进直到 [message] 出现。
Future<void> pumpUntilToast(WidgetTester tester, String message) async {
  final toast = find.descendant(
    of: appToastFinder,
    matching: find.text(message),
  );
  for (var i = 0; i < 40 && toast.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(toast, findsOneWidget);
}

/// 等 toast 自动关闭并清理内部定时器，避免残留到用例结束。
Future<void> dismissToasts(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 7));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
}
