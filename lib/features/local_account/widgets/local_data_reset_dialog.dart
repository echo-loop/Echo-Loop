import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';

/// 清空本机数据的实现；测试替换为不触碰真实文件与数据库的版本。
typedef LocalDataResetter = Future<void> Function(ProviderContainer container);

/// 显示不可关闭的进度弹窗并清空本机数据，结束后关闭弹窗；失败原样抛出。
Future<void> resetLocalDataWithProgress(
  BuildContext context,
  LocalDataResetter resetData,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final navigator = Navigator.of(context, rootNavigator: true);
  final message = AppLocalizations.of(context)!.authResettingLocalData;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ResettingDialog(message: message),
    ),
  );
  try {
    await resetData(container);
  } finally {
    navigator.pop();
  }
}

/// 清空期间的阻塞提示，不可返回或点击关闭。
class _ResettingDialog extends StatelessWidget {
  const _ResettingDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }
}
