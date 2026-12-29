import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../analytics/analytics_providers.dart';
import '../analytics/models/event_names.dart';
import '../database/app_database.dart' as db;
import '../database/providers.dart';
import '../features/collection_cover/collection_cover_edit.dart';
import '../features/collection_cover/collection_cover_store.dart';
import '../features/manual_order/collection_list_preferences.dart';
import '../features/manual_order/collection_order_key.dart';
import '../features/manual_order/manual_order.dart';
import '../features/user_preferences/domain/user_preferences_sync_events.dart';
import '../features/community_collections/models/community_collection_models.dart';
import '../models/collection.dart';
import '../services/app_logger.dart';
import 'audio_library_provider.dart';

part 'collection_provider.g.dart';

enum CollectionSortType { nameAsc, nameDesc, dateAsc, dateDesc, manual }

/// 把持久化字符串解析为 [CollectionSortType]
///
/// null（未存过）或非法值统一回退到默认 [CollectionSortType.dateDesc]。
CollectionSortType collectionSortTypeFromName(String? raw) {
  if (raw == null) return CollectionSortType.dateDesc;
  try {
    return CollectionSortType.values.byName(raw);
  } catch (_) {
    return CollectionSortType.dateDesc;
  }
}

class CollectionState {
  final List<Collection> rawCollections;
  final bool isLoading;
  final CollectionSortType sortType;

  /// 手动排序的完整顺序（[CollectionOrderKey]）；切换到其它排序方式后仍保留。
  final List<String> manualOrder;

  /// 缓存每个合集的音频 ID 列表（从 junction 表加载）
  final Map<String, List<String>> audioIdsMap;

  const CollectionState({
    this.rawCollections = const [],
    this.isLoading = false,
    this.sortType = CollectionSortType.dateDesc,
    this.manualOrder = const [],
    this.audioIdsMap = const {},
  });

  bool get isEmpty => rawCollections.isEmpty;

  /// 资源库等首次资料补全后再展示订阅卡片。发现页仍能读取订阅关系。
  List<Collection> get libraryCollections =>
      collections.where((c) => !c.isAwaitingLibraryContent).toList();

  /// 加载中且没有可展示的合集（首次加载或空库刷新）。已有合集时的后台刷新保留列表，
  /// 不应替换为加载占位，否则同步刷新时资源库会闪成空白。
  bool get isLoadingWithoutContent => isLoading && isEmpty;

  /// 获取合集的音频 ID 列表
  List<String> getAudioIds(String collectionId) {
    return audioIdsMap[collectionId] ?? [];
  }

  /// 获取合集的音频数量
  int getAudioCount(String collectionId) {
    return audioIdsMap[collectionId]?.length ?? 0;
  }

  /// 反向索引：audioId -> 所属合集 ID 列表
  Map<String, List<String>> get audioToCollectionsMap {
    final result = <String, List<String>>{};
    for (final entry in audioIdsMap.entries) {
      for (final audioId in entry.value) {
        (result[audioId] ??= []).add(entry.key);
      }
    }
    return result;
  }

  /// 素材所在的第一个已订阅合集（社区 / 播客），用于选取封面。
  /// 用户自建合集不参与封面选择，返回 null。
  Collection? subscribedCollectionForAudio(String audioId) {
    final collectionIds = audioToCollectionsMap[audioId];
    if (collectionIds == null) return null;
    for (final collectionId in collectionIds) {
      final collection = rawCollections
          .where((c) => c.id == collectionId)
          .firstOrNull;
      if (collection != null &&
          (collection.isCommunity || collection.isSubscription)) {
        return collection;
      }
    }
    return null;
  }

  /// 素材图标取封面的合集：已订阅合集（社区 / 播客）优先，
  /// 其次是设置了自定义封面的本地合集；都没有时返回 null，显示默认媒体图标。
  Collection? coverCollectionForAudio(String audioId) {
    final subscribed = subscribedCollectionForAudio(audioId);
    if (subscribed != null) return subscribed;
    final collectionIds = audioToCollectionsMap[audioId];
    if (collectionIds == null) return null;
    for (final collectionId in collectionIds) {
      final collection = rawCollections
          .where((c) => c.id == collectionId)
          .firstOrNull;
      if (collection != null &&
          collection.isLocal &&
          collection.localCoverPath != null) {
        return collection;
      }
    }
    return null;
  }

