import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/collections.dart';
import '../tables/collection_audio_items.dart';

part 'collection_dao.g.dart';

/// 合集 DAO
/// 提供合集的 CRUD 操作及合集-音频关联管理
@DriftAccessor(tables: [Collections, CollectionAudioItems])
class CollectionDao extends DatabaseAccessor<AppDatabase>
    with _$CollectionDaoMixin {
  CollectionDao(super.db);

  /// 获取所有未删除的合集
  Future<List<Collection>> getAllActive() {
    return (select(collections)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPinned),
            (t) => OrderingTerm.desc(t.createdDate),
          ]))
        .get();
  }

  /// 获取资源库应展示的合集：未删除，且不是「从未补全资料就已下架」的社区订阅。
  ///
  /// 订阅即刻生效并立即展示，资料补全在后台进行；只有下架且从未补全的订阅保持隐藏，
  /// 避免把只有占位名称、又无法补全的合集展示给用户。
  Future<List<Collection>> getAllVisible() {
    return (select(collections)
          ..where(
            (t) =>
                t.deletedAt.isNull() &
                (t.communityContentPending.equals(false) |
                    t.deprecatedAt.isNull()),
          )
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPinned),
            (t) => OrderingTerm.desc(t.createdDate),
          ]))
        .get();
  }

  /// 监听所有未删除的合集
  Stream<List<Collection>> watchAllActive() {
    return (select(collections)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPinned),
            (t) => OrderingTerm.desc(t.createdDate),
          ]))
        .watch();
  }

  /// 根据 ID 获取合集
  Future<Collection?> getById(String id) {
    return (select(
      collections,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// 根据社区合集 remoteId 反查本地行（供 enroll 防重入和 sync 使用）。
  ///
  /// 兼容 v54 迁移前的 `official` 值，避免用户重新订阅已有合集。
  Future<Collection?> getByRemoteId(String remoteId) {
    return (select(collections)
          ..where(
            (t) =>
                t.remoteId.equals(remoteId) &
                t.source.equals('community') &
                t.deletedAt.isNull(),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  /// 根据本地媒体项反查社区合集的远端 ID，供 v2 文件/字幕请求使用。
  Future<String?> getCommunityRemoteIdForAudio(String audioItemId) async {
    final query =
        select(collections).join([
            innerJoin(
              collectionAudioItems,
              collectionAudioItems.collectionId.equalsExp(collections.id),
            ),
          ])
          ..where(
            collectionAudioItems.audioItemId.equals(audioItemId) &
                collections.source.equals('community') &
                collections.deletedAt.isNull(),
          )
          ..limit(1);
    final row = await query.getSingleOrNull();
    return row?.readTable(collections).remoteId;
  }

  /// 插入或更新合集
  Future<void> upsert(CollectionsCompanion entry) {
    return into(collections).insertOnConflictUpdate(entry);
  }

  /// 软删除合集
  Future<void> softDelete(String id) {
    final now = DateTime.now();
    return (update(collections)..where((t) => t.id.equals(id))).write(
      CollectionsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        syncStatus: Value(2),
      ),
    );
  }

  /// 硬删除合集
  Future<void> hardDelete(String id) {
    return (delete(collections)..where((t) => t.id.equals(id))).go();
  }

  // --- Junction 表操作 ---

  /// 获取合集中的音频 ID 列表（按排序序号）
  Future<List<String>> getAudioIds(String collectionId) async {
    final rows =
        await (select(collectionAudioItems)
              ..where((t) => t.collectionId.equals(collectionId))
              ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
            .get();
    return rows.map((r) => r.audioItemId).toList();
  }

  /// 监听合集中的音频 ID 列表
  Stream<List<String>> watchAudioIds(String collectionId) {
    return (select(collectionAudioItems)
          ..where((t) => t.collectionId.equals(collectionId))
          ..orderBy([(t) => OrderingTerm.asc(t.sortOrder)]))
        .watch()
        .map((rows) => rows.map((r) => r.audioItemId).toList());
  }

  /// 获取合集中的音频数量
  Future<int> getAudioCount(String collectionId) async {
    final count = countAll();
    final query = selectOnly(collectionAudioItems)
      ..addColumns([count])
      ..where(collectionAudioItems.collectionId.equals(collectionId));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// 添加音频到合集
  Future<void> addAudio(String collectionId, String audioItemId) async {
    await addAudios(collectionId, [audioItemId]);
  }

  /// 批量添加音频到合集。
  ///
  /// 只读取一次当前最大排序序号，再按传入顺序追加，避免大批量 Podcast episode
  /// 导入时逐条查询和逐条通知数据库。已在合集中的素材保持原位置。
  Future<void> addAudios(String collectionId, List<String> audioItemIds) async {
    if (audioItemIds.isEmpty) return;

    final maxOrder = await _getMaxSortOrder(collectionId);
    final now = DateTime.now();
    final entries = <CollectionAudioItemsCompanion>[];
    for (var i = 0; i < audioItemIds.length; i++) {
      entries.add(
        CollectionAudioItemsCompanion(
          collectionId: Value(collectionId),
          audioItemId: Value(audioItemIds[i]),
          sortOrder: Value(maxOrder + i + 1),
          addedAt: Value(now),
        ),
      );
    }

    await batch((b) {
      b.insertAll(
        collectionAudioItems,
        entries,
        mode: InsertMode.insertOrIgnore,
      );
    });
  }

  /// 在同一事务中保存合集内文件的完整顺序与排序来源。
  Future<void> saveItemOrder(
    String collectionId, {
    required String itemOrderMode,
    required List<String> orderedItemIds,
  }) {
    return transaction(() async {
      await (update(collections)..where((t) => t.id.equals(collectionId)))
          .write(CollectionsCompanion(itemOrderMode: Value(itemOrderMode)));
      await batch((b) {
        for (final (index, itemId) in orderedItemIds.indexed) {
          b.update(
            collectionAudioItems,
            CollectionAudioItemsCompanion(sortOrder: Value(index)),
            where: (t) =>
                t.collectionId.equals(collectionId) &
                t.audioItemId.equals(itemId),
          );
        }
      });
    });
  }

  /// 从合集中移除音频
  Future<void> removeAudio(String collectionId, String audioItemId) {
    return (delete(collectionAudioItems)..where(
          (t) =>
              t.collectionId.equals(collectionId) &
              t.audioItemId.equals(audioItemId),
        ))
        .go();
  }

  /// 从指定合集中批量移除多个音频。
  ///
  /// 单条 SQL DELETE 完成，避免逐条 [removeAudio] 的多次往返。
  Future<void> removeAudios(String collectionId, Set<String> audioItemIds) {
    if (audioItemIds.isEmpty) return Future.value();
    return (delete(collectionAudioItems)..where(
          (t) =>
              t.collectionId.equals(collectionId) &
              t.audioItemId.isIn(audioItemIds),
        ))
        .go();
  }

  /// 从所有合集中移除指定音频（当音频被删除时调用）
  Future<void> removeAudioFromAll(String audioItemId) {
    return (delete(
      collectionAudioItems,
    )..where((t) => t.audioItemId.equals(audioItemId))).go();
  }

  /// 获取合集内当前最大排序序号
  Future<int> _getMaxSortOrder(String collectionId) async {
    final maxCol = collectionAudioItems.sortOrder.max();
    final query = selectOnly(collectionAudioItems)
      ..addColumns([maxCol])
      ..where(collectionAudioItems.collectionId.equals(collectionId));
    final row = await query.getSingle();
    return row.read(maxCol) ?? -1;
  }

  /// 批量插入合集-音频关联（用于迁移）
  Future<void> batchInsertJunctions(
    List<CollectionAudioItemsCompanion> entries,
  ) async {
    await batch((b) {
      b.insertAll(
        collectionAudioItems,
        entries,
        mode: InsertMode.insertOrReplace,
      );
    });
  }
}
