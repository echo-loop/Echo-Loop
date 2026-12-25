import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

/// 主导航项的悬停、按下与键盘焦点高亮，同时覆盖图标和文字。
///
/// 底部导航栏和宽屏侧栏共用。[NavigationBar] 自带的高亮只覆盖图标且范围不可配置，
/// 因此在外层统一绘制；点击、语义和焦点仍由 [child] 处理。
class NavigationItemHighlight extends StatefulWidget {
  const NavigationItemHighlight({super.key, required this.child});

  final Widget child;

  @override
  State<NavigationItemHighlight> createState() =>
      _NavigationItemHighlightState();
}

class _NavigationItemHighlightState extends State<NavigationItemHighlight> {
  bool _isHovered = false;
  bool _isPressed = false;
  bool _isFocused = false;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addHighlightModeListener(_onHighlightModeChanged);
  }

  @override
  void dispose() {
    FocusManager.instance.removeHighlightModeListener(_onHighlightModeChanged);
    super.dispose();
  }

  /// 在键盘与触摸操作之间切换时，重新判断是否显示焦点高亮。
  void _onHighlightModeChanged(FocusHighlightMode mode) => setState(() {});

  void _setPressed(bool value) {
    if (_isPressed != value) setState(() => _isPressed = value);
  }

  /// 手指或鼠标按住移出导航项后取消按下效果。
  void _onPointerMove(PointerMoveEvent event) {
    final size = context.size;
    if (size != null && !size.contains(event.localPosition)) {
      _setPressed(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final showFocus =
        _isFocused &&
        FocusManager.instance.highlightMode == FocusHighlightMode.traditional;
    final opacity = _isPressed || showFocus
        ? 0.12
        : _isHovered
        ? 0.08
        : 0.0;

    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      includeSemantics: false,
      onFocusChange: (value) => setState(() => _isFocused = value),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: Listener(
          // 右键不触发切换，不显示按下效果。
          onPointerDown: (event) =>
              _setPressed(event.buttons == kPrimaryButton),
          onPointerMove: _onPointerMove,
          onPointerUp: (_) => _setPressed(false),
          onPointerCancel: (_) => _setPressed(false),
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Positioned.fill(
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.onSurface
                          .withValues(alpha: opacity),
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              widget.child,
            ],
          ),
        ),
      ),
    );
  }
}
