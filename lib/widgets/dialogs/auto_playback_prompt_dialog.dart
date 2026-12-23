/// 录音自动回听的首次询问弹窗，复述与跟读共用。
library;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// 询问是否开启自动回听，返回用户是否选择开启。
Future<bool> showAutoPlaybackPromptDialog({
  required BuildContext context,
  required String title,
  required String message,
}) async {
  final l10n = AppLocalizations.of(context)!;
  final colorScheme = Theme.of(context).colorScheme;
  final enabled = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        Row(
          children: [
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colorScheme.errorContainer,
                  foregroundColor: colorScheme.onErrorContainer,
                  side: BorderSide(
                    color: colorScheme.error.withValues(alpha: 0.3),
                  ),
                ),
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.retellAutoPlaybackKeepOff),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(l10n.retellAutoPlaybackEnable),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  return enabled ?? false;
}
