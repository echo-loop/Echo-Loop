/// 小窗的布局类型与位置计算：纯函数，不依赖窗口插件。
///
/// 除特别说明外，矩形使用系统窗口坐标：macOS 为点，Windows 为物理像素。
library;

import 'dart:math' as math;

import 'package:flutter/painting.dart';

/// 小窗内容的布局。
enum MiniWindowLayout {
  /// 只显示字幕；操作时向上下扩展出顶部栏和控制条。
  compact(defaultSize: Size(240, 64), minimumSize: Size(240, 48)),

  /// 画面铺满窗口，默认 16:9。
  video(defaultSize: Size(240, 135), minimumSize: Size(240, 120)),

  /// 字幕和画面都关闭时，鼠标悬停显示的顶部栏和控制条。
  controls(defaultSize: Size(240, 72), minimumSize: Size(240, 72)),

  /// 字幕和画面都关闭时，平时显示的圆球；展开时底边不动，控制条留在原处。
  orb(defaultSize: Size(44, 44), minimumSize: Size(44, 44));

  const MiniWindowLayout({
    required this.defaultSize,
    required this.minimumSize,
  });

  /// 默认尺寸（逻辑像素）。
  final Size defaultSize;

  /// 最小尺寸（逻辑像素），保证控制按钮放得下。
  final Size minimumSize;

  /// 用户能否调整尺寸；不能调整的布局固定用 [defaultSize]。
  bool get isResizable => this == compact || this == video;
}

/// 顶部栏和控制条（含下边距）的高度（逻辑像素）。
const miniHeaderHeight = 28.0;
const miniControlsExtent = 40.0;

/// 纯字幕布局操作时在字幕上下扩展出的部分；其他布局的按钮画在内容内部。
EdgeInsets miniChromeInsets(
  MiniWindowLayout layout, {
  required bool isExpanded,
}) => layout == MiniWindowLayout.compact && isExpanded
    ? const EdgeInsets.only(top: miniHeaderHeight, bottom: miniControlsExtent)
    : EdgeInsets.zero;

/// 小窗旁的浮窗种类。[size] 的高度是内容最多时的值，窗口按它预留空间。
///
/// 宽度等于小窗的最小宽度，也等于控制条的宽度：两者都水平居中，小窗拉宽后浮窗仍与
/// 控制按钮对齐。
enum MiniPanel {
  settings(size: Size(miniPanelWidth, 174)),
  loop(size: Size(miniPanelWidth, 200));

  const MiniPanel({required this.size});

  /// 浮窗尺寸（逻辑像素）。
  final Size size;
}

/// 浮窗与控制条的宽度，以及浮窗与小窗内容的间距（逻辑像素）。
const miniPanelWidth = 240.0;
const miniPanelGap = 8.0;

/// 首次打开时小窗与屏幕可用区域边缘的距离（逻辑像素）。
const _defaultMargin = 24.0;

/// 小窗内容在系统窗口中的摆放方式（逻辑像素）。
///
/// 设置浮窗与小窗内容共用一个透明的系统窗口：打开设置时窗口向外扩展，内容在屏幕上
/// 的位置不变。
class MiniWindowFrame {
  const MiniWindowFrame({
    required this.layout,
    required this.contentSize,
    required this.insets,
    required this.anchor,
    required this.isSettled,
    this.panel,
    this.chrome = EdgeInsets.zero,
    this.hidden = EdgeInsets.zero,
  });

  final MiniWindowLayout layout;
  final Size contentSize;

  /// 小窗卡片在内容上下扩展出的部分。[contentSize] 不含它，位置和尺寸的记录因此
  /// 不受按钮显隐影响。
  final EdgeInsets chrome;

  /// 系统窗口中位于可见范围外的透明留白；不计入 [windowSize]。
  final EdgeInsets hidden;

  /// 打开中的浮窗；没有时为 null。
  final MiniPanel? panel;

  /// 窗口中留给设置浮窗的部分，其余为内容区；没有打开设置时为零。
  final EdgeInsets insets;

  /// 调整窗口时屏幕位置不变的一角，内容按它对齐，避免调整途中跳动。
  final Alignment anchor;

  /// 窗口是否已调整到位；到位后内容跟随窗口尺寸，用户可以缩放。
  final bool isSettled;

  /// 窗口可见部分的尺寸（逻辑像素），包含设置浮窗。
  Size get windowSize => (insets + chrome).inflateSize(contentSize);

  bool get showsPanel => panel != null;
  bool get isPanelBelow => insets.bottom > 0;

  MiniWindowFrame settle() => MiniWindowFrame(
    layout: layout,
    contentSize: contentSize,
    insets: insets,
    anchor: anchor,
    panel: panel,
    chrome: chrome,
    hidden: hidden,
    isSettled: true,
  );

  MiniWindowFrame withHidden(EdgeInsets hidden) => MiniWindowFrame(
    layout: layout,
    contentSize: contentSize,
    insets: insets,
    anchor: anchor,
    panel: panel,
    chrome: chrome,
    hidden: hidden,
    isSettled: isSettled,
  );
}

