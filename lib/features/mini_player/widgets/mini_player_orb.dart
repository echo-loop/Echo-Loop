import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../../l10n/app_localizations.dart';

/// 字幕和画面都关闭时的极简形态：圆形应用标志。
class MiniPlayerOrb extends StatelessWidget {
  const MiniPlayerOrb({super.key, required this.onActivate});

  /// 触摸或读屏操作时展开控制条；鼠标悬停由外层处理。
  final VoidCallback onActivate;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: AppLocalizations.of(context)!.miniPlayerShowControls,
    onTap: onActivate,
    child: Padding(
      padding: const EdgeInsets.all(7),
      child: SvgPicture.asset(
        'assets/icon/app-icon.svg',
        excludeFromSemantics: true,
      ),
    ),
  );
}
