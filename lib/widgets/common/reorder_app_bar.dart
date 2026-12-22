import 'package:flutter/material.dart';

import '../../l10n/app_localizations.dart';

/// 手动排序模式的顶部栏。每次拖拽都会立即保存，因此只需要「完成」。
class ReorderAppBar extends StatelessWidget implements PreferredSizeWidget {
  const ReorderAppBar({super.key, required this.onDone});

  final VoidCallback onDone;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AppBar(
      automaticallyImplyLeading: false,
      title: Text(l10n.sortManual),
      actions: [
        TextButton(onPressed: onDone, child: Text(l10n.done)),
        const SizedBox(width: 8),
      ],
    );
  }
}
