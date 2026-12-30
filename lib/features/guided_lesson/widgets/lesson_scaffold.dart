import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

/// 引导各页共用的版式：内容可滚动，说明与操作固定在底部。
///
/// 字号放大或窗口较矮时，底部区域最多占一半高度并可单独滚动，保证内容仍可见。
class LessonScaffold extends StatelessWidget {
  const LessonScaffold({
    super.key,
    required this.children,
    required this.bottom,
  });

  static const maxContentWidth = 600.0;

  final List<Widget> children;
  final Widget bottom;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.m),
              child: _Centered(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ),
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: constraints.maxHeight / 2),
            child: Material(
              color: colors.surfaceContainerLow,
              shape: Border(top: BorderSide(color: colors.outlineVariant)),
              child: SafeArea(
                top: false,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.m),
                  child: _Centered(child: bottom),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Centered extends StatelessWidget {
  const _Centered({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Center(
    heightFactor: 1,
    child: ConstrainedBox(
      constraints: const BoxConstraints(
        maxWidth: LessonScaffold.maxContentWidth,
      ),
      child: SizedBox(width: double.infinity, child: child),
    ),
  );
}
