import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:window_manager/window_manager.dart' show ResizeEdge;

/// 在四周加上缩放窗口的拖动区域。
///
/// 仅 Windows 需要：无边框窗口没有系统的缩放边缘；macOS 仍由系统处理。
class MiniPlayerResizeHandles extends StatelessWidget {
  const MiniPlayerResizeHandles({
    super.key,
    required this.isEnabled,
    required this.onResizeStart,
    required this.child,
  });

  static const _thickness = 5.0;
  static const _cornerSize = 12.0;

  final bool isEnabled;
  final ValueChanged<ResizeEdge> onResizeStart;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final showsHandles =
        isEnabled && defaultTargetPlatform == TargetPlatform.windows;
    return Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (showsHandles) ...[
          // 四边在下、四角在上，角落优先响应双向缩放。
          for (final edge in ResizeEdge.values)
            if (!_isCorner(edge)) _handle(edge),
          for (final edge in ResizeEdge.values)
            if (_isCorner(edge)) _handle(edge),
        ],
      ],
    );
  }

  static bool _isCorner(ResizeEdge edge) => switch (edge) {
    ResizeEdge.topLeft ||
    ResizeEdge.topRight ||
    ResizeEdge.bottomLeft ||
    ResizeEdge.bottomRight => true,
    ResizeEdge.top ||
    ResizeEdge.bottom ||
    ResizeEdge.left ||
    ResizeEdge.right => false,
  };

  Widget _handle(ResizeEdge edge) {
    final (alignment, cursor) = switch (edge) {
      ResizeEdge.top => (Alignment.topCenter, SystemMouseCursors.resizeUpDown),
      ResizeEdge.bottom => (
        Alignment.bottomCenter,
        SystemMouseCursors.resizeUpDown,
      ),
      ResizeEdge.left => (
        Alignment.centerLeft,
        SystemMouseCursors.resizeLeftRight,
      ),
      ResizeEdge.right => (
        Alignment.centerRight,
        SystemMouseCursors.resizeLeftRight,
      ),
      ResizeEdge.topLeft => (
        Alignment.topLeft,
        SystemMouseCursors.resizeUpLeftDownRight,
      ),
      ResizeEdge.bottomRight => (
        Alignment.bottomRight,
        SystemMouseCursors.resizeUpLeftDownRight,
      ),
      ResizeEdge.topRight => (
        Alignment.topRight,
        SystemMouseCursors.resizeUpRightDownLeft,
      ),
      ResizeEdge.bottomLeft => (
        Alignment.bottomLeft,
        SystemMouseCursors.resizeUpRightDownLeft,
      ),
    };
    final isCorner = _isCorner(edge);
    return Align(
      alignment: alignment,
      child: SizedBox(
        width: isCorner
            ? _cornerSize
            : (alignment.x == 0 ? double.infinity : _thickness),
        height: isCorner
            ? _cornerSize
            : (alignment.y == 0 ? double.infinity : _thickness),
        child: MouseRegion(
          cursor: cursor,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (_) => onResizeStart(edge),
          ),
        ),
      ),
    );
  }
}
