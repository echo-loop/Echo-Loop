import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/guided_lesson_state.dart';

/// 底部的引导说明：当前第几步、要做什么；播放失败时改为提供重试。
class LessonCoach extends StatelessWidget {
  const LessonCoach({
    super.key,
    required this.state,
    required this.onFinish,
    required this.onRetryPlayback,
    required this.onContinueWithoutAudio,
  });

  final GuidedLessonState state;
  final VoidCallback onFinish;
  final VoidCallback onRetryPlayback;
  final VoidCallback onContinueWithoutAudio;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final (title, hint) = switch (state.step) {
      GuidedLessonStep.listen => (
        l10n.guidedLessonListenTitle,
        l10n.guidedLessonListenHint,
      ),
      GuidedLessonStep.playGroup => (
        l10n.guidedLessonGroupTitle,
        l10n.guidedLessonGroupHint,
      ),
      GuidedLessonStep.openGroupNote => (
        l10n.guidedLessonGroupNoteTitle,
        l10n.guidedLessonGroupNoteHint,
      ),
      GuidedLessonStep.openAnalysis => (
        l10n.guidedLessonAnalysisTitle,
        l10n.guidedLessonAnalysisHint,
      ),
      GuidedLessonStep.readAnalysis || GuidedLessonStep.completed => (
        l10n.guidedLessonReadTitle,
        l10n.guidedLessonReadHint,
      ),
    };
    final hasFailure = state.failedPlayback != null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StepProgress(current: state.step.index + 1),
        const SizedBox(height: AppSpacing.s),
        Semantics(
          liveRegion: true,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                hasFailure ? l10n.guidedLessonPlaybackFailed : title,
                style: theme.textTheme.titleMedium?.copyWith(
                  color: hasFailure ? colors.error : null,
                ),
              ),
              if (!hasFailure) ...[
                const SizedBox(height: AppSpacing.xs),
                Text(
                  hint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (hasFailure) ...[
          const SizedBox(height: AppSpacing.m),
          FilledButton.icon(
            onPressed: onRetryPlayback,
            icon: const Icon(Icons.refresh_rounded),
            label: Text(l10n.retry),
          ),
          const SizedBox(height: AppSpacing.s),
          TextButton(
            onPressed: onContinueWithoutAudio,
            child: Text(l10n.guidedLessonContinueWithoutAudio),
          ),
        ] else if (state.step == GuidedLessonStep.readAnalysis) ...[
          const SizedBox(height: AppSpacing.m),
          FilledButton(
            onPressed: onFinish,
            child: Text(l10n.guidedLessonUnderstood),
          ),
        ],
      ],
    );
  }
}

class _StepProgress extends StatelessWidget {
  const _StepProgress({required this.current});

  final int current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final total = GuidedLessonStep.actionCount;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (var step = 1; step <= total; step++) ...[
              if (step > 1) const SizedBox(width: AppSpacing.xs),
              Expanded(
                child: Container(
                  height: 4,
                  decoration: BoxDecoration(
                    color: step <= current
                        ? colors.primary
                        : colors.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: AppSpacing.s),
        Text(
          AppLocalizations.of(context)!.guidedLessonStepLabel(current, total),
          style: theme.textTheme.labelMedium?.copyWith(color: colors.primary),
        ),
      ],
    );
  }
}
