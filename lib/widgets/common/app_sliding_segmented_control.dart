/// 轻量悬浮样式的分段单选控件（通用组件）。
///
/// 浅灰轨道上用一块白色浮起块标出选中项，不用大面积主色；每个选项可配小图标辅助识别。
/// 各段宽度按本地化文案的实际宽度分配，长文案（如英文）不会被挤压换行。
/// 切换时只有浮起块滑到新位置，文字只渐变颜色、不改字重，避免新旧两段同时淡入淡出造成闪烁。
library;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';

/// [AppSlidingSegmentedControl] 的一个选项。
class AppSlidingSegment<T> {
  const AppSlidingSegment({
    required this.value,
    required this.label,
    this.icon,
    this.key,
  });

  final T value;
  final String label;

  /// 文案前的小图标；为空时只显示文案。
  final IconData? icon;

  /// 分段按钮的 Key，便于测试和自动化定位。
  final Key? key;
}

/// 分段单选控件：选项和选中值由调用方管理，点击未选中的分段时回调 [onSelected]。
class AppSlidingSegmentedControl<T> extends StatelessWidget {
  const AppSlidingSegmentedControl({
    super.key,
    required this.segments,
    required this.selected,
    required this.onSelected,
    this.semanticsLabel,
  }) : assert(segments.length >= 2, '分段单选至少需要两个选项');

  static const double _height = 48;
  static const double _trackPadding = 4;
  static const double _trackRadius = 14;
  static const double _thumbRadius = 10;
  static const double _iconSize = 18;
  static const double _iconGap = 6;

  /// 每段在文案（和图标）之外的水平留白。
  static const double _segmentHorizontalPadding = 40;
  static const Duration _switchDuration = Duration(milliseconds: 200);
  static const Curve _switchCurve = Curves.easeOutCubic;

  final List<AppSlidingSegment<T>> segments;
  final T selected;
  final ValueChanged<T> onSelected;

  /// 整组控件的无障碍标签，一般与分组标题相同。
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final trackColor = AppTheme.settingsExpandedBackground(theme.brightness);
    // 深色下纯白太刺眼，选中块在轨道色上提亮一级即可。
    final thumbColor = theme.brightness == Brightness.light
        ? colorScheme.surface
        : Color.alphaBlend(Colors.white.withValues(alpha: 0.12), trackColor);
    final textStyle = theme.textTheme.titleSmall?.copyWith(
      fontWeight: FontWeight.w500,
    );
    final weights = _segmentWeights(context, textStyle);
    final totalWeight = weights.fold<int>(0, (sum, weight) => sum + weight);
    final selectedIndex = segments.indexWhere(
      (segment) => segment.value == selected,
    );

    return Semantics(
      label: semanticsLabel,
      container: true,
      child: Container(
        height: _height,
        padding: const EdgeInsets.all(_trackPadding),
        decoration: BoxDecoration(
          color: trackColor,
          borderRadius: BorderRadius.circular(_trackRadius),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final unitWidth = constraints.maxWidth / totalWeight;
            return Stack(
              children: [
                if (selectedIndex >= 0)
                  AnimatedPositioned(
                    duration: _switchDuration,
                    curve: _switchCurve,
                    left:
                        weights
                            .take(selectedIndex)
                            .fold<int>(0, (sum, weight) => sum + weight) *
                        unitWidth,
                    width: weights[selectedIndex] * unitWidth,
                    top: 0,
                    bottom: 0,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: thumbColor,
                        borderRadius: BorderRadius.circular(_thumbRadius),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 6,
                            offset: const Offset(0, 1),
                          ),
                        ],
                      ),
                    ),
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, segment) in segments.indexed)
                      Expanded(
                        flex: weights[index],
                        child: _SlidingSegmentButton(
                          key: segment.key,
                          segment: segment,
                          isSelected: index == selectedIndex,
                          textStyle: textStyle,
                          foregroundColor: index == selectedIndex
                              ? colorScheme.primary
                              : colorScheme.onSurfaceVariant,
                          onTap: () {
                            if (index != selectedIndex) {
                              onSelected(segment.value);
                            }
                          },
                        ),
                      ),
                  ],
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// 图标 + 文本宽度加统一水平留白，保证各段随文案和字体缩放变化。
  List<int> _segmentWeights(BuildContext context, TextStyle? textStyle) => [
    for (final segment in segments)
      ((TextPainter(
                text: TextSpan(text: segment.label, style: textStyle),
                textDirection: Directionality.of(context),
                textScaler: MediaQuery.textScalerOf(context),
              )..layout()).width +
              (segment.icon == null ? 0 : _iconSize + _iconGap) +
              _segmentHorizontalPadding)
          .round(),
  ];
}

class _SlidingSegmentButton<T> extends StatelessWidget {
  const _SlidingSegmentButton({
    super.key,
    required this.segment,
    required this.isSelected,
    required this.textStyle,
    required this.foregroundColor,
    required this.onTap,
  });

  final AppSlidingSegment<T> segment;
  final bool isSelected;
  final TextStyle? textStyle;
  final Color foregroundColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: isSelected,
    inMutuallyExclusiveGroup: true,
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(
        AppSlidingSegmentedControl._thumbRadius,
      ),
      // 选中态由滑动浮起块表达，不再叠加水波纹和按压高亮。
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      child: TweenAnimationBuilder<Color?>(
        tween: ColorTween(end: foregroundColor),
        duration: AppSlidingSegmentedControl._switchDuration,
        curve: AppSlidingSegmentedControl._switchCurve,
        builder: (context, color, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (segment.icon != null) ...[
              Icon(
                segment.icon,
                size: AppSlidingSegmentedControl._iconSize,
                color: color,
              ),
              const SizedBox(width: AppSlidingSegmentedControl._iconGap),
            ],
            Flexible(
              child: Text(
                segment.label,
                style: textStyle?.copyWith(color: color),
                softWrap: false,
                overflow: TextOverflow.fade,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