  /// 排序后的合集列表（置顶项始终在前）
  List<Collection> get collections {
    final sorted = List<Collection>.from(rawCollections);
    switch (sortType) {
      case CollectionSortType.nameAsc:
        sorted.sort((a, b) => a.name.compareTo(b.name));
      case CollectionSortType.nameDesc:
        sorted.sort((a, b) => b.name.compareTo(a.name));
      case CollectionSortType.dateAsc:
        sorted.sort((a, b) => a.createdDate.compareTo(b.createdDate));
      case CollectionSortType.dateDesc:
        sorted.sort((a, b) => b.createdDate.compareTo(a.createdDate));
      case CollectionSortType.manual:
        _sortManually(sorted);
    }
    // 置顶项始终排在最前面（稳定排序保持原有顺序）
    sorted.sort((a, b) {
      if (a.isPinned == b.isPinned) return 0;
      return a.isPinned ? -1 : 1;
    });
    return sorted;
  }

  /// 按手动顺序排列；尚未排过序的新合集放在最前面，便于用户发现。
  void _sortManually(List<Collection> collections) {
    final ranks = {for (final (index, key) in manualOrder.indexed) key: index};
    int rankOf(Collection c) => ranks[CollectionOrderKey.of(c)] ?? -1;
    collections.sort((a, b) {
      final byRank = rankOf(a).compareTo(rankOf(b));
      return byRank != 0 ? byRank : b.createdDate.compareTo(a.createdDate);
    });
  }

  CollectionState copyWith({
    List<Collection>? rawCollections,
    bool? isLoading,
    CollectionSortType? sortType,
    List<String>? manualOrder,
    Map<String, List<String>>? audioIdsMap,
  }) {
    return CollectionState(
      rawCollections: rawCollections ?? this.rawCollections,
      isLoading: isLoading ?? this.isLoading,
      sortType: sortType ?? this.sortType,
      manualOrder: manualOrder ?? this.manualOrder,
      audioIdsMap: audioIdsMap ?? this.audioIdsMap,
    );
  }
}

@Riverpod(keepAlive: true)
class CollectionList extends _$CollectionList {
  /// 列表偏好的变更次数，用于丢弃晚于用户操作返回的异步读取。
  int _listPreferencesRevision = 0;

  /// 文件顺序的变更次数，用于发现加载期间发生的拖拽。
  int _itemOrderRevision = 0;

  @override
  CollectionState build() {
    // 异步恢复持久化的排序方式与手动顺序（独立于合集数据加载）
    reloadListPreferences();
    return const CollectionState();
  }

  /// 从 SharedPreferences 恢复排序方式与手动顺序；云端偏好写回后也由此刷新。
  ///
  /// 非法或缺省值回退到默认 [CollectionSortType.dateDesc]。
  Future<void> reloadListPreferences() async {
    final revision = ++_listPreferencesRevision;
    try {
      final stored = CollectionListPreferences(
        await SharedPreferences.getInstance(),
      );
      if (revision != _listPreferencesRevision) return;
      state = state.copyWith(
        sortType: collectionSortTypeFromName(stored.sortType),
        manualOrder: stored.manualOrder,
      );
    } catch (error) {
      // 读取失败（如 prefs 不可用）：保持默认排序，不影响合集加载
      AppLogger.log('ManualOrder', '合集排序偏好读取失败 error=$error');
    }
  }

