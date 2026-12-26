/// 网盘授权门禁的统一界面入口。
///
/// 打开网盘素材、刷新网盘目录等场景遇到授权问题时都走这里，各页面不自行判断或弹窗。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/cloud_drive/cloud_access.dart';
import '../features/cloud_drive/cloud_failure.dart';
import '../features/cloud_drive/cloud_item_ref.dart';
import '../features/cloud_drive/cloud_subscriptions.dart';
import '../features/media_readiness/media_provisioner.dart';
import '../l10n/app_localizations.dart';
import '../models/audio_item.dart';
import '../services/app_logger.dart';
import 'app_toast.dart';
import 'import_audio_sheet.dart' show cloudFailureMessage, reconnectCloudDrive;

/// 打开 [item] 前调用，返回是否可以继续打开。
///
/// - 非网盘素材、已下载的素材：直接放行，离线也能使用。
/// - 未授权或账号不符：引导连接绑定的账号，连接成功才放行。
/// - 网络等其它失败：放行，由目标页面按下载失败展示并提供重试，与播客一致。
///
/// 放行未下载的网盘素材时一并发起下载，之前因未授权而失败的下载也会重试。
Future<bool> ensureCloudAccess(
  BuildContext context,
  WidgetRef ref,
  AudioItem item,
) async {
  final file = CloudItemRef.tryParse(item.podcastEnclosureUrl);
  if (file == null || item.isAudioReady) return true;

  final failure = await _withBusyOverlay(
    context,
    () => ref.read(cloudAccessProvider).check(item),
  );
  if (!context.mounted) return false;
  if (failure != null && failure.requiresReconnect) {
    final connected = await reconnectCloudAccount(
      context,
      accountId: file.accountId,
      reason: failure,
    );
    if (!connected || !context.mounted) return false;
    // 未授权期间目录没有刷新，连接后补上文件名、字幕等信息。
    unawaited(
      ref
          .read(cloudSubscriptionsProvider)
          .refreshAccount(file.provider, file.accountId),
    );
  }
  unawaited(ref.read(mediaEnsurerProvider).ensure(item.id));
  return true;
}

/// 引导用户连接网盘账号 [accountId]，返回是否连接成功。
Future<bool> reconnectCloudAccount(
  BuildContext context, {
  required String? accountId,
  required CloudFailure reason,
}) async {
  AppLogger.log(
    'CloudAccess',
    '引导连接网盘 event=reconnect_requested reason=${reason.name}',
  );
  final connected =
      await reconnectCloudDrive(context, expectedAccount: accountId) ?? false;
  AppLogger.log(
    'CloudAccess',
    '连接网盘结束 event=reconnect_finished connected=$connected',
  );
  return connected;
}

/// 提示无需重新连接即可重试的网盘失败。
void showCloudFailure(BuildContext context, CloudFailure failure) =>
    showAppToast(
      overlayState: Overlay.of(context),
      message: cloudFailureMessage(AppLocalizations.of(context)!, failure),
    );

/// 执行期间拦截点击，避免重复打开；超过片刻才显示进度，快速完成时不闪烁。
Future<T> _withBusyOverlay<T>(
  BuildContext context,
  Future<T> Function() run,
) async {
  final entry = OverlayEntry(
    builder: (_) => Stack(
      children: [
        const ModalBarrier(dismissible: false),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 600),
            curve: const Interval(0.5, 1),
            builder: (_, opacity, child) =>
                Opacity(opacity: opacity, child: child),
            child: const CircularProgressIndicator(),
          ),
        ),
      ],
    ),
  );
  Overlay.of(context, rootOverlay: true).insert(entry);
  try {
    return await run();
  } finally {
    entry
      ..remove()
      ..dispose();
  }
}
