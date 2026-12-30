import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/english_level.dart';
import 'choice_tile.dart';
import 'english_level_text.dart';
import 'level_dialog_layout.dart';
import 'level_graphics.dart';

/// 让用户自行选择水平，返回确认的等级；取消时返回 null。
Future<EnglishLevel?> showLevelPicker(
  BuildContext context, {
  EnglishLevel? initial,
}) => showDialog<EnglishLevel>(
  context: context,
  builder: (_) => _LevelPickerDialog(initial: initial),
);

class _LevelPickerDialog extends StatefulWidget {
  const _LevelPickerDialog({required this.initial});

  final EnglishLevel? initial;

  @override
  State<_LevelPickerDialog> createState() => _LevelPickerDialogState();
}

class _LevelPickerDialogState extends State<_LevelPickerDialog> {
  late EnglishLevel? _selected = widget.initial;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final selected = _selected;
    return AlertDialog(
      // 与题型说明弹窗一致：浅色为白色，深色沿用浮层默认的提亮底色。
      backgroundColor: theme.brightness == Brightness.light
          ? theme.colorScheme.surface
          : null,
      insetPadding: LevelDialogLayout.insetPadding,
      scrollable: true,
      // 内容底部留白会随内容滚走，改由按钮区顶部承担，保证滚动时选项不贴着按钮。
      contentPadding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      actionsPadding: const EdgeInsets.fromLTRB(24, AppSpacing.m, 24, 24),
      title: Text(l10n.englishLevelManualTitle),
      content: SizedBox(
        width: LevelDialogLayout.contentWidth,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              l10n.englishLevelManualHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.m),
            for (final level in EnglishLevel.values)
              ChoiceTile(
                leading: LevelBars(level: level),
                caption: level.label,
                label: englishLevelDescription(l10n, level),
                isSelected: selected == level,
                onTap: () => setState(() => _selected = level),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: selected == null
              ? null
              : () => Navigator.of(context).pop(selected),
          child: Text(l10n.confirm),
        ),
      ],
    );
  }
}
