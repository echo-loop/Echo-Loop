import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../../models/collection.dart';
import '../cloud_drive/cloud_drive_sync_key.dart';
import '../podcast/podcast_sync_key.dart';

/// 合集在手动排序中的稳定标识。
///
/// 订阅类合集在每台设备上的本地 ID 不同，必须用各设备一致的来源信息标识；
/// 自建合集只存在于本机，使用本地 ID，不参与同步。
final class CollectionOrderKey {
  const CollectionOrderKey._();

  static const _syncedPrefix = 'sub:';
  static const _localPrefix = 'local:';

  /// 来源键（播客链接、网盘路径）最长 2048 字节，取摘要以控制偏好文档体积。
  static const _digestLength = 16;

  /// [Collection] 不可变，按实例缓存，避免每次排序重复计算摘要。
  static final _cache = Expando<String>();

  static String of(Collection collection) =>
      _cache[collection] ??= _derive(collection);

  /// 该标识是否在各设备间一致，可以同步。
  static bool isSynced(String key) => key.startsWith(_syncedPrefix);

  static String _derive(Collection collection) {
    final sourceKey = switch (collection.source) {
      CollectionSource.local => null,
      CollectionSource.community => collection.remoteId?.toLowerCase(),
      CollectionSource.podcast => PodcastSyncKey.derive(
        inputUrl: collection.podcastInputUrl,
        feedUrl: collection.podcastFeedUrl,
      )?.value,
      CollectionSource.cloudDrive => switch (collection.cloudFolder) {
        final folder? => CloudDriveSyncKey.of(folder),
        null => null,
      },
    };
    if (sourceKey == null) return '$_localPrefix${collection.id}';
    final digest = sha256.convert(
      utf8.encode('${collection.source.storageValue}|$sourceKey'),
    );
    return '$_syncedPrefix${digest.toString().substring(0, _digestLength)}';
  }
}
