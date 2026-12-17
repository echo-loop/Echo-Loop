import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../database/app_database.dart' as db;
import '../../../database/providers.dart';
import '../../../services/app_logger.dart';
import '../../../utils/app_data_dir.dart';

final subscriptionCollectionRemovalProvider =
    Provider<SubscriptionCollectionRemoval>(
      (ref) => SubscriptionCollectionRemoval(ref.watch(appDatabaseProvider)),
    );

class SubscriptionCollectionRemoval {
  SubscriptionCollectionRemoval(
    this._db, {
    Future<Directory> Function()? docsDir,
  }) : _docsDir = docsDir ?? getAppDataDirectory;

  final db.AppDatabase _db;
  final Future<Directory> Function() _docsDir;
  final List<db.AudioItem> _pendingCleanup = [];

  /// 数据库回滚或资源被其它条目复用时，不执行遗留清理。
  Future<void> cleanupRemovedFiles() async {
    final rows = List<db.AudioItem>.of(_pendingCleanup);
    _pendingCleanup.clear();
    for (final row in rows) {
      if (await _db.audioItemDao.getById(row.id) != null) continue;
      final paths = [row.audioPath, row.transcriptPath].whereType<String>();
      final dir = await _docsDir();
      for (final path in paths) {
        final referenced =
            await (_db.select(_db.audioItems)..where(
                  (item) =>
                      item.audioPath.equals(path) |
                      item.transcriptPath.equals(path),
                ))
                .get();
        if (referenced.isNotEmpty) continue;
        try {
          final file = File(p.join(dir.path, path));
          if (await file.exists()) await file.delete();
        } on FileSystemException catch (error) {
          AppLogger.log(
            'SubscriptionCollectionRemoval',
            '清理订阅媒体失败 errorType=${error.runtimeType}',
          );
        }
      }
    }
  }

  /// 彻底移除订阅合集及其未共享的本地媒体和学习数据。
  Future<void> remove(String localCollectionId) async {
    await removeDatabase(localCollectionId);
    await cleanupRemovedFiles();
  }

  /// 移除合集时会被删除的音频：只属于本合集、不被其它合集引用的音频。
  ///
  /// 本机发起的取消订阅在删除前据此入队收藏句的云端删除（收藏句随音频级联删除）。
  Future<Set<String>> audioIdsRemovedWith(String localCollectionId) async {
    final audioIds = (await _db.collectionDao.getAudioIds(localCollectionId))
        .toSet();
    if (audioIds.isEmpty) return const {};
    final sharedAudioIds = {
      for (final row in await (_db.select(_db.collectionAudioItems)..where(
            (row) =>
                row.audioItemId.isIn(audioIds) &
                row.collectionId.equals(localCollectionId).not(),
          ))
          .get())
        row.audioItemId,
    };
    return audioIds.difference(sharedAudioIds);
  }

  /// 在一个事务内移除合集。素材按批量语句处理：先解除本合集的全部关联，再一次性清理
  /// 不再被任何合集引用的素材及其学习数据，避免逐条查询和删除造成大量数据库往返。
  Future<void> removeDatabase(String localCollectionId) async {
    final orphanedAudioRows = <db.AudioItem>[];
    await _db.transaction(() async {
      final audioIds = (await _db.collectionDao.getAudioIds(localCollectionId))
          .toSet();
      final orphanIds = await audioIdsRemovedWith(localCollectionId);
      await _db.collectionDao.removeAudios(localCollectionId, audioIds);
      if (audioIds.isNotEmpty) {
        final stillLinked = audioIds.difference(orphanIds);
        AppLogger.log(
          'SubscriptionCollectionRemoval',
          '已确定订阅合集音频删除范围 event=collection_audio_removal_planned '
              'linkedAudios=${audioIds.length} sharedAudios=${stillLinked.length} '
              'targetAudios=${orphanIds.length}',
        );
        if (orphanIds.isNotEmpty) {
          orphanedAudioRows.addAll(
            await (_db.select(
              _db.audioItems,
            )..where((row) => row.id.isIn(orphanIds))).get(),
          );
          await _db.audioItemDao.hardDeleteManyWithLearningCleanup(orphanIds);
        }
      }
      await _db.collectionDao.hardDelete(localCollectionId);
    });
    _pendingCleanup.addAll(orphanedAudioRows);
  }
}