  Future<void> loadCollections() async {
    state = state.copyWith(isLoading: true);
    final itemOrderRevision = _itemOrderRevision;

    try {
      final dao = ref.read(collectionDaoProvider);
      final dbCollections = await dao.getAllVisible();
      AppLogger.log(
        'StartupLoad',
        'collections query ok: dbRows=${dbCollections.length}',
      );

      final collections = dbCollections
          .map(
            (row) => Collection(
              id: row.id,
              name: row.name,
              createdDate: row.createdDate,
              updatedAt: row.updatedAt,
              isPinned: row.isPinned,
              source: CollectionSource.fromString(row.source),
              remoteId: row.remoteId,
              coverUrl: row.coverUrl,
              coverUrlChina: row.coverUrlChina,
              description: row.description,
              authorNickname: row.authorNickname,
              publishedAt: row.publishedAt,
              vocabularyCount: row.vocabularyCount,
              difficultyRange: DifficultyRange.fromCodes(
                row.difficultyMin,
                row.difficultyMax,
              ),
              deprecatedAt: row.deprecatedAt,
              communityContentPending: row.communityContentPending,
              itemOrderMode: CollectionItemOrderMode.fromString(
                row.itemOrderMode,
              ),
              localCoverPath: row.localCoverPath,
              podcastInputUrl: row.podcastInputUrl,
              cloudFolder: switch ((
                row.cloudProvider,
                row.cloudAccountId,
                row.cloudFolderPath,
              )) {
                (final provider?, final accountId?, final path?) => (
                  provider: provider,
                  accountId: accountId,
                  path: path,
                ),
                _ => null,
              },
              podcastFeedUrl: row.podcastFeedUrl,
              podcastMetaJson: row.podcastMetaJson,
              podcastLastRefreshedAt: row.podcastLastRefreshedAt,
              podcastLastRefreshError: row.podcastLastRefreshError,
            ),
          )
          .toList();

      // 加载每个合集的音频 ID 列表
      final audioIdsMap = <String, List<String>>{};
      for (final c in collections) {
        audioIdsMap[c.id] = await dao.getAudioIds(c.id);
      }

      // 读取期间用户调整过文件顺序时，已读到的顺序可能过期，重新读取。
      if (itemOrderRevision != _itemOrderRevision) {
        return await loadCollections();
      }

      final localCount = collections.where((c) => !c.isCommunity).length;
      final awaitingContentCount = collections
          .where((c) => c.isAwaitingLibraryContent)
          .length;
      final communityCount = collections.where((c) => c.isCommunity).length;
      final deprecatedCount = collections.where((c) => c.isDeprecated).length;
      final linkedAudioCount = audioIdsMap.values.fold<int>(
        0,
        (total, ids) => total + ids.length,
      );
      AppLogger.log(
        'StartupLoad',
        'collections mapped: visible=${collections.length}, local=$localCount, '
            'community=$communityCount, deprecated=$deprecatedCount, '
            'awaitingContent=$awaitingContentCount, '
            'linkedAudios=$linkedAudioCount',
      );

      state = state.copyWith(
        rawCollections: collections,
        isLoading: false,
        audioIdsMap: audioIdsMap,
      );
    } catch (e, st) {
      AppLogger.log('StartupLoad', 'collections load failed: $e');
      AppLogger.log('StartupLoad', st.toString());
      state = state.copyWith(isLoading: false);
      rethrow;
    }
  }

  /// 创建本地合集；[coverJpeg] 为可选的自定义封面（已裁剪编码的 JPEG）。
  ///
  /// 先写封面文件再写库，写库失败时删除刚写的文件，保证数据库不会引用不存在的封面，
  /// 也不留下孤儿文件。持久化成功后才加入列表状态。
  Future<void> createCollection(String name, {Uint8List? coverJpeg}) async {
    final now = DateTime.now();
    final id = now.millisecondsSinceEpoch.toString();
    final coverStore = ref.read(collectionCoverStoreProvider);
    final coverPath = coverJpeg == null
        ? null
        : await coverStore.save(collectionId: id, jpegBytes: coverJpeg);
    final collection = Collection(
      id: id,
      name: name,
      createdDate: now,
      localCoverPath: coverPath,
    );
    try {
      await _upsertCollection(collection);
    } catch (error) {
      AppLogger.log(
        'CollectionCover',
        'create collection write failed: id=$id error=$error',
      );
      if (coverPath != null) await coverStore.delete(coverPath);
      rethrow;
    }
    state = state.copyWith(
      rawCollections: [...state.rawCollections, collection],
    );
    AppLogger.log(
      'CollectionCover',
      'collection created: id=$id hasCover=${coverPath != null}',
    );
    ref.read(analyticsServiceProvider).track(Events.collectionCreate);
  }

