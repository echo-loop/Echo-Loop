import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

/// 测评各步骤共用的版式：内容可滚动，操作按钮固定在底部。
class AssessmentPage extends StatelessWidget {
  const AssessmentPage({
    super.key,
    required this.children,
    required this.actions,
  });

  final List<Widget> children;

  /// 从上到下排列，主按钮放在第一个。
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(AppSpacing.m),
                children: children,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.m,
                AppSpacing.s,
                AppSpacing.m,
                AppSpacing.m,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, action) in actions.indexed) ...[
                    if (index > 0) const SizedBox(height: AppSpacing.s),
                    action,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
