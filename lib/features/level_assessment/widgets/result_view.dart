import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../english_level/widgets/level_summary.dart';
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
    return AssessmentPage(
      actions: [
        FilledButton(onPressed: onDone, child: Text(l10n.done)),
        if (state.canContinue)
          TextButton(
            onPressed: onContinue,
            child: Text(
              state.isSelfRating
                  ? l10n.levelAssessmentTestAnyway
                  : l10n.levelAssessmentContinue,
            ),
          ),
      ],
      children: [
        LevelSummary(
          title: l10n.levelAssessmentResultTitle,
          low: state.low,
          high: state.high,
          note: state.isSelfRating
              ? l10n.englishLevelSourceSelfAssessment
              : state.canContinue
              ? l10n.levelAssessmentMoreAccurate
              : null,
        ),
        const SizedBox(height: AppSpacing.s),
        Text(
          l10n.levelAssessmentSavedNote,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
