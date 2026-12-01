import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:echo_loop/widgets/dialogs/completion_dialog_parts.dart';
import 'package:echo_loop/widgets/dialogs/step_complete_dialog.dart';

import '../helpers/test_app.dart';

void main() {
  group('StepCompleteDialog', () {
    /// 非末步骤：完成后统一回计划页，只有「完成」按钮
    testWidgets('非末步骤 — 显示步骤进度、内容、单个完成按钮（无继续）', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showStepCompleteDialog(
                  context: context,
                  title: 'Listening sentence by sentence Complete',
                  contentBody: const Text('All 10 sentences'),
                  stepIndex: 0,
                  totalSteps: 4,
                  stageName: 'First Round',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 300));

      // 验证标题和步骤进度
      expect(
        find.text('Listening sentence by sentence Complete'),
        findsOneWidget,
      );
      expect(find.text('Stage 1/4 (First Round)'), findsOneWidget);
      expect(find.text('All 10 sentences'), findsOneWidget);

      // 难度选择器已移除
      expect(find.text('How difficult was this?'), findsNothing);
      expect(find.text('Very Easy'), findsNothing);
      expect(find.text('Hard'), findsNothing);

      // 只有「完成」按钮，不再提供「继续」自动进入下一步
      expect(find.widgetWithText(FilledButton, 'Done'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);

      // 右上角关闭按钮
      expect(find.byIcon(Icons.close), findsOneWidget);
      final animation = tester.widget<LottieBuilder>(
        find.byKey(const Key('completion-dialog-done-check')),
      );
      expect(animation.repeat, isTrue);
      expect(animation.animate, isTrue);
      expect(
        tester.getSize(find.byKey(const Key('completion-dialog-done-check'))),
        const Size(160, 160),
      );
    });

    testWidgets('非末步骤 — 点击"完成"返回 back', (tester) async {
      StepCompleteResult? result;

      await tester.pumpWidget(
        createTestApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showStepCompleteDialog(
                  context: context,
                  title: 'Listening sentence by sentence Complete',
                  stepIndex: 0,
                  totalSteps: 4,
                  stageName: 'First Round',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Done'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(result, isNotNull);
      expect(result!.action, StepCompleteAction.back);
    });

    testWidgets('右上角关闭按钮返回 null', (tester) async {
      StepCompleteResult? result = const (action: StepCompleteAction.back);

      await tester.pumpWidget(
        createTestApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showStepCompleteDialog(
                  context: context,
                  title: 'Test',
                  stepIndex: 0,
                  totalSteps: 2,
                  stageName: 'First Round',
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump(const Duration(milliseconds: 300));

      expect(result, isNull);
    });

    /// 末步骤（没有下一步）
    testWidgets('末步骤 — 显示"完成复习"按钮', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () {
                showStepCompleteDialog(
                  context: context,
                  title: 'Retell Complete',
                  stepIndex: 3,
                  totalSteps: 4,
                  stageName: 'Intensive Listening',
                  isLastStep: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Stage 4/4 (Intensive Listening)'), findsOneWidget);
      expect(find.text('Review Complete'), findsOneWidget);
      expect(find.text('Done'), findsNothing);
    });

    testWidgets('末步骤 — 点击"完成复习"返回 back', (tester) async {
      StepCompleteResult? result;

      await tester.pumpWidget(
        createTestApp(
          Builder(
            builder: (context) => ElevatedButton(
              onPressed: () async {
                result = await showStepCompleteDialog(
                  context: context,
                  title: 'Retell Complete',
                  stepIndex: 3,
                  totalSteps: 4,
                  stageName: 'Intensive Listening',
                  isLastStep: true,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pump(const Duration(milliseconds: 300));

      await tester.tap(find.text('Review Complete'));
      await tester.pump(const Duration(milliseconds: 300));

      expect(result, isNotNull);
      expect(result!.action, StepCompleteAction.back);
    });

    testWidgets('宽屏下卡片宽度有上限，不随窗口无限拉宽', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        createTestApp(
          Builder(
            builder: (context) => StepCompleteDialog(
              onResult: (_) {},
              title: 'Listening sentence by sentence Complete',
              nextStepName: 'Listen & Repeat',
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(
        tester.getSize(find.byType(CompletionHeroHeader)).width,
        kCompletionDialogConstraints.maxWidth,
      );
    });
  });
}
