import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';

/// 小窗浮窗的统一外观与控件：中性色、小字号、紧凑行高。

const _rowHeight = 30.0;
const _labelWidth = 52.0;
const _valueWidth = 36.0;

Color _foreground(BuildContext context) =>
    Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.8);

/// 浮窗内的文字样式。
TextStyle miniPanelTextStyle(BuildContext context) =>
    TextStyle(fontSize: 12, color: _foreground(context));

/// 浮窗外壳。自身始终不透明，把小窗调得很淡时仍能看清。
///
/// 高度贴合内容，显示的项目不同时随之增减；系统大字体下可滚动。
class MiniPanelCard extends StatelessWidget {
  const MiniPanelCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return Material(
      color: colorScheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colorScheme.onSurface.withValues(alpha: 0.12)),
      ),
      child: Center(
        heightFactor: 1,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: children,
          ),
        ),
      ),
    );
  }
}

/// 复选框加文字的开关，整块可点击。
class MiniPanelToggle extends StatelessWidget {
  const MiniPanelToggle({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onChanged,
  });

  final String label;
  final bool isSelected;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSpacing.xs),
        onTap: () => onChanged(!isSelected),
        child: SizedBox(
          height: _rowHeight,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 整行都可点击，复选框自身不再单独占用键盘焦点。
              ExcludeFocus(
                child: SizedBox.square(
                  dimension: 18,
                  child: Transform.scale(
                    scale: 0.85,
                    child: Checkbox(
                      value: isSelected,
                      onChanged: (value) => onChanged(value ?? false),
                      activeColor: _foreground(context),
                      checkColor: colorScheme.surface,
                      side: BorderSide(
                        color: colorScheme.onSurface.withValues(alpha: 0.5),
                        width: 1.5,
                      ),
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              // 长文案或系统大字体下省略，避免溢出。
              Flexible(
                child: Text(
                  label,
                  style: miniPanelTextStyle(context),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// “标签 + 一组选项”的一行，标签与滑条行对齐。
class MiniPanelOptionRow extends StatelessWidget {
  const MiniPanelOptionRow({
    super.key,
    required this.label,
    required this.children,
  });

  final String label;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: _rowHeight,
    child: Row(
      children: [
        _RowLabel(label),
        Expanded(
          // 长文案或系统大字体下整体缩小，避免溢出。
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ),
      ],
    ),
  );
}

/// 描边小按钮，选中时反色填充。
class MiniPanelChip extends StatelessWidget {
  const MiniPanelChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          // 与复选框一致用实色填充，深浅两种样式下都能一眼区分。
          color: isSelected ? _foreground(context) : Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppSpacing.xs),
            side: BorderSide(
              color: isSelected
                  ? Colors.transparent
                  : colorScheme.onSurface.withValues(alpha: 0.2),
            ),
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(AppSpacing.xs),
            onTap: onTap,
            child: SizedBox(
              height: 20,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  child: Text(
                    label,
                    style: isSelected
                        ? miniPanelTextStyle(context)
                              .copyWith(color: colorScheme.surface)
                        : miniPanelTextStyle(context),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 圆形色块，选中时外加一圈描边。
class MiniPanelSwatch extends StatelessWidget {
  const MiniPanelSwatch({
    super.key,
    required this.color,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final Color color;

  /// 读屏使用的颜色名称。
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: Container(
          width: 24,
          height: 24,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: isSelected ? _foreground(context) : Colors.transparent,
              width: 1.5,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
        ),
      ),
    ),
  );
}

/// 各行左侧的定宽标签。读屏名称由右侧控件提供。
class _RowLabel extends StatelessWidget {
  const _RowLabel(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: _labelWidth,
    child: ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(label, style: miniPanelTextStyle(context)),
      ),
    ),
  );
}

/// “标签 + 滑条 + 右侧内容”的一行。
class MiniPanelSliderRow extends StatelessWidget {
  const MiniPanelSliderRow({
    super.key,
    this.sliderKey,
    required this.label,
    required this.min,
    required this.max,
    required this.divisions,
    required this.value,
    required this.valueLabel,
    required this.onChanged,
    this.trailing,
  });

  final Key? sliderKey;
  final String label;
  final double min;
  final double max;
  final int divisions;
  final double value;
  final String Function(double value) valueLabel;
  final ValueChanged<double> onChanged;

  /// 右侧内容；不提供时显示当前值。
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final foreground = _foreground(context);
    final textStyle = miniPanelTextStyle(context);
    return SizedBox(
      height: _rowHeight,
      child: Row(
        children: [
          // 标签定宽，各行滑块左右对齐。
          _RowLabel(label),
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                label: label,
                child: SliderTheme(
                  data: SliderThemeData(
                    trackHeight: 2,
                    activeTrackColor: foreground,
                    inactiveTrackColor: foreground.withValues(alpha: 0.2),
                    thumbColor: foreground,
                    overlayColor: foreground.withValues(alpha: 0.12),
                    thumbShape: const RoundSliderThumbShape(
                      enabledThumbRadius: 6,
                      elevation: 0,
                      pressedElevation: 0,
                    ),
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 12,
                    ),
                    tickMarkShape: SliderTickMarkShape.noTickMark,
                    showValueIndicator: ShowValueIndicator.never,
                  ),
                  child: Slider(
                    key: sliderKey,
                    min: min,
                    max: max,
                    divisions: divisions,
                    value: value,
                    semanticFormatterCallback: valueLabel,
                    onChanged: onChanged,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: _valueWidth,
            child:
                trailing ??
                ExcludeSemantics(
                  child: Text(
                    valueLabel(value),
                    style: textStyle,
                    textAlign: TextAlign.end,
                  ),
                ),
          ),
        ],
      ),
    );
  }
}
