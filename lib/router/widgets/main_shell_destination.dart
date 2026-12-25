import 'package:flutter/material.dart';

import '../../features/subscription/widgets/member_tab_badge.dart';
import '../../l10n/app_localizations.dart';
import '../../theme/app_theme.dart';
import '../../widgets/common/svg_action_icon.dart';

/// 主导航的一个标签，底部导航栏和宽屏侧栏共用。
class MainShellDestination {
  const MainShellDestination({
    required this.assetName,
    required this.label,
    this.showsMemberBadge = false,
  });

  final String assetName;
  final String label;
  final bool showsMemberBadge;
}

/// 主导航的全部标签；顺序必须与路由中各分支的顺序一致。
List<MainShellDestination> mainShellDestinations(AppLocalizations l10n) => [
  MainShellDestination(
    assetName: 'assets/icon/library.svg',
    label: l10n.library,
  ),
  MainShellDestination(
    assetName: 'assets/icon/book-open.svg',
    label: l10n.study,
  ),
  MainShellDestination(
    assetName: 'assets/icon/bookmark.svg',
    label: l10n.favorites,
  ),
  MainShellDestination(
    assetName: 'assets/icon/account-round.svg',
    label: l10n.profile,
    showsMemberBadge: true,
  ),
];

/// 主导航标签的图标，包含选中色和会员角标。
class MainShellDestinationIcon extends StatelessWidget {
  const MainShellDestinationIcon({
    super.key,
    required this.destination,
    required this.isSelected,
  });

  final MainShellDestination destination;
  final bool isSelected;

  @override
  Widget build(BuildContext context) {
    final icon = SvgActionIcon(
      assetName: destination.assetName,
      color: isSelected ? AppTheme.navActiveColor : null,
    );
    return destination.showsMemberBadge ? MemberTabBadge(child: icon) : icon;
  }
}
