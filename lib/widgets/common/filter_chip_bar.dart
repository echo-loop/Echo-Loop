import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// 筛选栏的一个选项；[id] 为 null 表示「全部」。
typedef FilterChipOption = ({String? id, String name, int count});

/// 可折叠的筛选栏，首项固定为「全部」，单选或多选由调用方决定。
///
/// 收起时最多显示 [collapsedLines] 行，放不下时右侧出现箭头。点击箭头默认在原位展开，
/// 选择后自动收起；传入 [onExpand] 时改由调用方用 [FilterChipWrap] 在弹窗中展示全部选项。
class FilterChipBar extends StatefulWidget {
  /// 「全部」的数量。
  final int totalCount;

  /// 除「全部」外的选项，[FilterChipOption.id] 不为 null。
  final List<FilterChipOption> options;

  /// 已选选项；为空表示「全部」。
  final Set<String> selectedIds;

  /// 点击某个选项；null 表示点击「全部」。
  final ValueChanged<String?> onTap;

  /// 收起时最多显示的行数。
  final int collapsedLines;

  /// 点击箭头的回调；为 null 时在原位展开。
  final VoidCallback? onExpand;

  /// 选项 Key 的前缀，完整 Key 为 `前缀-id`，「全部」为 `前缀-all`。
  final String chipKeyPrefix;

  final EdgeInsetsGeometry padding;

  const FilterChipBar({
    super.key,
    required this.totalCount,
    required this.options,
    required this.selectedIds,
    required this.onTap,
    required this.chipKeyPrefix,
    this.collapsedLines = 1,
    this.onExpand,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
  }) : assert(collapsedLines > 0);

  @override
  State<FilterChipBar> createState() => _FilterChipBarState();
}

class _FilterChipBarState extends State<FilterChipBar> {
  static const _toggleSize = 40.0;
  static const _spacing = 8.0;

  /// 展开区最多占窗口高度的比例，超出后在区内滚动，避免矮窗口溢出。
  static const _maxExpandedHeightFactor = 0.4;

  bool _isExpanded = false;

  void _handleTap(String? id) {
    if (_isExpanded) setState(() => _isExpanded = false);
    widget.onTap(id);
  }

  bool _isSelected(FilterChipOption option) =>
      _isOptionSelected(option, widget.selectedIds);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final options = _withAllOption(l10n, widget.totalCount, widget.options);
    return Padding(
      padding: widget.padding,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textStyle = _OptionChip.textStyleOf(context);
          final widths = [
            for (final option in options)
              _OptionChip.measureWidth(context, option, textStyle),
          ];
          final allLines = _packLines(
            [for (var index = 0; index < options.length; index++) index],
            widths,
            constraints.maxWidth,
          );
          if (allLines.length <= widget.collapsedLines) {
            return _buildLines(allLines, options, textStyle);
          }
          final collapsedLines = _collapsedLines(
            options,
            widths,
            math.max(0, constraints.maxWidth - _toggleSize),
          );
          final visible = {for (final line in collapsedLines) ...line};
          final hasHiddenSelection =
              !_isExpanded &&
              options.indexed.any(
                (entry) => _isSelected(entry.$2) && !visible.contains(entry.$1),
              );
          final toggle = IconButton(
            constraints: const BoxConstraints.tightFor(
              width: _toggleSize,
              height: _toggleSize,
            ),
            padding: EdgeInsets.zero,
            style: IconButton.styleFrom(
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            tooltip: _isExpanded
                ? l10n.communityCollectionShowLess
                : l10n.communityCollectionShowMore,
            // 还有已选项没显示出来时用主题色提示。
            color: hasHiddenSelection
                ? Theme.of(context).colorScheme.primary
                : null,
            icon: Icon(_isExpanded ? Icons.expand_less : Icons.expand_more),
            onPressed:
                widget.onExpand ??
                () => setState(() => _isExpanded = !_isExpanded),
          );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _isExpanded
                    ? _buildExpanded()
                    : _buildLines(collapsedLines, options, textStyle),
              ),
              toggle,
            ],
          );
        },
      ),
    );
  }

  /// 按给定顺序逐行排列选项下标，放不下时换行；每行至少一项。
  List<List<int>> _packLines(
    List<int> indices,
    List<double> widths,
    double maxWidth,
  ) {
    final lines = <List<int>>[];
    var usedWidth = 0.0;
    for (final index in indices) {
      final nextWidth = usedWidth + _spacing + widths[index];
      if (lines.isEmpty || nextWidth > maxWidth) {
        lines.add([index]);
        usedWidth = widths[index];
      } else {
        lines.last.add(index);
        usedWidth = nextWidth;
      }
    }
    return lines;
  }

  /// 收起时显示的选项：始终包含「全部」和第一个已选项，其余已选项优先，
  /// 剩余空间按原顺序填充；显示顺序与展开时一致。
  List<List<int>> _collapsedLines(
    List<FilterChipOption> options,
    List<double> widths,
    double maxWidth,
  ) {
    final selected = [
      for (var index = 1; index < options.length; index++)
        if (_isSelected(options[index])) index,
    ];
    var visible = [0, ...selected.take(1)];
    bool tryAdd(int index) {
      final candidate = [...visible, index]..sort();
      final lineCount = _packLines(candidate, widths, maxWidth).length;
      if (lineCount > widget.collapsedLines) return false;
      visible = candidate;
      return true;
    }

    selected.skip(1).forEach(tryAdd);
    for (var index = 1; index < options.length; index++) {
      if (visible.contains(index)) continue;
      if (!tryAdd(index)) break;
    }
    final lines = _packLines(visible, widths, maxWidth);
    // 只有必须显示的两项超过一行时才会出现，此时同行显示并由后一项省略文字。
    return lines.length > widget.collapsedLines ? [visible] : lines;
  }

  Widget _buildLines(
    List<List<int>> lines,
    List<FilterChipOption> options,
    TextStyle textStyle,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: _spacing,
      children: [
        for (final line in lines)
          Row(
            spacing: _spacing,
            children: [
              for (final index in line.take(line.length - 1))
                _buildChip(options[index], textStyle),
              // 名称过长或系统字号很大时，由最后一项省略，避免溢出。
              Flexible(child: _buildChip(options[line.last], textStyle)),
            ],
          ),
      ],
    );
  }

  Widget _buildExpanded() {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _maxExpandedHeightFactor,
      ),
      child: SingleChildScrollView(
        primary: false,
        child: FilterChipWrap(
          totalCount: widget.totalCount,
          options: widget.options,
          selectedIds: widget.selectedIds,
          chipKeyPrefix: widget.chipKeyPrefix,
          onTap: _handleTap,
        ),
      ),
    );
  }

  Widget _buildChip(FilterChipOption option, TextStyle textStyle) {
    return _OptionChip(
      key: ValueKey('${widget.chipKeyPrefix}-${option.id ?? 'all'}'),
      option: option,
      textStyle: textStyle,
      isSelected: _isSelected(option),
      onTap: () => _handleTap(option.id),
    );
  }
}

