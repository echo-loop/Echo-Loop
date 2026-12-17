/// 纵向排列多个选项的对话框：主操作、次操作上下排列并占满宽度，取消放在最下方。
///
/// 适合有两个并列去向（如「同步并退出 / 直接退出」）的确认场景，比横排按钮更易区分主次。
library;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// 对话框中的一个选项。
class StackedChoice<T> {
  const StackedChoice({
    required this.label,
    required this.value,
    this.isPrimary = false,
  });

  final String label;
  final T value;

  /// 主操作使用填充按钮，其余使用描边按钮。
  final bool isPrimary;
}

/// 显示纵向选项对话框；点击取消或空白处返回 null。
Future<T?> showStackedChoiceDialog<T>({
  required BuildContext context,
  required String title,
  required String message,
  required List<StackedChoice<T>> choices,
  required String cancelLabel,
}) {
  return showDialog<T>(
    context: context,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      return Dialog(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.l,
              AppSpacing.l,
              AppSpacing.l,
              AppSpacing.s,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: AppSpacing.m),
                Text(message, style: theme.textTheme.bodyLarge),
                const SizedBox(height: AppSpacing.l),
                for (final choice in choices) ...[
                  if (choice.isPrimary)
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () =>
                          Navigator.pop(dialogContext, choice.value),
                      child: Text(choice.label),
                    )
                  else
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      onPressed: () =>
                          Navigator.pop(dialogContext, choice.value),
                      child: Text(choice.label),
                    ),
                  const SizedBox(height: AppSpacing.m),
                ],
                TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  child: Text(cancelLabel),
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