  /// 编辑本地与网盘合集的名称与封面（合集菜单「编辑」）。
  ///
  /// 换图时新文件写入成功且数据库更新后才删除旧文件；写库失败则删除新文件、保留旧封面。
  /// 名称与封面都未变化时不写库，也不刷新「更新于」时间。
  Future<void> updateLocalCollection(
    String id, {
    required String name,
    required CollectionCoverEdit cover,
  }) async {
    final current = state.rawCollections.where((c) => c.id == id).firstOrNull;
    if (current == null) {
      throw StateError('合集不存在: $id');
    }
    if (!current.canEditCover) {
      throw ArgumentError.value(id, 'id', '此合集不支持编辑封面');
    }
    if (name == current.name && cover is CollectionCoverUnchanged) {
      AppLogger.log('CollectionCover', 'update skipped, unchanged: id=$id');
      return;
    }

    final coverStore = ref.read(collectionCoverStoreProvider);
    final previousCoverPath = current.localCoverPath;
    final String? nextCoverPath = switch (cover) {
      CollectionCoverUnchanged() => previousCoverPath,
      CollectionCoverRemoved() => null,
      CollectionCoverReplaced(:final jpegBytes) => await coverStore.save(
        collectionId: id,
        jpegBytes: jpegBytes,
      ),
    };
    final updated = current.copyWith(
      name: name,
      localCoverPath: nextCoverPath,
      clearLocalCoverPath: nextCoverPath == null,
      updatedAt: DateTime.now(),
    );
    try {
      await _upsertCollection(updated);
    } catch (error) {
      AppLogger.log(
        'CollectionCover',
        'update collection write failed: id=$id error=$error',
      );
      if (cover is CollectionCoverReplaced && nextCoverPath != null) {
        await coverStore.delete(nextCoverPath);
      }
      rethrow;
    }
    // await 期间列表可能已变化，按 id 重新定位后替换。
    state = state.copyWith(
      rawCollections: [
        for (final c in state.rawCollections) c.id == id ? updated : c,
      ],
    );
    AppLogger.log(
      'CollectionCover',
      'collection updated: id=$id renamed=${name != current.name} '
          'cover=${cover.runtimeType} from=$previousCoverPath to=$nextCoverPath',
    );
    if (previousCoverPath != null && previousCoverPath != nextCoverPath) {
      await coverStore.delete(previousCoverPath);
    }
  }

  Future<void> deleteCollection(String id) async {
    // 埋点：删除合集
    final collection = state.rawCollections
        .where((c) => c.id == id)
        .firstOrNull;
    if (collection != null) {
      ref.read(analyticsServiceProvider).track(Events.collectionDelete, {
        EventParams.collectionId: id,
        EventParams.collectionName: collection.name,
      });
    }

    final newMap = Map<String, List<String>>.from(state.audioIdsMap)
      ..remove(id);
    state = state.copyWith(
      rawCollections: state.rawCollections.where((c) => c.id != id).toList(),
      audioIdsMap: newMap,
    );
    final dao = ref.read(collectionDaoProvider);
    await dao.hardDelete(id);
    final coverPath = collection?.localCoverPath;
    if (coverPath != null) {
      await ref.read(collectionCoverStoreProvider).delete(coverPath);
    }
  }

