import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/mini_window_geometry.dart';

/// 小窗顶部栏：当前句序号、拖动提示图标、还原主窗口。
///
/// 拖动由小窗整体处理，图标只提示此处可以拖动。
class MiniPlayerHeader extends StatelessWidget {
  const MiniPlayerHeader({
    super.key,
    required this.sentenceNumber,
    required this.sentenceCount,
    required this.onRestore,
  });

  static const height = miniHeaderHeight;

  /// 当前句序号（从 1 开始）；没有字幕时为 null，不显示进度。
  final int? sentenceNumber;
  final int sentenceCount;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final color = Theme.of(context).colorScheme.onSurface
        .withValues(alpha: 0.7);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.s),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (sentenceNumber != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.only(left: AppSpacing.xs),
                child: Text(
                  '$sentenceNumber / $sentenceCount',
                  style: TextStyle(fontSize: 12, color: color),
                ),
              ),
            ),
          MouseRegion(
            cursor: SystemMouseCursors.move,
            child: ExcludeSemantics(
              child: SizedBox(
                width: 48,
                height: height,
                // 竖向的拖动点阵转为横向。
                child: RotatedBox(
                  quarterTurns: 1,
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    key: const ValueKey('mini-player-drag-handle'),
                    size: 18,
                    color: color,
                  ),
                ),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: MergeSemantics(
              child: Semantics(
                label: l10n.miniPlayerRestore,
                child: IconButton(
                  key: const ValueKey('mini-player-restore'),
                  icon: const Icon(Icons.open_in_full_rounded),
                  iconSize: 14,
                  onPressed: onRestore,
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(height),
                    minimumSize: const Size.square(height),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: color,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