List<FilterChipOption> _withAllOption(
  AppLocalizations l10n,
  int totalCount,
  List<FilterChipOption> options,
) => [
  (id: null, name: l10n.discoverCategoryAll, count: totalCount),
  ...options,
];

bool _isOptionSelected(FilterChipOption option, Set<String> selectedIds) =>
    option.id == null ? selectedIds.isEmpty : selectedIds.contains(option.id);

/// 自动换行显示「全部」和所有选项，用于原位展开和弹窗；参数含义同 [FilterChipBar]。
class FilterChipWrap extends StatelessWidget {
  final int totalCount;
  final List<FilterChipOption> options;
  final Set<String> selectedIds;
  final ValueChanged<String?> onTap;
  final String chipKeyPrefix;

  /// 未选中项的底色；为 null 时使用适合页面背景的默认颜色。
  final Color? unselectedColor;

  const FilterChipWrap({
    super.key,
    required this.totalCount,
    required this.options,
    required this.selectedIds,
    required this.onTap,
    required this.chipKeyPrefix,
    this.unselectedColor,
  });

  @override
  Widget build(BuildContext context) {
    final textStyle = _OptionChip.textStyleOf(context);
    return Wrap(
      spacing: _FilterChipBarState._spacing,
      runSpacing: _FilterChipBarState._spacing,
      children: [
        for (final option in _withAllOption(
          AppLocalizations.of(context)!,
          totalCount,
          options,
        ))
          _OptionChip(
            key: ValueKey('$chipKeyPrefix-${option.id ?? 'all'}'),
            option: option,
            textStyle: textStyle,
            isSelected: _isOptionSelected(option, selectedIds),
            unselectedColor: unselectedColor,
            onTap: () => onTap(option.id),
          ),
      ],
    );
  }
}

/// 单个选项。宽度只由文字和固定内边距决定，便于预先计算一行放得下几个。
class _OptionChip extends StatelessWidget {
  static const _horizontalPadding = 12.0;
  static const _minHeight = 40.0;

  final FilterChipOption option;
  final TextStyle textStyle;
  final bool isSelected;
  final Color? unselectedColor;
  final VoidCallback onTap;

  const _OptionChip({
    super.key,
    required this.option,
    required this.textStyle,
    required this.isSelected,
    this.unselectedColor,
    required this.onTap,
  });

  /// 选项的完整文字样式；测量和显示共用，保证宽度一致。
  static TextStyle textStyleOf(BuildContext context) {
    final style = DefaultTextStyle.of(context).style
        .merge(Theme.of(context).textTheme.labelLarge);
    return MediaQuery.boldTextOf(context)
        ? style.copyWith(fontWeight: FontWeight.bold)
        : style;
  }

  /// 选项名称和弱化显示的数量；测量和显示共用。
  static TextSpan _labelSpan(
    FilterChipOption option,
    TextStyle textStyle, {
    Color? countColor,
  }) {
    return TextSpan(
      text: option.name,
      style: textStyle,
      children: [
        TextSpan(
          text: ' ${option.count}',
          style: TextStyle(
            color: countColor,
            fontSize: 12,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );
  }

  static double measureWidth(
    BuildContext context,
    FilterChipOption option,
    TextStyle textStyle,
  ) {
    final painter = TextPainter(
      text: _labelSpan(option, textStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.localeOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width.ceilToDouble() + _horizontalPadding * 2;
    painter.dispose();
    return width;
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final unselectedColor =
        this.unselectedColor ??
        (colorScheme.brightness == Brightness.light
            ? colorScheme.surface
            : colorScheme.surfaceContainerHighest);
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? colorScheme.secondaryContainer : unselectedColor,
        borderRadius: BorderRadius.circular(8),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _minHeight),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: _horizontalPadding,
                vertical: 8,
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text.rich(
                  _labelSpan(
                    option,
                    textStyle.copyWith(
                      color: isSelected
                          ? colorScheme.onSecondaryContainer
                          : colorScheme.onSurface,
                    ),
                    countColor: colorScheme.onSurfaceVariant,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
