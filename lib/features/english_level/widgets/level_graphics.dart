import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../domain/english_level.dart';

/// 用由低到高的五根柱子表示听力水平，Pre-A1 时全部为空。
class LevelBars extends StatelessWidget {
  const LevelBars({super.key, required this.level});

  final EnglishLevel level;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final barCount = EnglishLevel.values.length - 1;
    return ExcludeSemantics(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (var i = 0; i < barCount; i++)
            Container(
              width: 4,
              height: 6.0 + i * 3.5,
              margin: EdgeInsets.only(left: i == 0 ? 0 : 2),
              decoration: BoxDecoration(
                color: i < level.index ? colors.primary : colors.outlineVariant,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
        ],
      ),
    );
  }
}

/// 从 Pre-A1 到 C1+ 的刻度，突出 [low] 到 [high]。
class LevelScale extends StatelessWidget {
  const LevelScale({super.key, required this.low, required this.high});

  final EnglishLevel low;
  final EnglishLevel high;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final textScaler = MediaQuery.textScalerOf(context)
        .clamp(maxScaleFactor: 1.2);
    // 上方已有文字结果，刻度只作图示。
    return ExcludeSemantics(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final level in EnglishLevel.values) ...[
            if (level.index > 0) const SizedBox(width: AppSpacing.xs),
            Expanded(child: _buildSegment(theme, textScaler, level)),
          ],
        ],
      ),
    );
  }

  Widget _buildSegment(
    ThemeData theme,
    TextScaler textScaler,
    EnglishLevel level,
  ) {
    final colors = theme.colorScheme;
    final isInRange = level.index >= low.index && level.index <= high.index;
    return Column(
      children: [
        Container(
          height: 8,
          decoration: BoxDecoration(
            color: isInRange
                ? colors.primary
                : level.index < low.index
                ? colors.primary.withValues(alpha: 0.3)
                : AppTheme.progressTrackColor(theme.brightness),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            level.label,
            // 六档并排，空间有限，限制放大以保持字号一致。
            textScaler: textScaler,
            style: theme.textTheme.bodySmall?.copyWith(
              color: isInRange ? colors.primary : colors.onSurfaceVariant,
              fontWeight: isInRange ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ),
      ],
    );
  }
}
