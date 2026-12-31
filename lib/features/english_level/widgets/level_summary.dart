import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/english_level.dart';
import 'english_level_text.dart';
import 'level_graphics.dart';

/// 突出显示一个水平或范围：大字等级、说明和刻度。
///
/// 测评结果页和英语水平页共用。
class LevelSummary extends StatelessWidget {
  const LevelSummary({
    super.key,
    required this.title,
    required this.low,
    required this.high,
    this.note,
    this.footer,
  });

  final String title;
  final EnglishLevel low;
  final EnglishLevel high;

  /// 刻度下方的补充说明。
  final String? note;

  /// 卡片底部的操作区。
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final note = this.note;
    final footer = this.footer;
    final secondaryStyle = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.m,
          vertical: AppSpacing.l,
        ),
        child: Column(
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.s),
            Semantics(
              header: true,
              // 大字号下整体缩小，避免范围折成两行。
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  englishLevelRangeLabel(l10n, low, high),
                  key: const ValueKey('level_summary_label'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.displayMedium?.copyWith(
                    color: colors.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.xs),
            // 范围只说明已确认达到的低档，保持简短。
            Text(
              englishLevelDescription(l10n, low),
              textAlign: TextAlign.center,
              style: secondaryStyle,
            ),
            const SizedBox(height: AppSpacing.l),
            LevelScale(low: low, high: high),
            if (note != null) ...[
              const SizedBox(height: AppSpacing.m),
              Text(note, textAlign: TextAlign.center, style: secondaryStyle),
            ],
            if (footer != null) ...[
              const SizedBox(height: AppSpacing.l),
              footer,
            ],
          ],
        ),
      ),
    );
  }
}
