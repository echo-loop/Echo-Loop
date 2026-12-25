import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';
import 'main_shell_destination.dart';
import 'navigation_item_highlight.dart';

const _railMinWidth = 80.0;

/// 主导航侧栏；图标在上、文字在下，始终同时显示。
///
/// 不使用 [NavigationRail]：它的悬停和点按高亮只覆盖图标，且范围不可配置。
class MainShellNavigationRail extends StatelessWidget {
  const MainShellNavigationRail({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    if (l10n == null) {
      throw FlutterError('MainShellNavigationRail requires AppLocalizations.');
    }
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
          child: SizedBox(
            height: double.infinity,
            // 窗口较矮或系统字号较大时可滚动，避免溢出。
            child: SingleChildScrollView(
              child: ConstrainedBox(
                constraints: const BoxConstraints(minWidth: _railMinWidth),
                // 文字较长或系统字号较大时，侧栏随最宽的一项变宽。
                child: IntrinsicWidth(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 8),
                      for (final (index, destination) in destinations.indexed)
                        _MainShellRailItem(
                          destination: destination,
                          indexLabel: MaterialLocalizations.of(context)
                              .tabLabel(
                                tabIndex: index + 1,
                                tabCount: destinations.length,
                              ),
                          isSelected: index == selectedIndex,
                          onTap: () => onDestinationSelected(index),
                        ),
                    ],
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

/// 侧栏中的一项；高亮和点击范围都覆盖图标与文字。
class _MainShellRailItem extends StatelessWidget {
  const _MainShellRailItem({
    required this.destination,
    required this.indexLabel,
    required this.isSelected,
    required this.onTap,
  });

  final MainShellDestination destination;

  /// 供读屏使用的位置说明，如「第 1 个标签，共 4 个」。
  final String indexLabel;
  final bool isSelected;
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
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Column(
                  children: [
                    MainShellDestinationIcon(
                      destination: destination,
                      isSelected: isSelected,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      destination.label,
                      maxLines: 1,
                      style: isSelected
                          ? railTheme.selectedLabelTextStyle
                          : railTheme.unselectedLabelTextStyle,
                    ),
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
