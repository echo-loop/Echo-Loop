/// 收藏复习首次进入前的自动推进询问。
library;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/favorite_review_settings.dart';
import '../../providers/favorite_review_settings_provider.dart';
import '../../services/app_logger.dart';
import '../dialogs/auto_playback_prompt_dialog.dart';

/// 进入收藏复习（句子或词汇）前询问是否开启自动推进。
///
/// 已是自动模式，或已弹出过询问时直接跳过。
/// 无论用户点哪个按钮都记为已弹出，因此只询问一次。
Future<void> maybePromptFavoriteAutoAdvance({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  if (!ref.read(favoriteReviewSettingsProvider).shouldPromptAutoAdvance) return;
  final l10n = AppLocalizations.of(context)!;
  final enabled = await showAutoPlaybackPromptDialog(
    context: context,
    title: l10n.favoriteReviewAutoAdvancePromptTitle,
    message: l10n.favoriteReviewAutoAdvancePromptMessage,
  );
  if (!context.mounted) return;
  AppLogger.log('FavoriteReview', '首次询问自动推进: enabled=$enabled');
  final notifier = ref.read(favoriteReviewSettingsProvider.notifier);
  final current = ref.read(favoriteReviewSettingsProvider);
  await notifier.update(
    current.copyWith(
      advanceMode: enabled
          ? FavoriteReviewAdvanceMode.auto
          : FavoriteReviewAdvanceMode.manual,
      hasShownAutoAdvancePrompt: true,
    ),
  );
}
