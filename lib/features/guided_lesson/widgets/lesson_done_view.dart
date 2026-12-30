import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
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
      bottom: FilledButton(onPressed: onClose, child: Text(l10n.done)),
      children: [
        const SizedBox(height: AppSpacing.l),
        ExcludeSemantics(
          child: Center(
            child: CircleAvatar(
              radius: 32,
              backgroundColor: colors.primaryContainer,
              foregroundColor: colors.onPrimaryContainer,
              child: const Icon(Icons.check_rounded, size: 36),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.m),
        Semantics(
          header: true,
          child: Text(
            l10n.guidedLessonDoneTitle,
            textAlign: TextAlign.center,
            style: theme.textTheme.headlineSmall,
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
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
            child: Column(
              children: [
                _Method(
                  icon: Icons.headphones_rounded,
                  title: l10n.guidedLessonMethodListenTitle,
                  body: l10n.guidedLessonMethodListenBody,
                ),
                _Method(
                  icon: Icons.record_voice_over_rounded,
                  title: l10n.guidedLessonMethodSpeakTitle,
                  body: l10n.guidedLessonMethodSpeakBody,
                ),
                _Method(
                  icon: Icons.event_repeat_rounded,
                  title: l10n.guidedLessonMethodReviewTitle,
                  body: l10n.guidedLessonMethodReviewBody,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        Text(
          l10n.guidedLessonDonePromise,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge,
        ),
      ],
    );
  }
}

class _Method extends StatelessWidget {
  const _Method({required this.icon, required this.title, required this.body});

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon, color: Theme.of(context).colorScheme.primary),
    title: Text(title),
    subtitle: Text(body),
  );
}
