import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import 'option_letter.dart';

/// 正式答题前说明题型和规则，返回用户是否开始。
Future<bool> showAssessmentIntro(BuildContext context) async =>
    await showDialog<bool>(
      context: context,
      builder: (_) => const _AssessmentIntroDialog(),
    ) ??
    false;

class _AssessmentIntroDialog extends StatelessWidget {
  const _AssessmentIntroDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return AlertDialog(
      // 浅色下与页面卡片同为白色；深色沿用浮层默认的提亮底色。
      backgroundColor: theme.brightness == Brightness.light
          ? theme.colorScheme.surface
          : null,
      title: Text(
        l10n.levelAssessmentIntroTitle,
        textAlign: TextAlign.center,
        style: theme.textTheme.titleLarge?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      scrollable: true,
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.levelAssessmentIntroTime,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.l),
            _Step(
              icon: Icons.headphones_rounded,
              title: l10n.levelAssessmentIntroListen,
              detail: l10n.levelAssessmentIntroListenDetail,
            ),
            const SizedBox(height: AppSpacing.m),
            _Step(
              icon: Icons.checklist_rounded,
              title: l10n.levelAssessmentIntroAnswer,
              detail: l10n.levelAssessmentIntroAnswerDetail,
            ),
            const SizedBox(height: AppSpacing.l),
            const _Example(),
          ],
        ),
      ),
      actionsOverflowButtonSpacing: AppSpacing.xs,
      actions: [
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.levelAssessmentStart),
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.back),
          ),
        ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.title, required this.detail});

  final IconData icon;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: colors.primaryContainer,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 22, color: colors.onPrimaryContainer),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                detail,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// 仅供说明题型的示例，不能作答，也不来自题库。
class _Example extends StatelessWidget {
  const _Example();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.m),
      decoration: BoxDecoration(
        color: colors.primaryContainer.withValues(alpha: 0.3),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.levelAssessmentExampleLabel,
            style: theme.textTheme.labelMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s),
          Text(
            l10n.levelAssessmentExampleQuestion,
            style: theme.textTheme.titleSmall?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          for (final (index, option) in [
            l10n.levelAssessmentExampleOptionWalk,
            l10n.levelAssessmentExampleOptionBus,
            l10n.levelAssessmentExampleOptionCar,
          ].indexed)
            _ExampleOption(
              leading: OptionLetter(index: index),
              label: option,
            ),
          _ExampleOption(
            leading: Icon(
              Icons.help_outline_rounded,
              color: colors.onSurfaceVariant,
            ),
            label: l10n.levelAssessmentUnsure,
          ),
        ],
      ),
    );
  }
}

/// 示例选项：样式与答题页一致，每行一个，但更紧凑且不能点按。
class _ExampleOption extends StatelessWidget {
  const _ExampleOption({required this.leading, required this.label});

  final Widget leading;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.only(top: AppSpacing.s),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        children: [
          SizedBox(width: 28, height: 28, child: Center(child: leading)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
