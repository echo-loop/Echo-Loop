import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../providers/desktop_sidebar_provider.dart';
import 'main_shell_destination.dart';
import 'navigation_item_highlight.dart';

const _compactRailWidth = 72.0;
const _expandedRailWidth = 172.0;
const _railItemHeight = 44.0;

/// 主导航侧栏；显示时始终允许用户收起或展开文字标签。
///
/// 不使用 [NavigationRail]：它的悬停和点按高亮只覆盖图标，且范围不可配置。
class MainShellNavigationRail extends ConsumerWidget {
  const MainShellNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    if (l10n == null) {
      throw FlutterError('MainShellNavigationRail requires AppLocalizations.');
    }
    final isExpanded = ref.watch(desktopSidebarExpandedProvider);
    final theme = Theme.of(context);
    final destinations = mainShellDestinations(l10n);

    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: Material(
        key: const ValueKey('main-shell-navigation-rail'),
        color:
            theme.navigationRailTheme.backgroundColor ??
            theme.colorScheme.surface,
        child: SafeArea(
          right: false,
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: isExpanded ? 1 : 0),
            duration: kThemeAnimationDuration,
            curve: Curves.easeInOut,
            builder: (context, expansion, _) => ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: lerpDouble(
                  _compactRailWidth,
                  _expandedRailWidth,
                  expansion,
                )!,
              ),
              // 文字较长或系统字号较大时，侧栏随最宽的一项变宽。
              child: IntrinsicWidth(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    for (final (index, destination) in destinations.indexed)
                      _MainShellRailItem(
                        destination: destination,
                        indexLabel: MaterialLocalizations.of(context).tabLabel(
                          tabIndex: index + 1,
                          tabCount: destinations.length,
                        ),
                        isSelected: index == selectedIndex,
                        expansion: expansion,
                        onTap: () => onDestinationSelected(index),
                      ),
                    const Spacer(),
                    _MainShellSidebarToggle(
                      isExpanded: isExpanded,
                      expansion: expansion,
                      l10n: l10n,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 侧栏中的一项；高亮和点击范围都覆盖图标与文字。
class _MainShellRailItem extends StatelessWidget {
  const _MainShellRailItem({
    required this.destination,
    required this.indexLabel,
    required this.isSelected,
    required this.expansion,
    required this.onTap,
  });

  final MainShellDestination destination;

  /// 供读屏使用的位置说明，如「第 1 个标签，共 4 个」。
  final String indexLabel;
  final bool isSelected;

  /// 侧栏展开进度：0 为收起，1 为完全展开。
  final double expansion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final railTheme = NavigationRailTheme.of(context);

    return Semantics(
      container: true,
      selected: isSelected,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          NavigationItemHighlight(
            child: InkWell(
              onTap: onTap,
              // 高亮由 NavigationItemHighlight 统一绘制。
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              splashFactory: NoSplash.splashFactory,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: _railItemHeight),
                child: Row(
                  children: [
                    SizedBox(
                      width: _compactRailWidth,
                      child: Center(
                        child: MainShellDestinationIcon(
                          destination: destination,
                          isSelected: isSelected,
                        ),
                      ),
                    ),
                    // 收起后仍保留在组件树中，供读屏读取名称。
                    ClipRect(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        widthFactor: expansion,
                        heightFactor: 1,
                        child: Opacity(
                          opacity: const Interval(0, 0.25).transform(expansion),
                          alwaysIncludeSemantics: true,
                          child: Text(
                            destination.label,
                            maxLines: 1,
                            style: isSelected
                                ? railTheme.selectedLabelTextStyle
                                : railTheme.unselectedLabelTextStyle,
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 8 * expansion),
                  ],
                ),
              ),
            ),
          ),
          Semantics(label: indexLabel),
        ],
      ),
    );
  }
}

/// 收起或展开侧栏的按钮；展开时靠右，收起时与图标居中对齐。
class _MainShellSidebarToggle extends ConsumerWidget {
  const _MainShellSidebarToggle({
    required this.isExpanded,
    required this.expansion,
    required this.l10n,
  });

  final bool isExpanded;
  final double expansion;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Padding(
      padding: EdgeInsets.only(right: 8 * expansion, bottom: 16),
      child: Align(
        alignment: Alignment(expansion, 0),
        heightFactor: 1,
        child: IconButton(
          key: const ValueKey('main-shell-sidebar-toggle'),
          tooltip: isExpanded ? l10n.collapseSidebar : l10n.expandSidebar,
          icon: Icon(
            isExpanded
                ? Icons.keyboard_double_arrow_left
                : Icons.keyboard_double_arrow_right,
          ),
          onPressed: () => unawaited(
            ref
                .read(desktopSidebarExpandedProvider.notifier)
                .setExpanded(!isExpanded),
          ),
        ),
      ),
    );
  }
}
