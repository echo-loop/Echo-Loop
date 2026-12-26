import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../english_level/widgets/choice_tile.dart';
import '../domain/assessment_question.dart';
import '../domain/assessment_state.dart';
import 'assessment_page.dart';

/// 答题界面，包括加载中与加载失败。不显示对错、等级和进度。
class QuestionView extends StatelessWidget {
  const QuestionView({
    super.key,
    required this.state,
    required this.onPlay,
    required this.onSelect,
    required this.onSubmit,
    required this.onRetry,
  });

  final AnsweringState state;
  final VoidCallback onPlay;
  final ValueChanged<int> onSelect;
  final VoidCallback onSubmit;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final question = state.question;
    final Widget content;
    if (state.hasLoadError) {
      content = _LoadError(onRetry: onRetry);
    } else if (question == null) {
      content = Center(
        child: CircularProgressIndicator(
          semanticsLabel: l10n.levelAssessmentLoading,
        ),
      );
    } else {
      content = KeyedSubtree(
        key: ValueKey(question.id),
        child: _buildQuestion(context, l10n, question),
      );
    }
    return AnimatedSwitcher(
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      child: content,
    );
  }

  Widget _buildQuestion(
    BuildContext context,
    AppLocalizations l10n,
    AssessmentQuestion question,
  ) {
    final theme = Theme.of(context);
    void Function()? select(int option) =>
        state.canAnswer ? () => onSelect(option) : null;
    return AssessmentPage(
      actions: [
        FilledButton(
          onPressed: state.selectedOption == null ? null : onSubmit,
          child: Text(l10n.levelAssessmentNext),
        ),
      ],
      children: [
        const SizedBox(height: AppSpacing.s),
        _AudioControl(state: state, onPlay: onPlay),
        const SizedBox(height: AppSpacing.l),
        Semantics(
          header: true,
          child: Text(
            question.text,
            style: theme.textTheme.titleLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        for (final (index, option) in question.options.indexed)
          ChoiceTile(
            label: option,
            isSelected: state.selectedOption == index,
            onTap: select(index),
          ),
        ChoiceTile(
          label: l10n.levelAssessmentUnsure,
          isSelected: state.selectedOption == AnsweringState.unsureOption,
          onTap: select(AnsweringState.unsureOption),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          state.canAnswer
              ? l10n.levelAssessmentUnsureHint
              : l10n.levelAssessmentListenFirst,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _AudioControl extends StatelessWidget {
  const _AudioControl({required this.state, required this.onPlay});

  final AnsweringState state;
  final VoidCallback onPlay;

  static const _buttonSize = 88.0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final label = state.isPlaying
        ? l10n.levelAssessmentPlaying
        : state.remainingPlays == 0
        ? l10n.levelAssessmentPlaysUsed
        : l10n.levelAssessmentPlaysLeft(state.remainingPlays);
    final icon = state.isPlaying
        ? Icons.graphic_eq_rounded
        : state.remainingPlays == AnsweringState.maxPlays
        ? Icons.play_arrow_rounded
        : Icons.replay_rounded;
    return Column(
      children: [
        SizedBox.square(
          dimension: _buttonSize,
          child: IconButton.filled(
            onPressed: state.canPlay ? onPlay : null,
            tooltip: l10n.levelAssessmentPlay,
            iconSize: 44,
            // 播放中仍用主色，与次数用完后的停用状态区分。
            style: IconButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              disabledBackgroundColor: state.isPlaying ? colors.primary : null,
              disabledForegroundColor: state.isPlaying
                  ? colors.onPrimary
                  : null,
            ),
            icon: Icon(icon),
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        Semantics(
          liveRegion: true,
          child: Text(
            state.hasPlaybackError ? l10n.levelAssessmentPlaybackFailed : label,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: state.hasPlaybackError
                  ? colors.error
                  : colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(AppSpacing.l),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 48,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: AppSpacing.m),
            Text(
              l10n.levelAssessmentLoadFailed,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: AppSpacing.m),
            FilledButton(onPressed: onRetry, child: Text(l10n.retry)),
          ],
        ),
      ),
    );
  }
}
