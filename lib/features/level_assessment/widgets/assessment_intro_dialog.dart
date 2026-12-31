import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/icon_text_row.dart';
import '../../english_level/widgets/level_dialog_layout.dart';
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
      insetPadding: LevelDialogLayout.insetPadding,
      title: Text(
        l10n.levelAssessmentIntroTitle,
        textAlign: TextAlign.center,
        style: theme.textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      scrollable: true,
      content: SizedBox(
        width: LevelDialogLayout.contentWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.schedule_rounded,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: AppSpacing.xs),
                Flexible(
                  child: Text(
                    l10n.levelAssessmentIntroTime,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.l),
            IconTextRow(
              icon: Icons.headphones_outlined,
              title: l10n.levelAssessmentIntroListen,
              body: l10n.levelAssessmentIntroListenDetail,
            ),
            const SizedBox(height: AppSpacing.l),
            IconTextRow(
              icon: Icons.checklist_rounded,
              title: l10n.levelAssessmentIntroAnswer,
              body: l10n.levelAssessmentIntroAnswerDetail,
              bodyColor: AppTheme.assessmentUnsureColor(theme.brightness),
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
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(50),
            ),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l10n.levelAssessmentStart),
          ),
        ),
        SizedBox(
          width: double.infinity,
          child: TextButton(
            style: TextButton.styleFrom(
              foregroundColor: theme.colorScheme.onSurfaceVariant,
            ),
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l10n.back),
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
    final unsureColor = AppTheme.assessmentUnsureColor(theme.brightness);
    return Container(
      padding: const EdgeInsets.all(AppSpacing.m),
      decoration: BoxDecoration(
        color: colors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            l10n.levelAssessmentExampleLabel,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s),
          Text(
            l10n.levelAssessmentExampleQuestion,
            style: theme.textTheme.titleMedium?.copyWith(
              color: colors.onSurface,
              fontWeight: FontWeight.w600,
            ),
          ),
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
            leading: CircleAvatar(
              radius: 14,
              backgroundColor: unsureColor.withValues(alpha: 0.14),
              foregroundColor: unsureColor,
              child: const Icon(Icons.help_outline_rounded, size: 18),
            ),
            label: l10n.levelAssessmentUnsure,
            accentColor: unsureColor,
          ),
        ],
      ),
    );
  }
}

/// 示例选项：每行一个，不带边框，避免看起来可以点按。
class _ExampleOption extends StatelessWidget {
  const _ExampleOption({
    required this.leading,
    required this.label,
    this.accentColor,
  });

  final Widget leading;
  final String label;

  /// 需要提醒用户留意的选项。
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: accentColor ?? theme.colorScheme.onSurface,
                fontWeight: accentColor == null ? null : FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