  /// 删除合集，并清理没有被其它合集引用的音频。
  ///
  /// 被其它合集引用的音频仍保留在音频库中；其余音频通过
  /// [AudioLibrary.removeAudioItems] 清理记录、文件和关联数据。
  Future<void> deleteCollectionWithAudios(String id) async {
    final audioIds = state.getAudioIds(id).toSet();
    final audioIdsInOtherCollections = state.audioIdsMap.entries
        .where((entry) => entry.key != id)
        .expand((entry) => entry.value)
        .toSet();
    final unsharedAudioIds = audioIds.difference(audioIdsInOtherCollections);
    if (unsharedAudioIds.isNotEmpty) {
      await ref
          .read(audioLibraryProvider.notifier)
          .removeAudioItems(unsharedAudioIds);
    }
    await deleteCollection(id);
  }

  Future<void> renameCollection(String id, String newName) async {
    final collections = [...state.rawCollections];
    final index = collections.indexWhere((c) => c.id == id);
    if (index != -1) {
      collections[index] = collections[index].copyWith(
        name: newName,
        updatedAt: DateTime.now(),
      );
      state = state.copyWith(rawCollections: collections);
      await _upsertCollection(collections[index]);
    }
  }

  /// 切换合集置顶状态（乐观更新 + 持久化）
  Future<void> togglePin(String id) async {
    final collections = [...state.rawCollections];
    final index = collections.indexWhere((c) => c.id == id);
    if (index != -1) {
      collections[index] = collections[index].copyWith(
        isPinned: !collections[index].isPinned,
      );
      state = state.copyWith(rawCollections: collections);
      await _upsertCollection(collections[index]);
    }
  }

  Future<void> addAudioToCollection(String collectionId, String audioId) async {
    await addAudiosToCollection(collectionId, [audioId]);
  }

  /// 批量添加音频到合集。
  ///
  /// 供 Podcast RSS 大批量导入 episode 使用，避免每个 episode 都触发一次 DB 写入
  /// 和 provider 状态更新。
  Future<void> addAudiosToCollection(
    String collectionId,
    List<String> audioIds,
  ) async {
    if (audioIds.isEmpty) return;
    final dao = ref.read(collectionDaoProvider);
    await dao.addAudios(collectionId, audioIds);

    final newMap = Map<String, List<String>>.from(state.audioIdsMap);
    final ids = List<String>.from(newMap[collectionId] ?? []);
    var changed = false;
    for (final audioId in audioIds) {
      if (!ids.contains(audioId)) {
        ids.add(audioId);
        changed = true;
      }
    }
    if (changed) {
      newMap[collectionId] = ids;
      await _touchCollectionUpdatedAt(collectionId, audioIdsMap: newMap);
    } else {
      state = state.copyWith(audioIdsMap: newMap);
    }
  }

  Future<void> removeAudioFromCollection(
    String collectionId,
    String audioId,
  ) async {
    final dao = ref.read(collectionDaoProvider);
    await dao.removeAudio(collectionId, audioId);

    // 更新缓存
    final newMap = Map<String, List<String>>.from(state.audioIdsMap);
    final ids = List<String>.from(newMap[collectionId] ?? []);
    ids.remove(audioId);
    newMap[collectionId] = ids;
    await _touchCollectionUpdatedAt(collectionId, audioIdsMap: newMap);
  }

  /// 从当前合集移除音频；若它不再属于任何合集，则清理音频及其关联数据。
  Future<void> removeAudioFromCollectionAndCleanupOrphan(
    String collectionId,
    String audioId,
  ) async {
    await removeAudiosFromCollectionAndCleanupOrphans(collectionId, {audioId});
  }

  /// 批量从当前合集移除音频，并清理不再属于任何合集的音频及关联数据。
  Future<void> removeAudiosFromCollectionAndCleanupOrphans(
    String collectionId,
    Set<String> audioIds,
  ) async {
    if (audioIds.isEmpty) return;

    final collectionAudioIds =
        state.audioIdsMap[collectionId]?.toSet() ?? <String>{};
    final idsToRemove = audioIds.intersection(collectionAudioIds);
    if (idsToRemove.isEmpty) return;

    final audioIdsInOtherCollections = state.audioIdsMap.entries
        .where((entry) => entry.key != collectionId)
        .expand((entry) => entry.value)
        .toSet();
    final orphanAudioIds = idsToRemove.difference(audioIdsInOtherCollections);

    await removeAudiosFromCollection(collectionId, idsToRemove);
    if (orphanAudioIds.isNotEmpty) {
      await ref
          .read(audioLibraryProvider.notifier)
          .removeAudioItems(orphanAudioIds);
    }
  }

