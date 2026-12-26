/// 置顶角标：叠放在合集或素材卡片右上角的图钉。
library;

import 'package:flutter/material.dart';

import '../../theme/app_theme.dart';
import 'svg_action_icon.dart';

/// 置顶角标，倾斜角度和颜色与菜单内的图钉一致。
///
/// 须放在 [Stack] 中；不响应点击，避免遮挡卡片和右侧菜单。
class PinnedBadge extends StatelessWidget {
  const PinnedBadge({super.key});

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: 6,
      right: 6,
      child: IgnorePointer(
        child: Transform.rotate(
          angle: 0.52,
          child: const SvgActionIcon(
            assetName: 'assets/icon/pin.svg',
            size: 14,
            color: AppTheme.pinColor,
          ),
        ),
      ),
    );
  }
}
