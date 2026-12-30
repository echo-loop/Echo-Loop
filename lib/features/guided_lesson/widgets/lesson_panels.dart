import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/subtitle_text_prefs_provider.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/practice/sentence_analysis_content.dart';
import '../domain/guided_lesson.dart';

/// 一个意群的意思、用法和例句。
class SenseGroupNotePanel extends ConsumerWidget {
  const SenseGroupNotePanel({super.key, required this.group});

  final LessonSenseGroup group;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final prefs = ref.watch(subtitleTextPrefsProvider);
    final body = prefs.applyTo(
      (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
        color: colors.onSurfaceVariant,
        height: 1.6,
        letterSpacing: 0,
      ),
    );
    final strong = body.copyWith(
      color: colors.onSurface,
      fontWeight: FontWeight.w500,
    );
    return _Panel(
      children: [
        Text(group.text, style: strong.copyWith(color: colors.primary)),
        const SizedBox(height: AppSpacing.xs),
        Text(group.meaning, style: strong),
        const SizedBox(height: AppSpacing.s),
        // 反引号只用于标出英文，这里的正文较短，不需要再高亮。
        Text(group.note.replaceAll('`', ''), style: body),
        const SizedBox(height: AppSpacing.m),
        Text(
          AppLocalizations.of(context)!.guidedLessonExample,
          style: theme.textTheme.labelMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(group.example, style: strong),
        Text(group.exampleTranslation, style: body),
      ],
    );
  }
}

/// 整句翻译和解析，解析部分与正式的句子讲解页一致。
class LessonAnalysisPanel extends ConsumerWidget {
  const LessonAnalysisPanel({super.key, required this.lesson});

  final GuidedLesson lesson;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final prefs = ref.watch(subtitleTextPrefsProvider);
    return _Panel(
      children: [
        Text(
          lesson.translation,
          style: prefs.applyTo(
            (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
              height: 1.6,
              letterSpacing: 0,
            ),
          ),
        ),
        const Divider(height: AppSpacing.l),
        SentenceAnalysisContent(analysis: lesson.analysis, textPrefs: prefs),
      ],
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(AppSpacing.m),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }
}
