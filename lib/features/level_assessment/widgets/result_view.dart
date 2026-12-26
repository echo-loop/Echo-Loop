import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../english_level/widgets/english_level_text.dart';
import '../domain/assessment_engine.dart';
import '../domain/assessment_state.dart';
import 'assessment_page.dart';

/// 测评结果。结果在显示前已保存。
class ResultView extends StatelessWidget {
  const ResultView({
    super.key,
    required this.state,
    required this.onDone,
    required this.onContinue,
  });

  final ResultState state;
  final VoidCallback onDone;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final confidence = state.confidence;
    final isTentative = confidence == AssessmentConfidence.evaluating;
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: colors.onSurfaceVariant,
    );
    return AssessmentPage(
      actions: [
        FilledButton(onPressed: onDone, child: Text(l10n.done)),
        if (state.canContinue)
          TextButton(
            onPressed: onContinue,
            child: Text(
              confidence == null
                  ? l10n.levelAssessmentTestAnyway
                  : l10n.levelAssessmentContinue,
            ),
          ),
      ],
      children: [
        const SizedBox(height: AppSpacing.l),
        Text(
          l10n.levelAssessmentResultTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        Semantics(
          header: true,
          child: Text(
            englishLevelRangeLabel(l10n, state.low, state.high),
            textAlign: TextAlign.center,
            style: theme.textTheme.displayMedium?.copyWith(
              color: colors.primary,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        Text(
          switch (confidence) {
            null => l10n.englishLevelSourceSelfAssessment,
            AssessmentConfidence.evaluating =>
              l10n.levelAssessmentConfidenceTentative,
            AssessmentConfidence.high => l10n.levelAssessmentConfidenceHigh,
            AssessmentConfidence.veryHigh =>
              l10n.levelAssessmentConfidenceVeryHigh,
          },
          textAlign: TextAlign.center,
          style: secondary,
        ),
        const SizedBox(height: AppSpacing.l),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (index, level) in {
                  state.low,
                  state.high,
                }.indexed) ...[
                  if (index > 0) const SizedBox(height: AppSpacing.m),
                  Text(
                    level.label,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    englishLevelDescription(l10n, level),
                    style: theme.textTheme.bodyLarge,
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        if (isTentative) ...[
          Text(
            l10n.levelAssessmentTentativeNote,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: AppSpacing.s),
        ],
        Text(
          l10n.levelAssessmentSavedNote,
          textAlign: TextAlign.center,
          style: secondary,
        ),
      ],
    );
  }
}
