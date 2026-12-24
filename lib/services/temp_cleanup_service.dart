/// 临时目录清理服务。
///
/// 录音文件、导出/导入临时目录等在 app 非正常退出时可能残留，
/// 提供统一的清理入口供启动时和手动清缓存时调用。
///
/// 录音写在 `getTemporaryDirectory()` 的专用子目录。iOS/macOS 旧版本写在
/// `NSTemporaryDirectory()`（沙盒根/tmp/），两处都要清理。
///
/// 注意：`Library/Caches` 是系统与各框架共享目录，其中含 `URLSession.shared`
/// (NSURLCache) 正在打开的 SQLite 缓存库 `<bundleId>/Cache.db`。**禁止整目录删除**，
/// 否则文件被 unlink 后 URLSession 再写缓存会报 disk I/O error（SQLITE_IOERR）。
/// 故对 `Library/Caches` 只清 app 自建的导出/导入临时目录（按前缀白名单），
/// 网络图片缓存由 `flutter_cache_manager` 的 `emptyCache()` API 负责（见调用方）。
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../utils/file_size.dart';
import '../utils/app_data_dir.dart';
import 'app_logger.dart';
import 'record_speech_practice_backend.dart';

/// 清理结果。
class CleanupResult {
  const CleanupResult({required this.freedBytes});

  /// 释放的字节数。
  final int freedBytes;
}

/// 启动时清理：删除录音目录和沙盒根/tmp/ 中超过 [minAge] 的文件。
///
/// [minAge] 默认 60 秒，防止极端情况下删掉刚创建的录音文件。
Future<CleanupResult> cleanupRecordingTempFiles({
  Duration minAge = const Duration(seconds: 60),
}) async {
  var totalBytes = 0;
  for (final dir in [await _getRecordingDir(), await _getNsTmpDir()]) {
    if (dir == null) continue;
    totalBytes += (await _cleanupDirectory(dir, minAge: minAge)).freedBytes;
  }
  return CleanupResult(freedBytes: totalBytes);
}

/// 启动时清理：删除 `Library/Caches` 中超过 [minAge] 的分享导出临时目录。
///
/// PDF 分享的临时文件不能在分享后立即删除（macOS 的 `shareXFiles` 在
/// AirDrop 传输开始前就 resolve，见 pdf_preview_screen `_share`），
/// 日志分享同理。故由此处兜底回收。默认 1 天：远大于任何在途分享的时长，
/// 不会删到正在传输的文件。
Future<CleanupResult> cleanupStalePdfExportTemp({
  Duration minAge = const Duration(days: 1),
}) async {
  try {
    final cachesDir = await getTemporaryDirectory();
    return await _cleanupDirectory(
      cachesDir,
      minAge: minAge,
      nameFilter: _isShareExportTemp,
    );
  } catch (_) {
    return const CleanupResult(freedBytes: 0);
  }
}

/// 启动时清理：删除 app 数据目录中超过 [minAge] 的百度网盘临时下载。
///
/// 百度网盘下载为了支持失败后续传，会在 `tmp/baidu_netdisk` 下保留
/// `.part` 和 `.part.meta.json`。短期保留有续传价值；超过 1 天后按临时缓存回收。
Future<CleanupResult> cleanupStaleBaiduNetdiskTemp({
  Duration minAge = const Duration(days: 1),
  Future<Directory> Function() resolveDataDir = getAppDataDirectory,
}) async {
  try {
    final dataDir = await resolveDataDir();
    final dir = Directory('${dataDir.path}/tmp/baidu_netdisk');
    if (!await dir.exists()) return const CleanupResult(freedBytes: 0);
    return await _cleanupDirectory(dir, minAge: minAge);
  } catch (_) {
    return const CleanupResult(freedBytes: 0);
  }
}

/// app 自建在 `Library/Caches` 下的导出/导入临时目录前缀白名单。
///
/// 仅这些目录可在清缓存时删除，其余条目（系统 URLCache `Cache.db`、
/// `app_network_images`、各框架缓存）一律跳过。
/// 前缀来源：`audio_export_service.dart`、
/// `study_pdf_export_service.dart`、`log_viewer_screen.dart` 的临时导出，
/// 以及 `record_speech_practice_backend.dart` 的录音目录。
const _ownCacheTempPrefixes = <String>[
  speechRecordingDirectoryName,
  'audio_export_',
  'pdf_export_',
  'log_export_',
  'daily_check_in_share_backgrounds',
];

/// 分享面板使用的临时导出目录前缀。
const _shareExportTempPrefixes = <String>['pdf_export_', 'log_export_'];

/// 分享图片需给系统传输保留一天；主动清缓存也不能提前删除。
const dailyShareExportTempPrefix = 'daily_check_in_share_export_';
const dailyShareExportLeaseName = '.last_used';

Future<CleanupResult> cleanupStaleDailyShareExportTemp({
  Future<Directory> Function() resolveDirectory = getTemporaryDirectory,
}) async {
  try {
    return await _cleanupDirectory(
      await resolveDirectory(),
      minAge: const Duration(days: 1),
      nameFilter: (path) => path
          .split(Platform.pathSeparator)
          .last
          .startsWith(dailyShareExportTempPrefix),
    );
  } on FileSystemException catch (error) {
    AppLogger.log('DailyShare', '清理过期分享文件失败: $error');
    return const CleanupResult(freedBytes: 0);
  }
}

