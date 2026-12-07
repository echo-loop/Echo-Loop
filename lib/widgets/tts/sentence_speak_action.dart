import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/sign_in_required_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../providers/pronunciation/pronunciation_providers.dart';
import '../../services/pronunciation/local_audio_clip_player.dart';

Future<AudioPlaybackResult> speakTextFromUi({
  required BuildContext context,
  required WidgetRef ref,
  required String text,
  String? key,
}) async {
  final l10n = AppLocalizations.of(context);
  if (!await ensureSignedInForAction(
    context: context,
    ref: ref,
    title: l10n?.pronunciationSignInRequiredTitle ?? 'Sign in to play audio',
    message:
        l10n?.pronunciationSignInRequiredMessage ??
        'Please sign in to play word or sentence audio.',
  )) {
    return AudioPlaybackResult.cancelled;
  }
  final result = await ref
      .read(textPlaybackProvider.notifier)
      .speakWithResult(text, key: key);
  if (result == AudioPlaybackResult.failed && context.mounted && l10n != null) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.playbackFailedTitle),
        content: Text(l10n.playbackFailedMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }
  return result;
}
