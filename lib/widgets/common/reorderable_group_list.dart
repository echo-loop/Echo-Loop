import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../l10n/app_localizations.dart';

/// 可拖拽排序的分组列表。
///
/// 每组是独立的 [SliverReorderableList]，条目只能在组内移动：置顶项始终排在最前，
/// 拖拽时越过分组边界会自然停在边缘。所有组共用一个滚动视图，拖到边缘时自动滚动，
/// 列表项按需构建。
///
/// 拖动手柄立即开始拖拽。条目其它位置同样可以拖拽：鼠标按住即可拖动，触屏需长按。
class ReorderableGroupList<T> extends StatelessWidget {
  const ReorderableGroupList({
    super.key,
    required this.groups,
    required this.idOf,
    required this.itemBuilder,
    required this.onReordered,
    required this.itemMargin,
    this.padding = EdgeInsets.zero,
    this.controller,
  });

  final List<List<T>> groups;

  /// 条目的唯一标识，用作 Key，并在拖拽期间定位条目。
  final String Function(T item) idOf;

  /// 构建条目；[dragHandle] 需要放进条目内，尺寸由条目决定。
  final Widget Function(BuildContext context, T item, Widget dragHandle)
  itemBuilder;

  /// 排序变化后回调全部分组的完整新顺序。
  final ValueChanged<List<T>> onReordered;

  /// 条目卡片自带的外边距，拖拽时的阴影据此贴合卡片。
  final EdgeInsets itemMargin;

  final EdgeInsets padding;
  final ScrollController? controller;