/// 设置页「清除缓存」：清理 tmp/（全量）+ Library/Caches（仅 app 自建临时目录）。
///
/// tmp/ 为沙盒私有、语义上可随时丢弃，整目录清理；
/// Library/Caches 为共享目录，只删 [_ownCacheTempPrefixes] 命中的导出/导入临时目录。
Future<CleanupResult> cleanupAllTempFiles() async {
  var totalBytes = 0;
  totalBytes += (await cleanupStaleDailyShareExportTemp()).freedBytes;

  // 1. 沙盒根 tmp/：全量清理
  final nsTmpDir = await _getNsTmpDir();
  if (nsTmpDir != null) {
    totalBytes += (await _cleanupDirectory(nsTmpDir)).freedBytes;
  }

  // 2. Library/Caches：只清 app 自建的导出/导入临时目录
  try {
    final cachesDir = await getTemporaryDirectory();
    totalBytes += (await _cleanupDirectory(
      cachesDir,
      nameFilter: _isOwnCacheTemp,
    )).freedBytes;
  } catch (_) {}

  // 3. app 数据目录中的百度网盘下载临时文件：用户主动清缓存时全量清理
  try {
    totalBytes += (await cleanupStaleBaiduNetdiskTemp(minAge: Duration.zero))
        .freedBytes;
  } catch (_) {}

  return CleanupResult(freedBytes: totalBytes);
}

/// 判断 [path] 是否为 app 自建的导出/导入临时目录（按 basename 前缀）。
bool _isOwnCacheTemp(String path) {
  final name = path.split(Platform.pathSeparator).last;
  return _ownCacheTempPrefixes.any(name.startsWith);
}

/// 判断 [path] 是否为分享面板使用的临时导出目录。
bool _isShareExportTemp(String path) {
  final name = path.split(Platform.pathSeparator).last;
  return name.startsWith(dailyShareExportTempPrefix) ||
      _shareExportTempPrefixes.any(name.startsWith);
}

/// 获取录音目录，不存在时返回 null。
Future<Directory?> _getRecordingDir() async {
  try {
    final dir = await speechRecordingDirectory();
    if (await dir.exists()) return dir;
  } catch (e) {
    AppLogger.log('TempCleanup', '获取录音目录失败: $e');
  }
  return null;
}

/// 获取沙盒根/tmp/ 目录（仅 iOS/macOS），不存在时返回 null。
///
/// 此处保留 getApplicationDocumentsDirectory()：目的是导航沙盒目录结构
/// 找到 tmp 目录，而非存储用户数据。其他平台的文档目录不在沙盒内，
/// 同级 tmp 可能是用户自己的目录（如 Windows 的 `C:\Users\<用户>\tmp`），不能清理。
Future<Directory?> _getNsTmpDir() async {
  if (defaultTargetPlatform != TargetPlatform.iOS &&
      defaultTargetPlatform != TargetPlatform.macOS) {
    return null;
  }
  try {
    final docsDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${docsDir.parent.path}/tmp');
    if (await dir.exists()) return dir;
  } catch (_) {}
  return null;
}

/// 清理指定目录中的文件，可选按文件年龄过滤、按名称白名单过滤。
///
/// [minAge] 不为空时跳过修改时间不足该时长的条目。
/// [nameFilter] 不为空时只删除其返回 true 的条目（用于 Library/Caches 白名单）。
Future<CleanupResult> _cleanupDirectory(
  Directory dir, {
  Duration? minAge,
  bool Function(String path)? nameFilter,
}) async {
  var totalBytes = 0;
  var deletedCount = 0;
  var failedCount = 0;
  var skippedCount = 0;
  final now = DateTime.now();

  try {
    AppLogger.log('TempCleanup', 'Scanning ${dir.path}');
    await for (final entity in dir.list()) {
      try {
        // 白名单过滤：不在白名单内的条目跳过（保护系统/框架缓存）
        if (nameFilter != null && !nameFilter(entity.path)) {
          skippedCount++;
          continue;
        }

        // 按年龄过滤：跳过修改时间不足 minAge 的文件
        if (minAge != null) {
          var stat = await entity.stat();
          if (entity is Directory &&
              entity.path
                  .split(Platform.pathSeparator)
                  .last
                  .startsWith(dailyShareExportTempPrefix)) {
            final lease = File('${entity.path}/$dailyShareExportLeaseName');
            // 目录的修改时间不会随文件复用更新，使用分享租约保护最近一次传输。
            if (await lease.exists()) stat = await lease.stat();
          }
          if (now.difference(stat.modified) < minAge) continue;
        }

        if (entity is File) {
          totalBytes += await entity.length();
        } else if (entity is Directory) {
          totalBytes += await calculateDirectorySize(entity);
        }
        await entity.delete(recursive: true);
        deletedCount++;
      } catch (e) {
        failedCount++;
        AppLogger.log('TempCleanup', 'Failed: ${entity.path}: $e');
      }
    }
    AppLogger.log(
      'TempCleanup',
      'Done: deleted=$deletedCount, failed=$failedCount, '
          'skipped=$skippedCount, freed=${formatBytes(totalBytes)}',
    );
  } catch (e) {
    AppLogger.log('TempCleanup', 'Error: $e');
  }
  return CleanupResult(freedBytes: totalBytes);
}