  /// 从指定合集中批量移除多个音频引用。
  ///
  /// 只解除当前合集关联的基础操作。DAO 单条 SQL 删除 junction，
  /// 内存 `audioIdsMap` 只更新一次，避免逐条 [removeAudioFromCollection] 触发多次
  /// state 重建。
  Future<void> removeAudiosFromCollection(
    String collectionId,
    Set<String> audioIds,
  ) async {
    if (audioIds.isEmpty) return;
    final dao = ref.read(collectionDaoProvider);
    await dao.removeAudios(collectionId, audioIds);

    final newMap = Map<String, List<String>>.from(state.audioIdsMap);
    final ids = List<String>.from(newMap[collectionId] ?? [])
      ..removeWhere(audioIds.contains);
    newMap[collectionId] = ids;
    await _touchCollectionUpdatedAt(collectionId, audioIdsMap: newMap);
  }

  /// 从所有合集中移除指定音频的引用（当音频从音频库删除时调用）
  /// CASCADE 已自动清理 junction 表，此方法仅更新内存缓存
  Future<void> removeAudioFromAllCollections(String audioId) async {
    await removeAudiosFromAllCollections({audioId});
  }

  /// 从所有合集中批量移除指定音频引用。
  ///
  /// 数据库 junction 由 `audio_items` 删除时的 FK cascade 清理；这里仅同步内存
  /// 索引，避免批量删除时逐条触发 provider 状态更新。
  Future<void> removeAudiosFromAllCollections(Set<String> audioIds) async {
    if (audioIds.isEmpty) return;
    final newMap = Map<String, List<String>>.from(state.audioIdsMap);
    for (final key in newMap.keys) {
      newMap[key] = List<String>.from(newMap[key]!)
        ..removeWhere(audioIds.contains);
    }
    state = state.copyWith(audioIdsMap: newMap);
  }

  /// 批量更新音频的合集归属（diff 模式）
  ///
  /// 对比当前归属和目标归属，只执行增删操作。
  Future<void> updateAudioCollectionMembership(
    String audioId,
    Set<String> targetCollectionIds,
  ) async {
    final currentCollections =
        state.audioToCollectionsMap[audioId]?.toSet() ?? <String>{};
    final toAdd = targetCollectionIds.difference(currentCollections);
    final toRemove = currentCollections.difference(targetCollectionIds);

    for (final collectionId in toAdd) {
      await addAudioToCollection(collectionId, audioId);
    }
    for (final collectionId in toRemove) {
      await removeAudioFromCollection(collectionId, audioId);
    }
  }

  /// 获取合集中的音频 ID 列表
  Future<List<String>> getAudioIdsForCollection(String collectionId) async {
    final dao = ref.read(collectionDaoProvider);
    return dao.getAudioIds(collectionId);
  }

  /// 获取合集中的音频数量
  Future<int> getAudioCountForCollection(String collectionId) async {
    final dao = ref.read(collectionDaoProvider);
    return dao.getAudioCount(collectionId);
  }

  Collection? getCollectionById(String id) {
    try {
      return state.rawCollections.firstWhere((c) => c.id == id);
    } catch (e) {
      return null;
    }
  }

  /// 设置并持久化排序方式。首次选择手动排序时，以当前显示的顺序作为起点。
  Future<void> setSortType(CollectionSortType type) async {
    if (type == CollectionSortType.manual && state.manualOrder.isEmpty) {
      return reorderCollections(state.collections);
    }
    _listPreferencesRevision++;
    state = state.copyWith(sortType: type);
    await _saveListPreferences();
  }

