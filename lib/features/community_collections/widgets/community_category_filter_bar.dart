import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../models/community_collection_category.dart';

typedef _CategoryOption = ({String? id, String name, int count});

/// 发现页的类别筛选栏，单选。
///
/// 默认只显示一行放得下的类别，点击右侧箭头展开全部；选择后自动收起。
class CommunityCategoryFilterBar extends StatefulWidget {
  final CommunityCollectionCategoryList categories;

  /// 当前类别；null 表示「全部」。
  final String? selectedCategoryId;
  final ValueChanged<String?> onSelected;

  const CommunityCategoryFilterBar({
    super.key,
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelected,
  });

  @override
  State<CommunityCategoryFilterBar> createState() =>
      _CommunityCategoryFilterBarState();
}

class _CommunityCategoryFilterBarState
    extends State<CommunityCategoryFilterBar> {
  static const _spacing = 8.0;
  static const _toggleSize = 40.0;

  /// 展开区最多占窗口高度的比例，超出后在区内滚动，避免矮窗口溢出。
  static const _maxExpandedHeightFactor = 0.4;

  bool _isExpanded = false;

  void _select(String? categoryId) {
    setState(() => _isExpanded = false);
    // 重复选择当前类别时不重新加载。
    if (categoryId != widget.selectedCategoryId) widget.onSelected(categoryId);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageTag = Localizations.localeOf(context).toLanguageTag();
    final options = <_CategoryOption>[
      (
        id: null,
        name: l10n.discoverCategoryAll,
        count: widget.categories.totalCollectionCount,
      ),
      for (final category in widget.categories.items)
        (
          id: category.id,
          name: category.nameFor(languageTag),
          count: category.collectionCount,
        ),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textStyle = _CategoryChip.textStyleOf(context);
          final widths = [
            for (final option in options)
              _CategoryChip.measureWidth(context, option, textStyle),
          ];
          final totalWidth =
              widths.fold(0.0, (sum, width) => sum + width) +
              _spacing * (options.length - 1);
          if (totalWidth <= constraints.maxWidth) {
            return _buildSingleLine(options, textStyle);
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _isExpanded
                    ? _buildAllLines(options, textStyle)
                    : _buildSingleLine(
                        _fittingOptions(
                          options,
                          widths,
                          constraints.maxWidth - _toggleSize,
                        ),
                        textStyle,
                      ),
              ),
              IconButton(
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
                icon: Icon(_isExpanded ? Icons.expand_less : Icons.expand_more),
                onPressed: () => setState(() => _isExpanded = !_isExpanded),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 收起时显示的类别：按原顺序取放得下的部分，并始终包含「全部」和当前类别。
  List<_CategoryOption> _fittingOptions(
    List<_CategoryOption> options,
    List<double> widths,
    double maxWidth,
  ) {
    final selectedIndex = options.indexWhere(
      (option) => option.id == widget.selectedCategoryId,
    );
    final visible = <int>{0, if (selectedIndex > 0) selectedIndex};
    var usedWidth = visible.fold(
      -_spacing,
      (sum, index) => sum + widths[index] + _spacing,
    );
    for (var index = 1; index < options.length; index++) {
      if (visible.contains(index)) continue;
      usedWidth += widths[index] + _spacing;
      if (usedWidth > maxWidth) break;
      visible.add(index);
    }
    return [
      for (final (index, option) in options.indexed)
        if (visible.contains(index)) option,
    ];
  }

  Widget _buildSingleLine(List<_CategoryOption> options, TextStyle textStyle) {
    return Row(
      spacing: _spacing,
      children: [
        for (final option in options.take(options.length - 1))
          _buildChip(option, textStyle),
        // 名称过长或系统字号很大时，由最后一项省略，避免溢出。
        Flexible(child: _buildChip(options.last, textStyle)),
      ],
    );
  }

  Widget _buildAllLines(List<_CategoryOption> options, TextStyle textStyle) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * _maxExpandedHeightFactor,
      ),
      child: SingleChildScrollView(
        primary: false,
        child: Wrap(
          spacing: _spacing,
          runSpacing: _spacing,
          children: [
            for (final option in options) _buildChip(option, textStyle),
          ],
        ),
      ),
    );
  }

  Widget _buildChip(_CategoryOption option, TextStyle textStyle) {
    return _CategoryChip(
      key: ValueKey('community-category-${option.id ?? 'all'}'),
      option: option,
      textStyle: textStyle,
      isSelected: option.id == widget.selectedCategoryId,
      onTap: () => _select(option.id),
    );
  }
}

/// 单个类别标签。宽度只由文字和固定内边距决定，便于预先计算一行放得下几个。
class _CategoryChip extends StatelessWidget {
  static const _horizontalPadding = 12.0;
  static const _minHeight = 40.0;

  final _CategoryOption option;
  final TextStyle textStyle;
  final bool isSelected;
  final VoidCallback onTap;

  const _CategoryChip({
    super.key,
    required this.option,
    required this.textStyle,
    required this.isSelected,
    required this.onTap,
  });

  /// 标签的完整文字样式；测量和显示共用，保证宽度一致。
  static TextStyle textStyleOf(BuildContext context) {
    final style = DefaultTextStyle.of(context).style
        .merge(Theme.of(context).textTheme.labelLarge);
    return MediaQuery.boldTextOf(context)
        ? style.copyWith(fontWeight: FontWeight.bold)
        : style;
  }

  /// 类别名称和弱化显示的合集数量；测量和显示共用。
  static TextSpan _labelSpan(
    _CategoryOption option,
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
    _CategoryOption option,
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
    final unselectedColor = colorScheme.brightness == Brightness.light
        ? colorScheme.surface
        : colorScheme.surfaceContainerHighest;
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
