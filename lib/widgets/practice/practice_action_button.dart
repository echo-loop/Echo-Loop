/// 练习页正文下方的操作按钮（听不太懂、检查、下一句等）。
library;

import 'package:flutter/material.dart';

/// 胶囊形、图标在前的操作按钮，统一各练习视图的字号、字重与内边距。
///
/// 不固定高度：最小 48dp，大字号下随文字增高，避免文字被裁切。
class PracticeActionButton extends StatelessWidget {
  const PracticeActionButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
    this.iconSize = 18,
    this.minWidth = 0,
    this.focusNode,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  /// 主操作为实色填充，其余为浅色填充。
  final bool isPrimary;
  final double iconSize;

  /// 并排按钮可设相同的最小宽度，文字变化时位置不跳动。
  final double minWidth;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final labelStyle = theme.textTheme.titleSmall;
    final style = FilledButton.styleFrom(
      shape: const StadiumBorder(),
      padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 12),
      minimumSize: Size(minWidth, 48),
    );
    final child = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: iconSize),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            style: isPrimary
                ? labelStyle?.copyWith(color: theme.colorScheme.onPrimary)
                : labelStyle,
          ),
        ),
      ],
    );
    return isPrimary
        ? FilledButton(
            focusNode: focusNode,
            onPressed: onPressed,
            style: style,
            child: child,
          )
        : FilledButton.tonal(
            focusNode: focusNode,
            onPressed: onPressed,
            style: style,
            child: child,
          );
  }
}