  void _replaceGroup(int groupIndex, List<T> reordered) {
    onReordered([
      for (var i = 0; i < groups.length; i++)
        ...(i == groupIndex ? reordered : groups[i]),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(
      controller: controller,
      slivers: [
        SliverPadding(padding: EdgeInsets.only(top: padding.top)),
        for (var i = 0; i < groups.length; i++)
          SliverPadding(
            key: ValueKey('reorderable_group_$i'),
            padding: EdgeInsets.only(left: padding.left, right: padding.right),
            sliver: _ReorderableGroup<T>(
              items: groups[i],
              idOf: idOf,
              itemBuilder: itemBuilder,
              itemMargin: itemMargin,
              onReordered: (reordered) => _replaceGroup(i, reordered),
            ),
          ),
        SliverPadding(padding: EdgeInsets.only(bottom: padding.bottom)),
      ],
    );
  }
}

class _ReorderableGroup<T> extends StatefulWidget {
  const _ReorderableGroup({
    required this.items,
    required this.idOf,
    required this.itemBuilder,
    required this.itemMargin,
    required this.onReordered,
  });

  final List<T> items;
  final String Function(T item) idOf;
  final Widget Function(BuildContext context, T item, Widget dragHandle)
  itemBuilder;
  final EdgeInsets itemMargin;
  final ValueChanged<List<T>> onReordered;

  @override
  State<_ReorderableGroup<T>> createState() => _ReorderableGroupState<T>();
}

class _ReorderableGroupState<T> extends State<_ReorderableGroup<T>> {
  /// 正在拖拽的条目。后台同步可能在拖拽途中更新列表，落下时按标识而非旧下标定位。
  ({String id, int index})? _dragged;

  @override
  void didUpdateWidget(covariant _ReorderableGroup<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 条目数量变化时框架会取消当前拖拽，且不触发结束回调。
    if (widget.items.length != oldWidget.items.length) _dragged = null;
  }

  void _handleReorderStart(int index) {
    HapticFeedback.mediumImpact();
    _dragged = (id: widget.idOf(widget.items[index]), index: index);
  }

  void _handleReorderEnd(int insertIndex) {
    HapticFeedback.selectionClick();
    // 插入点按移除前的下标计算，等于原位置或其后一位都表示没有移动，不会再有排序回调。
    final index = _dragged?.index;
    if (insertIndex == index || insertIndex - 1 == index) _dragged = null;
  }

  void _handleReorderItem(int oldIndex, int newIndex) {
    final draggedId = _dragged?.id;
    _dragged = null;
    final items = [...widget.items];
    // 无障碍操作直接触发排序，没有拖拽过程，此时使用下标。
    final currentIndex = draggedId == null
        ? oldIndex
        : items.indexWhere((item) => widget.idOf(item) == draggedId);
    if (currentIndex < 0) return;
    final item = items.removeAt(currentIndex);
    items.insert(newIndex.clamp(0, items.length), item);
    widget.onReordered(items);
  }

  @override
  Widget build(BuildContext context) {
    return SliverReorderableList(
      itemCount: widget.items.length,
      onReorderStart: _handleReorderStart,
      onReorderEnd: _handleReorderEnd,
      onReorderItem: _handleReorderItem,
      proxyDecorator: (child, _, animation) => _DragProxy(
        animation: animation,
        margin: widget.itemMargin,
        child: child,
      ),
      itemBuilder: (context, index) {
        final item = widget.items[index];
        return _ItemDragStartListener(
          key: ValueKey(widget.idOf(item)),
          index: index,
          child: widget.itemBuilder(context, item, _DragHandle(index: index)),
        );
      },
    );
  }
}

/// 让整个条目响应拖拽，并按指针类型选择触发方式。
///
/// 鼠标不靠拖动滚动，按住即可拖动。触屏上滑动用于滚动列表，因此需长按才开始拖拽。
class _ItemDragStartListener extends StatelessWidget {
  const _ItemDragStartListener({
    super.key,
    required this.index,
    required this.child,
  });

  final int index;
  final Widget child;

  void _startDrag(BuildContext context, PointerDownEvent event) {
    final MultiDragGestureRecognizer recognizer =
        event.kind == PointerDeviceKind.mouse
        ? ImmediateMultiDragGestureRecognizer(debugOwner: this)
        : DelayedMultiDragGestureRecognizer(debugOwner: this);
    SliverReorderableList.of(context).startItemDragReorder(
      index: index,
      event: event,
      recognizer: recognizer
        ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (event) => _startDrag(context, event),
      child: child,
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle({required this.index});

  static const _iconAsset = 'assets/icon/grip-vertical.svg';
  static const _iconSize = 20.0;

  final int index;

  @override
  Widget build(BuildContext context) {
    return ReorderableDragStartListener(
      index: index,
      child: MouseRegion(
        cursor: SystemMouseCursors.grab,
        child: ColoredBox(
          // 透明底色让手柄整块区域都能响应拖拽，不限于图标本身。
          color: Colors.transparent,
          child: Center(
            child: SvgPicture.asset(
              _iconAsset,
              key: const ValueKey('reorder_drag_handle'),
              width: _iconSize,
              height: _iconSize,
              semanticsLabel: AppLocalizations.of(context)!.dragToReorder,
              // 与条目平时的「更多」图标同等弱化，避免抢占标题的视觉重心。
              colorFilter: ColorFilter.mode(
                Theme.of(context).colorScheme.onSurfaceVariant
                    .withValues(alpha: 0.5),
                BlendMode.srcIn,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 拖拽中跟随手指的条目：轻微放大并浮起。
class _DragProxy extends StatelessWidget {
  const _DragProxy({
    required this.animation,
    required this.margin,
    required this.child,
  });

  static const _scaleDelta = 0.02;
  static const _elevation = 8.0;

  final Animation<double> animation;
  final EdgeInsets margin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final progress = Curves.easeInOut.transform(animation.value);
        return Transform.scale(
          scale: 1 + _scaleDelta * progress,
          child: Stack(
            children: [
              // 置顶卡片底色半透明，需要不透明底板，避免透出下方条目。
              Positioned.fill(
                child: Padding(
                  padding: margin,
                  child: Material(
                    elevation: _elevation * progress,
                    color: Theme.of(context).colorScheme.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
              ),
              Material(type: MaterialType.transparency, child: child),
            ],
          ),
        );
      },
    );
  }
}
