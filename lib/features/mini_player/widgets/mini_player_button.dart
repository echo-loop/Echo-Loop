import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/app_toast.dart';
import '../providers/mini_player_provider.dart';

/// 随心听顶栏的小窗入口；不支持小窗的平台不显示。
class MiniPlayerButton extends ConsumerWidget {
  const MiniPlayerButton({
    super.key,
    required this.enabled,
    required this.hasVideo,
  });

  /// 媒体加载完成前没有可控制的内容，入口置灰。
  final bool enabled;

  /// 当前材料是否有画面。
  final bool hasVideo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isMiniPlayerSupported) return const SizedBox.shrink();
    final l10n = AppLocalizations.of(context)!;
    return IconButton(
      key: const ValueKey('mini-player-open-button'),
      tooltip: l10n.miniPlayerOpen,
      iconSize: 22,
      color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.6),
      icon: const Icon(Icons.picture_in_picture_alt_rounded),
      onPressed: enabled
          ? () async {
              final opened = await ref
                  .read(miniPlayerProvider.notifier)
                  .open(hasVideo: hasVideo);
              if (opened || !context.mounted) return;
              showMessageToast(context, l10n.miniPlayerOpenFailed);
            }
          : null,
    );
  }
}
