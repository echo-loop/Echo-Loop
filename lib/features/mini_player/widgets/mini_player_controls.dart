import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/playback_controls.dart';
import '../domain/mini_window_geometry.dart';

/// 小窗控制条：设置、上一句、播放/暂停、下一句、循环设置，等间距排列。
///
/// 宽度固定，与浮窗相同。
///
/// 除整篇循环的开启状态外使用中性色；应用主题禁用了 Tooltip，按钮靠语义标签说明用途。
class MiniPlayerControls extends StatelessWidget {
  const MiniPlayerControls({
    super.key,
    required this.isPlaying,
    required this.hasSentences,
    required this.showsSettings,
    required this.showsLoopPanel,
    required this.loopWhole,
    required this.loopSentence,
    required this.onPlayPause,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleSettings,
    required this.onToggleLoopPanel,
  });

  static const height = 36.0;

  final bool isPlaying;

  /// 没有句子时上一句 / 下一句显示为快退 / 快进。
  final bool hasSentences;
  final bool showsSettings;
  final bool showsLoopPanel;
  final bool loopWhole;
  final bool loopSentence;
  final VoidCallback onPlayPause;

  /// 为 null 时按钮置灰。
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;
  final VoidCallback onToggleSettings;
  final VoidCallback onToggleLoopPanel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Container(
      width: miniPanelWidth,
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _button(
            context,
            key: const ValueKey('mini-player-settings'),
            label: showsSettings
                ? l10n.miniPlayerCloseSettings
                : l10n.miniPlayerSettings,
            icon: const Icon(Icons.tune_rounded),
            iconSize: 18,
            isActive: showsSettings,
            onPressed: onToggleSettings,
          ),
          _button(
            context,
            key: const ValueKey('mini-player-previous'),
            label: hasSentences ? l10n.previousSentence : l10n.miniPlayerRewind,
            icon: Icon(
              hasSentences
                  ? Icons.skip_previous_rounded
                  : Icons.replay_10_rounded,
            ),
            onPressed: onPrevious,
          ),
          _button(
            context,
            key: const ValueKey('mini-player-play-pause'),
            label: isPlaying ? l10n.pause : l10n.play,
            icon: playbackToggleGlyph(
              isPlaying ? PlaybackToggleIcon.pause : PlaybackToggleIcon.play,
              color: _foreground(context),
              size: 26,
            ),
            onPressed: onPlayPause,
          ),
          _button(
            context,
            key: const ValueKey('mini-player-next'),
            label: hasSentences
                ? l10n.nextSentence
                : l10n.miniPlayerFastForward,
            icon: Icon(
              hasSentences ? Icons.skip_next_rounded : Icons.forward_10_rounded,
            ),
            onPressed: onNext,
          ),
          _button(
            context,
            key: const ValueKey('mini-player-loop'),
            label: l10n.miniPlayerLoopSettings,
            // 单句循环用带 1 的图标，整篇循环用蓝色；浅色底另表示浮窗已打开。
            icon: Icon(
              loopSentence ? Icons.repeat_one_rounded : Icons.repeat_rounded,
              color: loopWhole ? Theme.of(context).colorScheme.primary : null,
            ),
            iconSize: 18,
            isActive: showsLoopPanel,
            onPressed: onToggleLoopPanel,
          ),
        ],
      ),
    );
  }

  static Color _foreground(BuildContext context) =>
      Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.7);

  Widget _button(
    BuildContext context, {
    required Key key,
    required String label,
    required Widget icon,
    required VoidCallback? onPressed,
    double iconSize = 22,
    bool isActive = false,
  }) => MergeSemantics(
    child: Semantics(
      label: label,
      selected: isActive,
      child: IconButton(
        key: key,
        icon: icon,
        iconSize: iconSize,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          fixedSize: const Size.square(height),
          minimumSize: const Size.square(height),
          padding: EdgeInsets.zero,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          // 激活态沿用中性色：浅底加实色图标。
          foregroundColor: isActive
              ? Theme.of(context).colorScheme.onSurface
              : _foreground(context),
          backgroundColor: isActive
              ? Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.12)
              : null,
        ),
      ),
    ),
  );
}
