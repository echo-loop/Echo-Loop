import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../english_level/widgets/level_summary.dart';
import '../../guided_lesson/domain/guided_lesson_offer.dart';
import '../../guided_lesson/widgets/guided_lesson_offer_card.dart';
import '../domain/assessment_state.dart';
import 'assessment_page.dart';

/// 测评结果。结果在显示前已保存。
///
/// 需要精听引导时，开始引导是唯一的操作，完成后直接进入学习首页。
class ResultView extends StatelessWidget {
  const ResultView({
    super.key,
    required this.state,
    required this.guidedLesson,
    required this.onStartGuidedLesson,
    required this.onDone,
    required this.onContinue,
  });

  final ResultState state;
  final GuidedLessonOffer guidedLesson;
  final ValueChanged<GuidedLessonSession> onStartGuidedLesson;
  final VoidCallback onDone;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final guidedLesson = this.guidedLesson;
    return AssessmentPage(
      actions: switch (guidedLesson) {
        // 引导入口紧跟在结果下方，不放在底部。
        PreparingGuidedLesson() || GuidedLessonReady() => const [],
        NoGuidedLesson() => [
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
      },
      children: [
        LevelSummary(
          title: l10n.levelAssessmentResultTitle,
          low: state.low,
          high: state.high,
          note: state.isSelfRating
              ? l10n.englishLevelSourceSelfAssessment
              : state.canContinue && !guidedLesson.isPending
              ? l10n.levelAssessmentMoreAccurate
              : null,
        ),
        const SizedBox(height: AppSpacing.m),
        Text(
          l10n.levelAssessmentSavedNote,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        ...switch (guidedLesson) {
          PreparingGuidedLesson() => [
            const SizedBox(height: AppSpacing.xl),
            FilledButton.icon(
              onPressed: null,
              icon: const SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              label: Text(l10n.guidedLessonPreparing),
            ),
          ],
          GuidedLessonReady(:final session) => [
            const SizedBox(height: AppSpacing.xl),
            GuidedLessonOfferCard(onTap: () => onStartGuidedLesson(session)),
          ],
          NoGuidedLesson() => const <Widget>[],
        },
      ],
    );
  }
}