  /// 保存拖拽后的合集顺序，并切换到手动排序。
  ///
  /// [reordered] 是界面上展示的合集；未展示的合集保留原来的位置。
  Future<void> reorderCollections(List<Collection> reordered) async {
    _listPreferencesRevision++;
    state = state.copyWith(
      sortType: CollectionSortType.manual,
      manualOrder: mergeManualOrder(
        previous: state.manualOrder,
        reordered: reordered.map(CollectionOrderKey.of).toList(),
      ),
    );
    AppLogger.log(
      'ManualOrder',
      '合集顺序已调整 visible=${reordered.length} '
          'total=${state.manualOrder.length}',
    );
    await _saveListPreferences();
  }

  Future<void> _saveListPreferences() async {
    final sortType = state.sortType;
    final manualOrder = state.manualOrder;
    final stored = CollectionListPreferences(
      await SharedPreferences.getInstance(),
    );
    await stored.saveSortType(sortType.name);
    if (manualOrder.isNotEmpty) await stored.saveManualOrder(manualOrder);
    userPreferencesSyncEvents.notifyLocalChange();
  }

  /// 合集内文件切换到手动排序。
  ///
  /// 曾经手动排过序时恢复原来的顺序，否则以当前显示的 [displayedItemIds] 作为起点。
  Future<void> activateManualItemOrder(
    String collectionId,
    List<String> displayedItemIds,
  ) async {
    final mode = getCollectionById(collectionId)?.itemOrderMode;
    if (mode == null || mode == CollectionItemOrderMode.manual) return;
    await _saveItemOrder(
      collectionId,
      CollectionItemOrderMode.manual,
      mode == CollectionItemOrderMode.automatic ? displayedItemIds : const [],
    );
  }

  /// 合集内文件改用全局排序方式，保留手动顺序供以后恢复。
  Future<void> deactivateManualItemOrder(String collectionId) async {
    final mode = getCollectionById(collectionId)?.itemOrderMode;
    if (mode != CollectionItemOrderMode.manual) return;
    await _saveItemOrder(
      collectionId,
      CollectionItemOrderMode.manualInactive,
      const [],
    );
  }

  /// 保存拖拽后的文件顺序。顺序只属于本机自建合集，不参与同步。
  Future<void> reorderItems(String collectionId, List<String> reorderedIds) =>
      _saveItemOrder(
        collectionId,
        CollectionItemOrderMode.manual,
        reorderedIds,
      );

  /// 先更新界面再写库，避免落下时条目跳回原位；写库失败时恢复数据库中的顺序并抛出。
  Future<void> _saveItemOrder(
    String collectionId,
    CollectionItemOrderMode mode,
    List<String> reorderedIds,
  ) async {
    final orderedItemIds = mergeManualOrder(
      previous: state.getAudioIds(collectionId),
      reordered: reorderedIds,
    );
    _itemOrderRevision++;
    state = state.copyWith(
      rawCollections: [
        for (final c in state.rawCollections)
          c.id == collectionId ? c.copyWith(itemOrderMode: mode) : c,
      ],
      audioIdsMap: {...state.audioIdsMap, collectionId: orderedItemIds},
    );
    try {
      await ref
          .read(collectionDaoProvider)
          .saveItemOrder(
            collectionId,
            itemOrderMode: mode.name,
            orderedItemIds: orderedItemIds,
          );
      AppLogger.log(
        'ManualOrder',
        '文件顺序已保存 collectionId=$collectionId mode=${mode.name} '
            'count=${orderedItemIds.length}',
      );
    } catch (error) {
      AppLogger.log(
        'ManualOrder',
        '文件顺序保存失败 collectionId=$collectionId error=$error',
      );
      await loadCollections();
      rethrow;
    }
  }

