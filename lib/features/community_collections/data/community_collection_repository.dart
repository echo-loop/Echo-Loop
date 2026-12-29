import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart' as db;
import '../../../database/providers.dart';
import '../../../models/collection.dart';
import '../../../models/media_tag.dart';
import '../../../services/app_logger.dart';
import '../../user_sync/data/subscription_collection_removal.dart';
import '../models/community_collection_models.dart';
import '../models/key_vocabulary.dart';
import 'community_collection_api.dart';

part 'community_collection_repository.g.dart';

const _logTag = 'CommunityCollectionRepo';

/// 已加入过的社区合集冲突；通常由并发 enroll 触发。
class CommunityCollectionAlreadyEnrolledError implements Exception {
  final String remoteId;
  final String localId;

  const CommunityCollectionAlreadyEnrolledError({
    required this.remoteId,
    required this.localId,
  });
}

/// v2 列表中不存在该社区合集，可能已下架。
class CommunityCollectionNotFoundError implements Exception {
  final String remoteId;

  const CommunityCollectionNotFoundError(this.remoteId);
}

class _CommunityCollectionSnapshot {
  final PublicCollectionCatalogEntry collection;
  final List<CommunityCollectionFile> files;

  const _CommunityCollectionSnapshot({
    required this.collection,
    required this.files,
  });
}

/// 社区合集与本地 Drift 数据的协调层。
class CommunityCollectionRepository {
  final db.AppDatabase _db;
  final CommunityCollectionApi _api;
  final SubscriptionCollectionRemoval _removal;
  CommunityCollectionRepository({
    required db.AppDatabase database,
    required this._api,
    Future<Directory> Function()? docsDir,
    SubscriptionCollectionRemoval? removal,
  }) : _db = database,
       _removal =
           removal ?? SubscriptionCollectionRemoval(database, docsDir: docsDir);

  /// 拉取 v2 合集及其全部文件后，以事务方式创建本地占位数据。
  ///
  /// 若远端音频已存在于其他合集，则复用该本地音频项并只新增合集关联。
  Future<String> enroll(String remoteId) async {
    final existing = await _db.collectionDao.getByRemoteId(remoteId);
    if (existing != null) {
      throw CommunityCollectionAlreadyEnrolledError(
        remoteId: remoteId,
        localId: existing.id,
      );
    }

    final snapshot = await _fetchCollection(remoteId);
    final catalogEntry = snapshot.collection;
    final localCollectionId = const Uuid().v4();
    final now = DateTime.now();

    await _db.transaction(() async {
      await _db.collectionDao.upsert(
        db.CollectionsCompanion(
          id: Value(localCollectionId),
          name: Value(catalogEntry.name),
          createdDate: Value(now),
          updatedAt: Value(catalogEntry.updatedAt),
          source: const Value('community'),
          remoteId: Value(catalogEntry.id),
          coverUrl: Value(catalogEntry.coverUrl),
          coverUrlChina: Value(catalogEntry.coverUrlChina),
          description: Value(catalogEntry.description),
          authorNickname: Value(catalogEntry.authorNickname),
          vocabularyCount: Value(catalogEntry.vocabularyCount),
          difficultyMin: Value(catalogEntry.difficultyRange?.min.code),
          difficultyMax: Value(catalogEntry.difficultyRange?.max.code),
          publishedAt: Value(catalogEntry.publishedAt),
        ),
      );
      for (final file in snapshot.files) {
        final existingAudio = await _db.audioItemDao.getByRemoteAudioId(
          file.id,
        );
        final audioId = existingAudio?.id ?? const Uuid().v4();
        if (existingAudio == null) {
          await _db.audioItemDao.upsert(
            db.AudioItemsCompanion(
              id: Value(audioId),
              name: Value(file.title),
              addedDate: Value(now),
              totalDuration: Value(file.durationSec ?? 0),
              remoteAudioId: Value(file.id),
              originalDate: Value(file.publishedAt),
              difficulty: Value(file.difficulty?.code),
              communityTagsJson: Value(MediaTag.encodeForStorage(file.tags)),
              description: Value(file.normalizedDescription),
              updatedAt: Value(now),
            ),
          );
        } else {
          await (_db.update(
            _db.audioItems,
          )..where((row) => row.id.equals(audioId))).write(
            db.AudioItemsCompanion(
              difficulty: Value(file.difficulty?.code),
              communityTagsJson: Value(MediaTag.encodeForStorage(file.tags)),
              description: Value(file.normalizedDescription),
              updatedAt: Value(now),
            ),
          );
        }
        await _db
            .into(_db.collectionAudioItems)
            .insertOnConflictUpdate(
              db.CollectionAudioItemsCompanion(
                collectionId: Value(localCollectionId),
                audioItemId: Value(audioId),
                sortOrder: Value(file.sortOrder),
                addedAt: Value(now),
              ),
            );
      }
    });
    AppLogger.log(_logTag, 'enrolled $remoteId as $localCollectionId');
    return localCollectionId;
  }

