import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/english_level.dart';
import 'english_level_text.dart';
import 'level_graphics.dart';

/// 突出显示一个水平或范围：大字等级、刻度和每一级的说明。
///
/// 测评结果页和英语水平页共用。
class LevelSummary extends StatelessWidget {
  const LevelSummary({
    super.key,
    required this.title,
    required this.low,
    required this.high,
    this.note,
  });

  final String title;
  final EnglishLevel low;
  final EnglishLevel high;

  /// 刻度下方的补充说明。
  final String? note;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final note = this.note;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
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
                const SizedBox(height: AppSpacing.l),
                LevelScale(low: low, high: high),
                if (note != null) ...[
                  const SizedBox(height: AppSpacing.m),
                  Text(
                    note,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        for (final level in {low, high})
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s),
            child: _buildDescription(theme, l10n, level),
          ),
      ],
    );
  }

  Widget _buildDescription(
    ThemeData theme,
    AppLocalizations l10n,
    EnglishLevel level,
  ) => Card(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.m),
      child: Row(
        children: [
          LevelBars(level: level),
          const SizedBox(width: AppSpacing.m),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (low != high)
                  Text(
                    level.label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                Text(
                  englishLevelDescription(l10n, level),
                  style: theme.textTheme.bodyLarge,
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
