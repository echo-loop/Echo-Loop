import 'package:flutter/material.dart';

import 'lesson_scaffold.dart';

/// 引导各页底部的主按钮：高度一致，宽屏时限宽居中。
class LessonPrimaryButton extends StatelessWidget {
  const LessonPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: LessonScaffold.maxContentWidth,
      ),
      child: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        onPressed: onPressed,
        child: Text(label),
      ),
    ),
  );
}
