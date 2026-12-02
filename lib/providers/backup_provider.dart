import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../database/providers.dart';
import '../services/backup/backup_manifest.dart';
import '../services/backup/backup_progress.dart';
import '../services/backup/backup_service.dart';
import '../services/app_logger.dart';
import 'audio_library_provider.dart';
import 'collection_provider.dart';
import 'learning_progress_provider.dart';
import 'package_info_provider.dart';
import 'tag_provider.dart';

/// BackupService Provider
final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(ref.watch(appDatabaseProvider));
});

/// 导出数据，返回生成的 ZIP 文件路径
///
/// [onProgress] 回调报告进度。
Future<String> performExport(
  WidgetRef ref, {
  void Function(BackupProgress)? onProgress,
}) async {
  final service = ref.read(backupServiceProvider);
  final packageInfo = ref.read(packageInfoProvider);
  final tempDir = await getTemporaryDirectory();

  return service.exportData(
    outputDir: tempDir.path,
    appVersion: packageInfo.version,
    platform: _currentPlatform,
    onProgress: onProgress,
  );
}

/// 读取备份文件 manifest（导入前预览用）
Future<BackupManifest> readBackupManifest(WidgetRef ref, String path) {
  return ref.read(backupServiceProvider).readManifest(path);
}

/// 恢复备份中的本地合集数据。
///
/// 备份只包含本地合集及其音频、字幕和学习进度，恢复以合并方式写入当前数据库：备份中
/// 同 id 的数据覆盖本机，其它本机数据、社区合集、播客订阅、收藏与设置保持不变。
/// 恢复不涉及同步身份，因此不需要登录，也不需要关闭数据库。
Future<BackupManifest> performImport(
  WidgetRef ref,
  String zipPath, {
  void Function(BackupProgress)? onProgress,
}) async {
  final service = ref.read(backupServiceProvider);
  PreparedBackupImport? prepared;
  try {
    prepared = await service.prepareImport(
      zipPath: zipPath,
      onProgress: onProgress,
    );
    await service.applyPreparedImport(prepared, onProgress: onProgress);
    await _reloadDatabaseProviders(ref);
    AppLogger.log('Backup', 'restore_committed');
    return prepared.manifest;
  } catch (error, stackTrace) {
    AppLogger.log('Backup', 'restore_provider_failed error=$error');
    AppLogger.log('Backup', 'restore_provider_failed stackTrace=$stackTrace');
    rethrow;
  } finally {
    await prepared?.dispose();
  }
}

/// 恢复合并写入后重新加载恢复页依赖的核心数据。
Future<void> _reloadDatabaseProviders(WidgetRef ref) async {
  await ref.read(audioLibraryProvider.notifier).loadLibrary();
  await ref.read(collectionListProvider.notifier).loadCollections();
  await ref.read(tagListProvider.notifier).loadTags();
  await ref.read(learningProgressProvider.notifier).loadAll();
}

/// 获取当前平台标识
String get _currentPlatform {
  if (Platform.isIOS) return 'ios';
  if (Platform.isMacOS) return 'macos';
  if (Platform.isAndroid) return 'android';
  return defaultTargetPlatform.name;
}
