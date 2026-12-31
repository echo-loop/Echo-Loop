/// 设置面板中的练习模式与挖空比例。
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/app_sliding_segmented_control.dart';
import '../../../widgets/common/setting_labeled_row.dart';
import '../domain/sentence_practice_mode.dart';
import 'sentence_practice_mode_hint.dart';
import 'sentence_practice_mode_labels.dart';

/// 只负责展示与回调，值由使用方的设置状态持有，因此可用于任意练习的设置面板。
class SentencePracticeModeSettings extends StatelessWidget {
  const SentencePracticeModeSettings({
    super.key,
    required this.mode,
    required this.blankRatioPercent,
    required this.onModeChanged,
    required this.onBlankRatioChanged,
  });

  final SentencePracticeMode mode;
  final int blankRatioPercent;
  final ValueChanged<SentencePracticeMode> onModeChanged;
  final ValueChanged<int> onBlankRatioChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w600,
    );
    final hintStyle = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(l10n.practiceModeTitle, style: titleStyle),
        const SizedBox(height: AppSpacing.s),
        AppSlidingSegmentedControl<SentencePracticeMode>(
          segments: [
            for (final option in SentencePracticeMode.values)
              AppSlidingSegment(
                key: ValueKey('practice-mode-${option.name}'),
                value: option,
                label: option.label(l10n),
                icon: option.icon,
              ),
          ],
          selected: mode,
          onSelected: (selected) {
            showPracticeModeSwitchHint(
              context,
              previous: mode,
              selected: selected,
            );
            onModeChanged(selected);
          },
          semanticsLabel: l10n.practiceModeTitle,
          iconPlacement: AppSlidingSegmentIconPlacement.top,
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(mode.description(l10n), style: hintStyle),
        if (mode.usesBlanks) ...[
          const SizedBox(height: AppSpacing.m),
          SettingLabeledRow(
            label: Text(l10n.dictationBlankRatio, style: titleStyle),
            trailing: Text(
              '$blankRatioPercent%',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Slider(
            key: const ValueKey('dictation-blank-ratio-slider'),
            value: blankRatioPercent.toDouble(),
            min: kBlankRatioPercentOptions.first.toDouble(),
            max: kBlankRatioPercentOptions.last.toDouble(),
            divisions: kBlankRatioPercentOptions.length - 1,
            label: '$blankRatioPercent%',
            onChanged: (value) {
              final percent = value.round();
              if (percent != blankRatioPercent) onBlankRatioChanged(percent);
            },
          ),
          Text(
            l10n.dictationBlankRatioHint(kMaxBlanksPerSentence),
            style: hintStyle,
          ),
        ],
      ],
    );
  }
}