/// 从 [previous] 切换到 [next] 时的内容尺寸（逻辑像素）。
///
/// 宽度保持不变，只调整高度：画面按 16:9 随宽度变化，其余用 [preferred] 的高度。
/// 圆球没有可沿用的宽度，进出圆球直接用 [preferred]。
Size switchedContentSize({
  required MiniWindowLayout previous,
  required MiniWindowLayout next,
  required Size current,
  required Size preferred,
}) {
  if (previous == MiniWindowLayout.orb || next == MiniWindowLayout.orb) {
    return preferred;
  }
  final height = next == MiniWindowLayout.video
      ? math.max(
          next.minimumSize.height,
          (current.width * 9 / 16).roundToDouble(),
        )
      : preferred.height;
  return Size(current.width, height);
}

/// 主窗口与小窗切换动画的进度：0 为主窗口尺寸，1 为小窗尺寸。
///
/// 直接由窗口当前尺寸推算，界面因此始终与窗口同步。
double miniWindowTransitionProgress({
  required Size current,
  required Size main,
  required Size mini,
}) {
  final widthChange = mini.width - main.width;
  final heightChange = mini.height - main.height;
  // 取变化更大的一边，小窗与主窗口等宽或等高时也能得到进度。
  final progress = widthChange.abs() >= heightChange.abs()
      ? (current.width - main.width) / widthChange
      : (current.height - main.height) / heightChange;
  return progress.isFinite ? progress.clamp(0.0, 1.0) : 1;
}

/// 一块屏幕的可用区域（不含菜单栏、Dock 和任务栏）。
///
/// [scale] 是逻辑像素到系统坐标的换算系数，macOS 恒为 1。
class ScreenWorkArea {
  const ScreenWorkArea({required this.bounds, required this.scale});

  final Rect bounds;
  final double scale;

  /// [rect] 是否偏向屏幕右侧；偏右时小窗向左展开。
  bool isOnRightHalf(Rect rect) => rect.center.dx > bounds.center.dx;
}

/// [rect] 中心所在的屏幕；不在任何屏幕上时返回 null。
ScreenWorkArea? findWorkArea(List<ScreenWorkArea> workAreas, Rect rect) {
  for (final area in workAreas) {
    if (area.bounds.contains(rect.center)) return area;
  }
  return null;
}

/// 计算小窗打开时的内容范围，[size] 为逻辑像素。
///
/// 上次的位置仍在某块屏幕上时，以它靠近屏幕边缘的下角为准放置；屏幕已断开或没有记录
/// 时，放到主窗口所在屏幕的右下角。取不到屏幕信息时返回 null。
Rect? resolveMiniWindowBounds({
  required Size size,
  required Rect? savedBounds,
  required Rect mainWindowBounds,
  required List<ScreenWorkArea> workAreas,
}) {
  if (workAreas.isEmpty) return null;

  if (savedBounds != null) {
    final area = findWorkArea(workAreas, savedBounds);
    if (area != null) {
      return fitInside(
        resizeFromCorner(
          savedBounds,
          size * area.scale,
          keepsRight: area.isOnRightHalf(savedBounds),
          keepsBottom: true,
        ),
        area.bounds,
      );
    }
  }

  final area = findWorkArea(workAreas, mainWindowBounds) ?? workAreas.first;
  final nativeSize = size * area.scale;
  final margin = _defaultMargin * area.scale;
  return fitInside(
    Rect.fromLTWH(
      area.bounds.right - margin - nativeSize.width,
      area.bounds.bottom - margin - nativeSize.height,
      nativeSize.width,
      nativeSize.height,
    ),
    area.bounds,
  );
}

/// 离 [rect] 中心最近的屏幕；没有屏幕信息时返回 null。
ScreenWorkArea? findNearestWorkArea(List<ScreenWorkArea> workAreas, Rect rect) {
  ScreenWorkArea? nearest;
  var nearestDistance = double.infinity;
  for (final area in workAreas) {
    final center = rect.center;
    final closest = Offset(
      center.dx.clamp(area.bounds.left, area.bounds.right),
      center.dy.clamp(area.bounds.top, area.bounds.bottom),
    );
    final distance = (center - closest).distanceSquared;
    if (distance < nearestDistance) {
      nearest = area;
      nearestDistance = distance;
    }
  }
  return nearest;
}

/// 改变 [rect] 的尺寸，指定的一角保持不动。
Rect resizeFromCorner(
  Rect rect,
  Size size, {
  required bool keepsRight,
  required bool keepsBottom,
}) => Rect.fromLTWH(
  keepsRight ? rect.right - size.width : rect.left,
  keepsBottom ? rect.bottom - size.height : rect.top,
  size.width,
  size.height,
);

/// 设置浮窗在小窗内容下方是否放得下；放不下时改到上方。
bool canPlacePanelBelow(Rect content, ScreenWorkArea area, MiniPanel panel) =>
    content.bottom + (miniPanelGap + panel.size.height) * area.scale <=
    area.bounds.bottom;

/// 容纳设置浮窗需要在内容上方或下方扩展的距离（逻辑像素）。
EdgeInsets panelInsets(MiniPanel panel, {required bool isBelow}) {
  final extent = panel.size.height + miniPanelGap;
  return isBelow
      ? EdgeInsets.only(bottom: extent)
      : EdgeInsets.only(top: extent);
}

/// 把 [rect] 移入 [area]；比区域还大时缩小。
Rect fitInside(Rect rect, Rect area) {
  final width = math.min(rect.width, area.width);
  final height = math.min(rect.height, area.height);
  return Rect.fromLTWH(
    rect.left.clamp(area.left, area.right - width),
    rect.top.clamp(area.top, area.bottom - height),
    width,
    height,
  );
}
