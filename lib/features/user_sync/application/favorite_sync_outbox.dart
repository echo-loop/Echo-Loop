import 'dart:async';

import '../../../services/app_logger.dart';
import '../data/favorite_sync_repository.dart';
import '../data/sync_repository.dart';
import '../domain/favorite_sync_model.dart';
import '../domain/initial_sync_plan.dart';
import '../domain/sync_local_state.dart';

const _logTag = 'UserSyncFavorites';

/// 收藏本机变化的出站入口：把收藏的新增、恢复、更新与删除转为同步变更。
///
/// 生命周期 provider 在自己的事务内调用本类，入队与本机写入同事务提交。
/// 收藏改动一律记在本机数据的归属账号名下：同步暂停（总开关关闭、会员到期）或退出登录
/// 期间照常入队，恢复后按顺序上传。云端的删除只来自这些记录，不从本机是否有该行推断。
/// 只有首次选择已纳入该收藏实体时才入队；未纳入的收藏由首次选择或补录统一上传。
class FavoriteSyncOutbox {
  FavoriteSyncOutbox({
    required this._repository,
    required this._favorites,
    required this._ownerUserId,
  });

  final SyncRepository _repository;
  final FavoriteSyncRepository _favorites;

  /// 本机数据的归属账号，退出登录后不变；从未登录过时为 null。
  final String? Function() _ownerUserId;
  final StreamController<void> _enqueued = StreamController<void>.broadcast();

  /// 用户收藏操作入队后发出，同步服务据此立即上传，不等定时轮询。
  ///
  /// 出站入口在调用方事务内执行；监听方不在该事务中，其数据库读取会等事务提交后进行。
  Stream<void> get enqueued => _enqueued.stream;

  Future<void> dispose() => _enqueued.close();

  void _notifyEnqueued() {
    if (!_enqueued.isClosed) _enqueued.add(null);
  }

  /// 收藏句变化（新增、恢复、取消或随音频清空）。本机行已不存在时按删除处理。
  Future<void> sentenceChanged(String memorySubjectId) async {
    final scope = await _plannedScope(favoriteSentenceEntityType);
    if (scope == null) {
      return;
    }
    final row = await _favorites.bookmarkByMemorySubjectId(memorySubjectId);
    if (row == null || row.deletedAt != null) {
      if (await enqueueDelete(
        scope,
        favoriteSentenceEntityType,
        memorySubjectId,
      )) {
        _notifyEnqueued();
      }
      return;
    }
    final data = await _buildOrNull(
      favoriteSentenceEntityType,
      () => _favorites.sentenceDataOf(row),
    );
    if (await _upsertOrLocalOnly(
      scope,
      favoriteSentenceEntityType,
      memorySubjectId,
      data?.toData(),
    )) {
      _notifyEnqueued();
    }
  }

  /// 收藏词变化。
  Future<void> wordChanged(String word) async {
    final scope = await _plannedScope(favoriteWordEntityType);
    if (scope == null) {
      return;
    }
    final row = await _favorites.savedWordByKey(word);
    if (row == null || row.deletedAt != null) {
      if (await enqueueDelete(scope, favoriteWordEntityType, word)) {
        _notifyEnqueued();
      }
      return;
    }
    final data = await _buildOrNull(
      favoriteWordEntityType,
      () => _favorites.wordDataOf(row),
    );
    if (await _upsertOrLocalOnly(
      scope,
      favoriteWordEntityType,
      word,
      data?.toData(),
    )) {
      _notifyEnqueued();
    }
  }

  /// 收藏意群变化。
  Future<void> senseGroupChanged(String phraseText) async {
    final scope = await _plannedScope(favoriteSenseGroupEntityType);
    if (scope == null) {
      return;
    }
    final row = await _favorites.senseGroupByKey(phraseText);
    if (row == null || row.deletedAt != null) {
      if (await enqueueDelete(
        scope,
        favoriteSenseGroupEntityType,
        phraseText,
      )) {
        _notifyEnqueued();
      }
      return;
    }
    final data = await _buildOrNull(
      favoriteSenseGroupEntityType,
      () => _favorites.senseGroupDataOf(row),
    );
    if (await _upsertOrLocalOnly(
      scope,
      favoriteSenseGroupEntityType,
      phraseText,
      data?.toData(),
    )) {
      _notifyEnqueued();
    }
  }

