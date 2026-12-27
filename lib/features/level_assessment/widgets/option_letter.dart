import 'package:flutter/material.dart';

/// 选项前的字母（A、B、C），答题页和题目示例共用。
class OptionLetter extends StatelessWidget {
  const OptionLetter({super.key, required this.index, this.isSelected = false});

  final int index;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: 28,
      height: 28,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: isSelected
            ? colors.primary
            : colors.primaryContainer.withValues(alpha: 0.5),
      ),
      child: Text(
        String.fromCharCode('A'.codeUnitAt(0) + index),
        // 圆圈大小固定，字母不随系统字号放大。
        textScaler: TextScaler.noScaling,
        style: theme.textTheme.labelLarge?.copyWith(
          color: isSelected ? colors.onPrimary : colors.onPrimaryContainer,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
