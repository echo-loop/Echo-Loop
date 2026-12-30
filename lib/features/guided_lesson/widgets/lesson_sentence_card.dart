import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/subtitle_text_prefs_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/sense_group_timing.dart';
import '../../../widgets/practice/sense_group_text.dart';
import '../domain/guided_lesson.dart';
import '../domain/guided_lesson_state.dart';

/// 句子卡片：先显示整句，听过后拆成可点击的意群；下方是播放按钮。
class LessonSentenceCard extends ConsumerWidget {
  const LessonSentenceCard({
    super.key,
    required this.lesson,
    required this.state,
    required this.onPlaySentence,
    required this.onTapGroup,
  });

  final GuidedLesson lesson;
  final GuidedLessonState state;
  final VoidCallback onPlaySentence;
  final ValueChanged<int> onTapGroup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final playback = state.playback;
    final isPlayingSentence = playback is SentencePlayback;
    final textStyle = theme.textTheme.bodyLarge?.copyWith(
      height: subtitleBodyLineHeight,
      letterSpacing: 0,
    );
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (state.canTapGroups)
              SenseGroupText(
                chunks: [for (final group in lesson.senseGroups) group.text],
                timings: [
                  for (final group in lesson.senseGroups)
                    SenseGroupTiming(start: group.start, end: group.end),
                ],
                playingGroupIndex: playback is GroupPlayback
                    ? playback.index
                    : null,
                // 还没点过时，框出建议先听的一组。
                selectedGroupIndex:
                    state.selectedGroup ?? lesson.suggestedGroupIndex,
                playedGroupIndices: state.playedGroups,
                onTapGroup: onTapGroup,
              )
            else
              Text(
                lesson.text,
                style: textStyle == null
                    ? null
                    : ref.watch(subtitleTextPrefsProvider).applyTo(textStyle),
              ),
            const SizedBox(height: AppSpacing.m),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: LessonActionButton(
                label: l10n.guidedLessonPlaySentence,
                icon: isPlayingSentence
                    ? Icons.graphic_eq_rounded
                    : Icons.play_arrow_rounded,
                isTarget: state.step == GuidedLessonStep.listen,
                onPressed: isPlayingSentence ? null : onPlaySentence,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 引导中的操作按钮；[isTarget] 表示当前步骤要点它。
class LessonActionButton extends StatelessWidget {
  const LessonActionButton({
    super.key,
    required this.label,
    required this.icon,
    required this.isTarget,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final bool isTarget;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => isTarget
      ? FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        )
      : OutlinedButton.icon(
          onPressed: onPressed,
          icon: Icon(icon),
          label: Text(label),
        );
}
