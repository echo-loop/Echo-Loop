import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/icon_text_row.dart';
import 'lesson_primary_button.dart';
import 'lesson_scaffold.dart';

/// 引导完成：说明接下来用什么方法学习。
class LessonDoneView extends StatelessWidget {
  const LessonDoneView({super.key, required this.onClose});

  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return LessonScaffold(
      bottom: Padding(
        // 比贴底更高一些，方便看到和点按。
        padding: const EdgeInsets.only(bottom: AppSpacing.l),
        child: LessonPrimaryButton(
          label: l10n.guidedLessonStartJourney,
          onPressed: onClose,
        ),
      ),
      children: [
        const SizedBox(height: AppSpacing.l),
        ExcludeSemantics(
          child: Center(
            child: CircleAvatar(
              radius: 36,
              backgroundColor: colors.primaryContainer,
              foregroundColor: colors.onPrimaryContainer,
              child: const Icon(Icons.check_rounded, size: 32),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        Semantics(
          header: true,
          child: Text(
            l10n.guidedLessonDoneTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        Text(
          l10n.guidedLessonDoneMessage,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.m),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    l10n.guidedLessonMethodsTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpacing.l),
                IconTextRow(
                  icon: Icons.headphones_outlined,
                  title: l10n.guidedLessonMethodListenTitle,
                  body: l10n.guidedLessonMethodListenBody,
                ),
                const SizedBox(height: AppSpacing.l),
                IconTextRow(
                  icon: Icons.mic_none_rounded,
                  title: l10n.guidedLessonMethodSpeakTitle,
                  body: l10n.guidedLessonMethodSpeakBody,
                ),
                const SizedBox(height: AppSpacing.l),
                IconTextRow(
                  icon: Icons.event_repeat_outlined,
                  title: l10n.guidedLessonMethodReviewTitle,
                  body: l10n.guidedLessonMethodReviewBody,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        Text(
          l10n.guidedLessonDoneEncouragement,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