  /// 只做数据库写入，供本地操作及远端投影加入同步事务。
  /// [localOnly] 为真时（社区合集同步已关闭）不认领账号归属，重新开启同步时由补录上传。
  Future<String> createSubscription({
    required String userId,
    required String remoteId,
    PublicCollectionCatalogEntry? metadata,
    bool localOnly = false,
  }) async {
    final existing = await _db.collectionDao.getByRemoteId(remoteId);
    if (existing != null) {
      if (existing.syncOwnerUserId != null &&
          existing.syncOwnerUserId != userId) {
        throw StateError('社区订阅属于其它账号');
      }
      await (_db.update(_db.collections)
            ..where((row) => row.id.equals(existing.id)))
          .write(db.CollectionsCompanion(syncOwnerUserId: Value(userId)));
      return existing.id;
    }
    final id = const Uuid().v4();
    final now = DateTime.now();
    await _db.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: id,
        name: metadata?.name ?? Collection.syncedCommunityPlaceholderName,
        createdDate: now,
        updatedAt: metadata?.updatedAt ?? now,
        source: const Value('community'),
        remoteId: Value(remoteId),
        syncOwnerUserId: Value(localOnly ? null : userId),
        communityContentPending: const Value(true),
        coverUrl: Value(metadata?.coverUrl),
        coverUrlChina: Value(metadata?.coverUrlChina),
        description: Value(metadata?.description),
        authorNickname: Value(metadata?.authorNickname),
        vocabularyCount: Value(metadata?.vocabularyCount),
        difficultyMin: Value(metadata?.difficultyRange?.min.code),
        difficultyMax: Value(metadata?.difficultyRange?.max.code),
        publishedAt: Value(metadata?.publishedAt),
      ),
    );
    return id;
  }

  Future<List<db.Collection>> subscriptions(
    String userId, {
    bool includeLegacy = false,
  }) =>
      (_db.select(_db.collections)..where(
            (row) =>
                row.source.equals('community') &
                row.deletedAt.isNull() &
                (includeLegacy
                    ? row.syncOwnerUserId.equals(userId) |
                          row.syncOwnerUserId.isNull()
                    : row.syncOwnerUserId.equals(userId)),
          ))
          .get();

  Future<db.Collection?> getById(String localId) =>
      _db.collectionDao.getById(localId);

  Future<db.Collection?> getByRemoteId(String remoteId) =>
      _db.collectionDao.getByRemoteId(remoteId);

  /// 认领首次同步前的旧订阅；[except] 中的合集保持仅本机（例如无法上传的已下架合集）。
  Future<int> claimLegacy(String userId, {Set<String> except = const {}}) =>
      (_db.update(_db.collections)..where((row) {
            final legacy =
                row.source.equals('community') & row.syncOwnerUserId.isNull();
            return except.isEmpty
                ? legacy
                : legacy &
                      (row.remoteId.isNull() | row.remoteId.isNotIn(except));
          }))
          .write(db.CollectionsCompanion(syncOwnerUserId: Value(userId)));

  /// 按差异投影云端订阅集合，返回本地业务数据是否变化。
  ///
  /// 只处理该账号拥有的社区合集：云端取消的移除（含未共享的资料），云端新增的
  /// 创建占位或认领同 ID 的仅本机合集；无变化时不写库，避免轮询反复触发刷新。
  Future<bool> projectSubscriptions(
    String userId,
    Set<String> remoteIds,
  ) async {
    var removed = 0;
    final owned = <String>{};
    for (final collection in await subscriptions(userId)) {
      final remoteId = collection.remoteId;
      if (remoteId != null && remoteIds.contains(remoteId)) {
        owned.add(remoteId);
        continue;
      }
      await removeDatabase(collection.id);
      removed++;
    }
    final added = remoteIds.difference(owned);
    for (final remoteId in added) {
      await createSubscription(userId: userId, remoteId: remoteId);
    }
    if (removed == 0 && added.isEmpty) return false;
    AppLogger.log(
      _logTag,
      '订阅投影已更新 event=subscriptions_projected added=${added.length} removed=$removed total=${remoteIds.length}',
    );
    return true;
  }

  /// 订阅未能同步时保留本机资料：解除账号归属，转为不受云端投影管理的仅本机合集。
  ///
  /// [unavailable] 表示云端确认合集不可订阅，同时标记下架，界面置灰。下架后内容刷新仍按节流周期
  /// 请求详情（404 时不重复标记，200 时由 `_restore` 清除标记）。
  /// 返回本地业务数据是否变化。
  Future<bool> detachSubscription(
    String userId,
    String remoteId, {
    required bool unavailable,
  }) async {
    final collection = await getByRemoteId(remoteId);
    if (collection == null ||
        collection.source != 'community' ||
        collection.syncOwnerUserId != userId) {
      return false;
    }
    await (_db.update(
      _db.collections,
    )..where((row) => row.id.equals(collection.id))).write(
      db.CollectionsCompanion(
        syncOwnerUserId: const Value(null),
        deprecatedAt: unavailable && collection.deprecatedAt == null
            ? Value(DateTime.now())
            : const Value.absent(),
      ),
    );
    AppLogger.log(
      _logTag,
      '订阅未能同步，保留为仅本机合集 event=subscription_detached unavailable=$unavailable audioCount=${(await _db.collectionDao.getAudioIds(collection.id)).length}',
    );
    return true;
  }

  /// 释放社区合集的同步账号归属，资料保留为仅本机，等待下次首次同步选择。
  Future<int> releaseSyncOwnership({required String userId}) async {
    final released =
        await (_db.update(_db.collections)..where(
              (row) =>
                  row.source.equals('community') &
                  row.syncOwnerUserId.equals(userId),
            ))
            .write(const db.CollectionsCompanion(syncOwnerUserId: Value(null)));
    AppLogger.log(
      _logTag,
      '社区合集已释放同步归属 event=ownership_released count=$released',
    );
    return released;
  }

  /// 其它账号拥有的社区合集归属；进入新账号前需要清理。
  Future<Set<String>> otherSyncOwners(String userId) async {
    final rows =
        await (_db.selectOnly(_db.collections, distinct: true)
              ..addColumns([_db.collections.syncOwnerUserId])
              ..where(
                _db.collections.source.equals('community') &
                    _db.collections.syncOwnerUserId.isNotNull() &
                    _db.collections.syncOwnerUserId.equals(userId).not(),
              ))
            .get();
    return {for (final row in rows) row.read(_db.collections.syncOwnerUserId)!};
  }

  /// 该账号可重试补全的订阅本地 ID；下架的待补全订阅由常规基线重试，不在此触发。
  Future<List<String>> pendingContentIds(String userId) async {
    final rows =
        await (_db.select(_db.collections)..where(
              (row) =>
                  row.source.equals('community') &
                  row.syncOwnerUserId.equals(userId) &
                  row.communityContentPending.equals(true) &
                  row.deprecatedAt.isNull(),
            ))
            .get();
    return [for (final row in rows) row.id];
  }

  /// 读取已缓存的关键词汇；尚未获取或缓存损坏时返回 null。
  Future<List<KeyVocabulary>?> getCachedKeyVocabulary(
    String audioItemId,
  ) async {
    final raw = (await _db.audioItemDao.getById(audioItemId))
        ?.keyVocabularyJson;
    if (raw == null) return null;
    try {
      return KeyVocabulary.listFromJson(jsonDecode(raw));
    } on FormatException catch (error) {
      AppLogger.log(_logTag, '关键词汇缓存损坏 event=vocabulary_invalid error=$error');
      return null;
    }
  }

  /// 从文件详情接口获取关键词汇并写入缓存；素材已不属于任何社区合集时返回空列表。
  Future<List<KeyVocabulary>> refreshKeyVocabulary(
    String audioItemId, {
    CancelToken? cancelToken,
  }) async {
    final remoteFileId = (await _db.audioItemDao.getById(audioItemId))
        ?.remoteAudioId;
    final remoteCollectionId = await _db.collectionDao
        .getCommunityRemoteIdForAudio(audioItemId);
    if (remoteFileId == null || remoteCollectionId == null) return const [];
    final detail = await _api.getFileDetail(
      remoteCollectionId,
      remoteFileId,
      cancelToken: cancelToken,
    );
    await (_db.update(
      _db.audioItems,
    )..where((row) => row.id.equals(audioItemId))).write(
      db.AudioItemsCompanion(
        keyVocabularyJson: Value(jsonEncode(detail.keyVocabulary)),
      ),
    );
    return detail.keyVocabulary;
  }

  Future<void> clearOwnedSubscriptions(
    String userId, {
    bool Function()? isCurrent,
  }) async {
    await _db.transaction(() async {
      if (isCurrent != null && !isCurrent()) throw StateError('账号清理会话已失效');
      final owned = await subscriptions(userId);
      for (final collection in owned) {
        await removeDatabase(collection.id);
      }
      AppLogger.log(
        _logTag,
        '已清理账号社区订阅 event=owned_subscriptions_cleared count=${owned.length}',
      );
      if (isCurrent != null && !isCurrent()) throw StateError('账号清理会话已失效');
    });
    await cleanupRemovedFiles();
  }

  Future<void> cleanupRemovedFiles() => _removal.cleanupRemovedFiles();

  Future<void> remove(String localCollectionId) =>
      _removal.remove(localCollectionId);

  Future<void> removeDatabase(String localCollectionId) =>
      _removal.removeDatabase(localCollectionId);

  Future<Set<String>> audioIdsRemovedWith(String localCollectionId) =>
      _removal.audioIdsRemovedWith(localCollectionId);

  Future<_CommunityCollectionSnapshot> _fetchCollection(String remoteId) async {
    final files = <CommunityCollectionFile>[];
    CommunityCollectionDetailPage firstPage;
    try {
      firstPage = await _api.getCollectionDetail(remoteId);
    } on CommunityCollectionNotFound {
      throw CommunityCollectionNotFoundError(remoteId);
    }
    files.addAll(firstPage.items);
    var cursor = firstPage.nextCursor;
    while (cursor?.isNotEmpty ?? false) {
      final page = await _api.getCollectionDetail(remoteId, cursor: cursor);
      files.addAll(page.items);
      cursor = page.nextCursor;
    }
    return _CommunityCollectionSnapshot(
      collection: firstPage.collection,
      files: files,
    );
  }
}

@Riverpod(keepAlive: true)
CommunityCollectionRepository communityCollectionRepository(Ref ref) {
  return CommunityCollectionRepository(
    database: ref.watch(appDatabaseProvider),
    api: ref.watch(communityCollectionApiProvider),
    removal: ref.watch(subscriptionCollectionRemovalProvider),
  );
}