  /// 入队一条收藏上传。
  Future<void> enqueueUpsert(
    SyncScope scope,
    String entityType,
    String naturalKey,
    Map<String, Object?> data,
  ) async {
    await _repository.enqueue(
      scope: scope,
      entityType: entityType,
      naturalKey: naturalKey,
      action: 'upsert',
      baseVersion: null,
      data: data,
      writeLocal: (_) async {},
    );
    AppLogger.log(
      _logTag,
      'event=favorite_enqueued entityType=$entityType action=upsert',
    );
  }

  /// 入队删除，返回是否入队。云端从未有过该收藏且没有待传操作时无需入队，本机删除即可。
  Future<bool> enqueueDelete(
    SyncScope scope,
    String entityType,
    String naturalKey,
  ) async {
    final records = await _repository.authoritativeRecords(scope);
    final baseline = records
        .where(
          (record) =>
              record.entityType == entityType &&
              record.naturalKey == naturalKey,
        )
        .firstOrNull;
    final pendingKeys = await _pendingKeys(scope);
    if (!await _enqueueDeleteIfSynced(
      scope,
      entityType,
      naturalKey,
      baseline,
      pendingKeys,
    )) {
      return false;
    }
    AppLogger.log(
      _logTag,
      'event=favorite_enqueued entityType=$entityType action=delete',
    );
    return true;
  }

  /// 音频即将被删除（本机取消订阅合集或播客、删除素材）时调用，须与删除在同一事务内。
  ///
  /// 收藏的句子、单词与意群随音频一起删除，之后的对账无法区分「本机删除了音频」和
  /// 「音频尚未到达本机」，只会把云端收藏当作待挂载保留，所以必须在删除前入队。
  /// 某类收藏不在同步计划内时不入队，云端收藏不变。
  Future<void> favoritesRemovedWithAudios(Set<String> audioItemIds) async {
    if (audioItemIds.isEmpty) return;
    final keysByType = await _favorites.favoriteKeysOfAudios(audioItemIds);
    var deletes = 0;
    for (final MapEntry(key: entityType, value: naturalKeys)
        in keysByType.entries) {
      if (naturalKeys.isEmpty) continue;
      final scope = await _plannedScope(entityType);
      if (scope == null) continue;
      final baselines = {
        for (final record in await _repository.authoritativeRecords(scope))
          if (record.entityType == entityType) record.naturalKey: record,
      };
      final pendingKeys = await _pendingKeys(scope);
      for (final naturalKey in naturalKeys) {
        if (await _enqueueDeleteIfSynced(
          scope,
          entityType,
          naturalKey,
          baselines[naturalKey],
          pendingKeys,
        )) {
          deletes++;
        }
      }
    }
    AppLogger.log(
      _logTag,
      'event=favorite_audio_removal_enqueued audios=${audioItemIds.length} '
      'sentences=${keysByType[favoriteSentenceEntityType]?.length ?? 0} '
      'words=${keysByType[favoriteWordEntityType]?.length ?? 0} '
      'senseGroups=${keysByType[favoriteSenseGroupEntityType]?.length ?? 0} '
      'deletes=$deletes',
    );
    if (deletes > 0) _notifyEnqueued();
  }

  /// 云端有有效记录或有待传操作时入队删除，返回是否入队。
  Future<bool> _enqueueDeleteIfSynced(
    SyncScope scope,
    String entityType,
    String naturalKey,
    SyncAuthoritativeRecord? baseline,
    Set<(String, String)> pendingKeys,
  ) async {
    final pending = pendingKeys.contains((entityType, naturalKey));
    if (!pending && (baseline == null || baseline.deleted)) {
      return false;
    }
    await _repository.enqueue(
      scope: scope,
      entityType: entityType,
      naturalKey: naturalKey,
      action: 'delete',
      // 待传的上传尚未确认时不带基础版本，由后继操作继承前驱的成功版本。
      baseVersion: baseline?.serverVersion,
      data: favoriteDeleteData(entityType, naturalKey),
      writeLocal: (_) async {},
    );
    return true;
  }

