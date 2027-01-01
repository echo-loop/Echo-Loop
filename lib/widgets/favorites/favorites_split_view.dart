import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/practice_media_split.dart';
import '../../providers/favorites_split_provider.dart';
import '../common/media_split_divider.dart';
import '../common/practice_media_split_geometry.dart';

/// 收藏页左右两列；拖动分隔条调整比例，松手后记住，双击恢复等宽。
class FavoritesSplitView extends ConsumerStatefulWidget {
  /// 单列最小宽度，保证标题与复习按钮不被挤压。
  static const double minColumnWidth = 320;

  final Widget left;
  final Widget right;

  const FavoritesSplitView({
    super.key,
    required this.left,
    required this.right,
  });

  @override
  ConsumerState<FavoritesSplitView> createState() => _FavoritesSplitViewState();
}

class _FavoritesSplitViewState extends ConsumerState<FavoritesSplitView> {
  /// 拖动中的左列宽度，只存在于拖动期间。
  double? _dragWidth;

  @override
  Widget build(BuildContext context) {
    final fraction = ref.watch(favoritesSplitProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.maxWidth - PracticeMediaSplitGeometry.dividerExtent;
        double clampWidth(double width) => width.clamp(
          FavoritesSplitView.minColumnWidth,
          available - FavoritesSplitView.minColumnWidth,
        );
        // 窗口缩小后按最小列宽收敛，但不改写已保存的比例。
        final width = clampWidth(_dragWidth ?? available * fraction);

        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: width, child: widget.left),
            MediaSplitDivider(
              axis: PracticeMediaSplitAxis.sideBySide,
              onDragStart: () => setState(() => _dragWidth = width),
              onDragUpdate: (delta) => setState(
                () => _dragWidth = clampWidth((_dragWidth ?? width) + delta),
              ),
              onDragEnd: () => _commitDrag(available),
              onReset: () => ref.read(favoritesSplitProvider.notifier).reset(),
            ),
            Expanded(child: widget.right),
          ],
        );
      },
    );
  }

  void _commitDrag(double available) {
    // 分隔条在拖动中被移除时会在帧结束后补发，此时本组件可能已销毁。
    if (!mounted) return;
    final dragWidth = _dragWidth;
    if (dragWidth == null) return;
    ref
        .read(favoritesSplitProvider.notifier)
        .setFraction(dragWidth / available);
    setState(() => _dragWidth = null);
  }
}