  /// 将 Collection 模型写入 Drift 数据库
  Future<void> _upsertCollection(Collection collection) async {
    final dao = ref.read(collectionDaoProvider);
    await dao.upsert(
      db.CollectionsCompanion(
        id: Value(collection.id),
        name: Value(collection.name),
        createdDate: Value(collection.createdDate),
        isPinned: Value(collection.isPinned),
        source: Value(collection.source.storageValue),
        remoteId: Value(collection.remoteId),
        coverUrl: Value(collection.coverUrl),
        coverUrlChina: Value(collection.coverUrlChina),
        description: Value(collection.description),
        authorNickname: Value(collection.authorNickname),
        publishedAt: Value(collection.publishedAt),
        deprecatedAt: Value(collection.deprecatedAt),
        localCoverPath: Value(collection.localCoverPath),
        podcastInputUrl: Value(collection.podcastInputUrl),
        cloudProvider: Value(collection.cloudFolder?.provider),
        cloudAccountId: Value(collection.cloudFolder?.accountId),
        cloudFolderPath: Value(collection.cloudFolder?.path),
        podcastFeedUrl: Value(collection.podcastFeedUrl),
        podcastMetaJson: Value(collection.podcastMetaJson),
        podcastLastRefreshedAt: Value(collection.podcastLastRefreshedAt),
        podcastLastRefreshError: Value(collection.podcastLastRefreshError),
        updatedAt: Value(collection.updatedAt),
      ),
    );
  }

  /// 记录合集发生用户可感知的内容更新，并同步可选的音频映射缓存。
  ///
  /// 置顶、排序这类列表偏好不调用这里；添加/移除音频、重命名和成功刷新元信息会刷新
  /// [Collection.updatedAt]，供资源库列表显示“更新于 X分钟前”。
  Future<void> _touchCollectionUpdatedAt(
    String collectionId, {
    Map<String, List<String>>? audioIdsMap,
  }) async {
    final collections = [...state.rawCollections];
    final index = collections.indexWhere((c) => c.id == collectionId);
    if (index == -1) {
      if (audioIdsMap != null) {
        state = state.copyWith(audioIdsMap: audioIdsMap);
      }
      return;
    }
    final updated = collections[index].copyWith(updatedAt: DateTime.now());
    collections[index] = updated;
    state = state.copyWith(
      rawCollections: collections,
      audioIdsMap: audioIdsMap,
    );
    await _upsertCollection(updated);
  }

  // ── Podcast 专用方法 ─────────────────────────────────────────────────

  /// 创建 podcast 合集（已由 PodcastRepository 填充完整 Collection 对象）。
  Future<void> createPodcastCollection(Collection collection) async {
    state = state.copyWith(
      rawCollections: [...state.rawCollections, collection],
      audioIdsMap: {...state.audioIdsMap, collection.id: []},
    );
    await _upsertCollection(collection);
  }

  /// 更新 podcast 合集元信息（刷新时间、coverUrl、metaJson）。
  ///
  /// [touchUpdatedAt] 仅用于成功同步或元信息变化；刷新失败只记录错误，不改变列表里的
  /// “更新于”时间，避免把失败尝试伪装成内容更新。
  Future<void> updatePodcastCollection(
    Collection updated, {
    bool touchUpdatedAt = true,
  }) async {
    final idx = state.rawCollections.indexWhere((c) => c.id == updated.id);
    if (idx == -1) return;
    final list = [...state.rawCollections]
      ..[idx] = touchUpdatedAt
          ? updated.copyWith(updatedAt: DateTime.now())
          : updated;
    state = state.copyWith(rawCollections: list);
    await _upsertCollection(list[idx]);
  }

  /// 退订 podcast 合集：彻底清理合集**独占**的所有单集（DB 记录 + 已下载音频/字幕
  /// 文件 + 学习进度/书签等关联数据），再删除合集本身。
  ///
  /// 与通用 [deleteCollection] 不同：本地手建合集的音频可能被多个合集共享，删除合集
  /// 不应删音频；而 podcast 单集由该合集独占，退订即应一并清除，避免孤儿条目与文件残留。
  /// 通过 [AudioLibrary.removeAudioItems] 批量完成清理（按引用检查删文件 + CASCADE +
  /// 内存状态），最后调用 [deleteCollection] 删合集行。
  Future<void> unsubscribePodcastCollection(String id) async {
    final audioIds = state.getAudioIds(id).toSet();
    final audioLib = ref.read(audioLibraryProvider.notifier);
    await audioLib.removeAudioItems(audioIds);
    await deleteCollection(id);
  }
}
