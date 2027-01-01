import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/mini_window_geometry.dart';
import '../providers/mini_player_provider.dart';
import 'mini_player_view.dart';

/// 应用根部的小窗宿主：小窗打开时用 [MiniPlayerView] 取代整个应用，切换途中随窗口
/// 缩放把两者交叉淡入淡出。
///
/// 主界面保持挂载并按进入前的窗口尺寸布局，因此播放器页面不会销毁，列表滚动位置
/// 和当前句在后台照常更新，也不会因窗口过小而溢出。
class MiniPlayerHost extends ConsumerStatefulWidget {
  const MiniPlayerHost({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<MiniPlayerHost> createState() => _MiniPlayerHostState();
}

class _MiniPlayerHostState extends ConsumerState<MiniPlayerHost> {
  /// 切换途中先淡出主界面，再淡入小窗，两者只短暂重叠。
  static const _mainFade = Interval(0, 0.6);
  static const _miniFade = Interval(0.4, 1);

  /// 底色保留到最后才淡出，露出小窗自身的半透明效果。
  static const _backdropFade = Interval(0.85, 1);
  static const _transitionRadius = 12.0;

  final _miniFocusScope = FocusScopeNode(debugLabel: 'mini-player');
  MediaQueryData? _mainMediaQuery;
  FocusNode? _mainFocus;

  @override
  void dispose() {
    _miniFocusScope.dispose();
    super.dispose();
  }

  /// 小窗打开时接管键盘焦点，还原后交还给原来的控件，两边快捷键都能直接使用。
  void _transferFocus({required bool toMiniPlayer}) {
    if (toMiniPlayer) _mainFocus = FocusManager.instance.primaryFocus;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (toMiniPlayer) {
        _miniFocusScope.requestFocus();
        return;
      }
      final mainFocus = _mainFocus;
      _mainFocus = null;
      if (mainFocus?.context?.mounted ?? false) mainFocus!.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!isMiniPlayerSupported) return widget.child;

    ref.listen(
      miniPlayerProvider.select((state) => state.phase.showsMiniPlayer),
      (_, showsMiniPlayer) => _transferFocus(toMiniPlayer: showsMiniPlayer),
    );
    final (:phase, :frame) = ref.watch(miniPlayerProvider);
    final showsMiniPlayer = phase.showsMiniPlayer;
    final isTransitioning = showsMiniPlayer && phase != MiniPlayerPhase.open;
    final mediaQuery = MediaQuery.of(context);
    final mainMediaQuery = showsMiniPlayer
        ? _mainMediaQuery ?? mediaQuery
        : _mainMediaQuery = mediaQuery;
    final windowSize = mediaQuery.size;
    final mainSize = mainMediaQuery.size;
    final progress = switch (phase) {
      MiniPlayerPhase.closed => 0.0,
      MiniPlayerPhase.open => 1.0,
      // 小窗范围还没确定时保持主界面。
      MiniPlayerPhase.opening || MiniPlayerPhase.closing =>
        frame == null
            ? 0.0
            : miniWindowTransitionProgress(
                current: windowSize,
                main: mainSize,
                mini: frame.windowSize,
              ),
    };

    // 各层始终保持相同结构，只改变参数，主界面才不会被重建。
    // 不用 TickerMode 暂停后台动画：单句分页靠动画跟随当前句，暂停会使其停在旧句。
    return IgnorePointer(
      ignoring: isTransitioning,
      child: ClipRRect(
        clipBehavior: isTransitioning ? Clip.antiAlias : Clip.none,
        borderRadius: BorderRadius.circular(
          _clipRadius(windowSize, frame, progress),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // 两个界面交替时的底色，避免途中透出桌面。
            ColoredBox(
              color: isTransitioning
                  ? Theme.of(context).colorScheme.surface.withValues(
                      alpha: 1 - _backdropFade.transform(progress),
                    )
                  : Colors.transparent,
            ),
            Offstage(
              offstage: progress == 1,
              child: Opacity(
                opacity: 1 - _mainFade.transform(progress),
                child: Transform.scale(
                  // 按底边对齐：小窗模式去掉了标题栏，内容位置因此不跳动。
                  alignment: Alignment.bottomCenter,
                  scale: isTransitioning
                      ? windowSize.width / mainSize.width
                      : 1,
                  child: ExcludeFocus(
                    excluding: showsMiniPlayer,
                    child: OverflowBox(
                      alignment: Alignment.bottomCenter,
                      minWidth: showsMiniPlayer ? mainSize.width : null,
                      maxWidth: showsMiniPlayer ? mainSize.width : null,
                      minHeight: showsMiniPlayer ? mainSize.height : null,
                      maxHeight: showsMiniPlayer ? mainSize.height : null,
                      child: MediaQuery(
                        data: mainMediaQuery,
                        child: widget.child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (showsMiniPlayer && frame != null)
              _buildMiniPlayer(
                // 切换途中按小窗尺寸布局后整体缩放，文字不会反复换行。
                size: isTransitioning ? frame.windowSize : windowSize,
                windowSize: windowSize,
                opacity: _miniFade.transform(progress),
              ),
          ],
        ),
      ),
    );
  }

  /// 切换途中窗口的圆角；目标是圆球时逐渐变圆。
  double _clipRadius(Size windowSize, MiniWindowFrame? frame, double progress) {
    if (frame == null || frame.layout != MiniWindowLayout.orb) {
      return _transitionRadius;
    }
    return lerpDouble(
      _transitionRadius,
      windowSize.shortestSide / 2,
      progress,
    )!;
  }

  Widget _buildMiniPlayer({
    required Size size,
    required Size windowSize,
    required double opacity,
  }) => Opacity(
    opacity: opacity,
    child: Transform.scale(
      scale: math.min(
        windowSize.width / size.width,
        windowSize.height / size.height,
      ),
      child: OverflowBox(
        minWidth: size.width,
        maxWidth: size.width,
        minHeight: size.height,
        maxHeight: size.height,
        child: FocusScope(
          node: _miniFocusScope,
          // 小窗在 Navigator 之外，滑块等组件需要的 Overlay 由这里提供。
          child: Overlay.wrap(child: const MiniPlayerView()),
        ),
      ),
    ),
  );
}
