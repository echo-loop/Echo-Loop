import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

/// 单选项。选中状态同时用边框、底色和图标表示，不只依赖颜色。
class ChoiceTile extends StatelessWidget {
  const ChoiceTile({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.caption,
    this.leading,
    this.accentColor,
  });

  /// 左侧的装饰，例如选项字母或水平图示；提供时未选中不显示圆圈。
  final Widget? leading;

  /// 需要提醒用户留意的选项；未选中时只改变文字颜色，底色和边框保持不变，避免看起来像已选中。
  final Color? accentColor;

  /// 显示在 [label] 上方的简短标识，例如等级名称。
  final String? caption;
  final String label;
  final bool isSelected;

  /// 为 null 时不可选。
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isEnabled = onTap != null;
    final accentColor = this.accentColor;
    final foreground = isSelected
        ? colors.onPrimaryContainer
        : accentColor != null
        ? accentColor
        : isEnabled
        ? colors.onSurface
        : colors.onSurfaceVariant;
    final caption = this.caption;
    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s),
      child: MergeSemantics(
        child: Semantics(
          button: true,
          enabled: isEnabled,
          checked: isSelected,
          inMutuallyExclusiveGroup: true,
          child: Material(
            color: isSelected ? colors.primaryContainer : colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: isSelected ? colors.primary : colors.outlineVariant,
                width: isSelected ? 2 : 1,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 56),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.m,
                    vertical: 12,
                  ),
                  child: Row(
                    children: [
                      if (leading case final leading?) ...[
                        SizedBox(width: 28, child: Center(child: leading)),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (caption != null)
                              Text(
                                caption,
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: foreground,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            Text(
                              label,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: foreground,
                                fontWeight: accentColor == null
                                    ? null
                                    : FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: AppSpacing.s),
                      // 始终占位，选中时文字不会重新换行。
                      Icon(
                        isSelected
                            ? Icons.check_circle_rounded
                            : Icons.circle_outlined,
                        color: isSelected
                            ? colors.primary
                            : leading == null
                            ? colors.outlineVariant
                            : Colors.transparent,
                        size: 22,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
