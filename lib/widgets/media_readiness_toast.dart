/// 原声无法播放时的统一提示：告诉用户素材当前的状态或下载进度。
///
/// 收藏列表、句子讲解页与意群试听都走这里，各页面不自行判断素材状态。
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/cloud_drive/cloud_item_ref.dart';
import '../features/media_readiness/media_failure_message.dart';
import '../features/media_readiness/media_provisioner.dart';
import '../features/media_readiness/media_readiness.dart';
import '../features/media_readiness/media_readiness_provider.dart';
import '../l10n/app_localizations.dart';
import '../providers/audio_library_provider.dart';
import '../services/app_logger.dart';
import 'app_toast.dart';
import 'cloud_access_gate.dart';

/// 素材 [audioItemId] 还在等待下载、正在下载或可以重新下载。
bool isMediaAwaitingDownload(WidgetRef ref, String audioItemId) =>
    switch (ref.read(mediaReadinessProvider(audioItemId))) {
      MediaNotDownloaded() ||
      MediaQueued() ||
      MediaDownloading() ||
      MediaFailed() => true,
      MediaChecking() ||
      MediaReady() ||
      MediaUnavailable() ||
      MediaFileMissing() ||
      MediaItemMissing() => false,
    };

/// 提示素材 [audioItemId] 不能播放的原因；未下载或下载失败时，点击提示即可下载。
void showMediaReadinessToast(
  BuildContext context,
  WidgetRef ref,
  String audioItemId,
) {
  final l10n = AppLocalizations.of(context)!;
  final readiness = ref.read(mediaReadinessProvider(audioItemId));
  AppLogger.log(
    'MediaReadiness',
    '提示素材状态 event=playback_unavailable item=$audioItemId '
        'readiness=${readiness.runtimeType}',
  );
  void download() => unawaited(_download(context, ref, audioItemId));
  final (String message, VoidCallback? onTap) = switch (readiness) {
    MediaNotDownloaded() => (l10n.mediaNotDownloadedTapToDownload, download),
    MediaFailed(:final error) => (
      [?mediaFailureDetail(l10n, error), l10n.mediaFailedTapToRetry].join('\n'),
      download,
    ),
    MediaQueued() => (l10n.mediaQueued, null),
    MediaDownloading(:final progress) => (
      mediaDownloadingText(l10n, progress),
      null,
    ),
    MediaUnavailable() => (l10n.communityFileUnavailable, null),
    MediaChecking() ||
    MediaReady() ||
    MediaFileMissing() ||
    MediaItemMissing() => (l10n.sentenceAudioUnavailable, null),
  };
  showAppToast(
    overlayState: Overlay.of(context, rootOverlay: true),
    message: message,
    onTap: onTap,
  );
}

/// 用户点击提示后开始下载；网盘素材先经过统一的授权门禁。
Future<void> _download(
  BuildContext context,
  WidgetRef ref,
  String audioItemId,
) async {
  if (!context.mounted) return;
  final item = ref.read(audioLibraryProvider.notifier).getItemById(audioItemId);
  if (item == null) return;
  if (!await ensureCloudAccess(context, ref, item) || !context.mounted) return;
  // 网盘素材放行时已由门禁发起下载。
  if (CloudItemRef.tryParse(item.podcastEnclosureUrl) == null) {
    unawaited(ref.read(mediaEnsurerProvider).ensure(audioItemId));
  }
  showAppToast(
    overlayState: Overlay.of(context, rootOverlay: true),
    message: AppLocalizations.of(context)!.audioDownloadInProgress,
  );
}