  /// 会话建立后的对账：上传本机有效、云端无有效记录、也没有待传操作的收藏，例如升级后
  /// 才支持同步的来源。
  ///
  /// 不推断删除：云端有效而本机没有的收藏是尚未投影（例如素材未到达），由投影补上。
  Future<void> reconcile(SyncScope scope) async {
    final cloudByKey = {
      for (final record in await _repository.authoritativeRecords(scope))
        if (isFavoriteEntityType(record.entityType) && !record.deleted)
          (record.entityType, record.naturalKey): record,
    };
    final pendingKeys = await _pendingKeys(scope);

    var uploads = 0;
    for (final item in await _favorites.syncableLocalItems()) {
      final key = (item.entityType, item.naturalKey);
      if (pendingKeys.contains(key) || !_needsUpload(item, cloudByKey[key])) {
        continue;
      }
      await enqueueUpsert(scope, item.entityType, item.naturalKey, item.data);
      uploads++;
    }

    var unprojected = 0;
    for (final MapEntry(:key, value: record) in cloudByKey.entries) {
      if (!pendingKeys.contains(key) && !await _favorites.hasLocalRow(record)) {
        unprojected++;
      }
    }
    AppLogger.log(
      _logTag,
      'event=favorite_reconciled uploads=$uploads unprojected=$unprojected',
    );
  }

  /// 旧版本在同步暂停或退出登录期间不记录取消收藏，升级后据回收站中的行补记一次删除。
  ///
  /// 须与 [InitialSyncPlan.withPausedFavoritesRecorded] 在同一事务内完成；此后删除只来自
  /// 取消收藏时的记录。
  Future<void> recordUnrecordedDeletes(SyncScope scope) async {
    final pendingKeys = await _pendingKeys(scope);
    var deletes = 0;
    for (final record in await _repository.authoritativeRecords(scope)) {
      if (!isFavoriteEntityType(record.entityType) ||
          record.deleted ||
          pendingKeys.contains((record.entityType, record.naturalKey)) ||
          !await _favorites.isSoftDeleted(record) ||
          await _favorites.isPendingAudio(record)) {
        continue;
      }
      if (await _enqueueDeleteIfSynced(
        scope,
        record.entityType,
        record.naturalKey,
        record,
        pendingKeys,
      )) {
        deletes++;
      }
    }
    AppLogger.log(
      _logTag,
      'event=favorite_unrecorded_deletes deletes=$deletes',
    );
  }

  /// 本机有而云端没有的收藏需要上传。云端缺少文字而本机有文字时也补传一次（旧版本上传的收藏没有文字）；
  /// 只在云端没有文字时补传，避免两台设备因文字不同而每次启动互相覆盖。编辑后的显示文本同理。
  bool _needsUpload(FavoriteLocalItem item, SyncAuthoritativeRecord? cloud) {
    if (cloud == null) return true;
    return ['sentenceText', 'displayText'].any(
      (field) => cloud.data[field] == null && item.data[field] != null,
    );
  }

  /// 收藏实体已纳入归属账号的首次选择计划时返回客户端范围，不看同步是否暂停或是否已登录。
  Future<SyncScope?> _plannedScope(String entityType) async {
    final userId = _ownerUserId();
    if (userId == null) {
      return null;
    }
    final client = await _repository.clientForUser(userId);
    final planJson = client?.initialSyncPlanJson;
    if (client == null || planJson == null) {
      return null;
    }
    if (!InitialSyncPlan.decode(planJson).entityTypes.contains(entityType)) {
      return null;
    }
    return client.scope;
  }

  /// 返回是否入队；数据不可同步时只留本机。
  Future<bool> _upsertOrLocalOnly(
    SyncScope scope,
    String entityType,
    String naturalKey,
    Map<String, Object?>? data,
  ) async {
    if (data == null) {
      AppLogger.log(
        _logTag,
        'event=favorite_local_only entityType=$entityType reason=unsyncable',
      );
      return false;
    }
    await enqueueUpsert(scope, entityType, naturalKey, data);
    return true;
  }

  /// 数据无效时记录原因并视为不可同步，不向上抛出，避免一条坏数据阻断整次本机写入。
  Future<T?> _buildOrNull<T>(
    String entityType,
    Future<T?> Function() build,
  ) async {
    try {
      return await build();
    } on FormatException catch (error) {
      AppLogger.log(
        _logTag,
        'event=favorite_local_only entityType=$entityType reason=invalid errorType=${error.runtimeType}',
      );
      return null;
    }
  }

  Future<Set<(String, String)>> _pendingKeys(SyncScope scope) async => {
    for (final entry in await _repository.pendingMutations(scope))
      if (isFavoriteEntityType(entry.mutation.entityType))
        (entry.mutation.entityType, entry.mutation.naturalKey),
  };
}
