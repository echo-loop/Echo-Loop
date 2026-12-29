import 'dart:async';

import 'package:drift/drift.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart' as db;
import '../../../database/providers.dart';
import '../../../models/media_tag.dart';
import '../../../providers/learning_settings_provider.dart'
    show sharedPreferencesProvider;
import '../../../services/app_logger.dart';
import '../../../services/refresh_coordinator.dart';
import '../models/community_collection_models.dart';
import '../providers/community_content_failure_provider.dart';
import 'community_collection_api.dart';
import 'community_content_failure_store.dart';
import 'community_file_lifecycle.dart';

part 'community_sync_service.g.dart';

/// 社区合集同步结果，供日志、启动流程和测试使用。
sealed class CommunitySyncOutcome {
  const CommunitySyncOutcome();
}

/// 成功完成一次远端同步；部分合集失败时仍返回此结果，保证其它合集继续更新。
class CommunitySyncCompleted extends CommunitySyncOutcome {
  final int collectionsScanned;
  final int collectionsDeprecated;
  final int collectionsUndeprecated;
  final int filesAdded;
  final int filesRemoved;
  final int filesMarkedUnavailable;
  final int failedCollections;
  final int failedFiles;

  const CommunitySyncCompleted({
    required this.collectionsScanned,
    required this.collectionsDeprecated,
    required this.collectionsUndeprecated,
    required this.filesAdded,
    required this.filesRemoved,
    this.filesMarkedUnavailable = 0,
    this.failedCollections = 0,
    this.failedFiles = 0,
  });
}

/// 没有合集需要执行远端同步时返回该结果。
class CommunitySyncThrottled extends CommunitySyncOutcome {
  const CommunitySyncThrottled();
}

/// 没有订阅社区合集时跳过网络同步。
class CommunitySyncSkipped extends CommunitySyncOutcome {
  const CommunitySyncSkipped();
}

/// 网络或数据解析失败；本地缓存继续可用。
class CommunitySyncFailed extends CommunitySyncOutcome {
  final Object error;

  const CommunitySyncFailed(this.error);
}

class _CommunityCollectionSnapshot {
  final PublicCollectionCatalogEntry collection;
  final List<CommunityCollectionFile> files;

  /// 第一页的 updatedAt 与本地一致：只拉了第一页，[files] 为空，调用方不得应用。
  final bool unchanged;

  const _CommunityCollectionSnapshot({
    required this.collection,
    required this.files,
    this.unchanged = false,
  });
}

/// 社区合集本地缓存与 v2 远端数据的协调层。
class CommunitySyncService {
  final db.AppDatabase _db;
  final CommunityCollectionApi _api;
  final CommunityFileLifecycleService _fileLifecycle;
  final SharedPreferences? _preferences;
  final DateTime Function() _now;
  late final RefreshCoordinator<String, CommunitySyncOutcome> _refresh;
  Future<void> _syncQueue = Future<void>.value();

  /// 资料加载失败记录的唯一写入方；读取方是资源库与详情页。
  final CommunityContentFailureStore _contentFailures;

  static const throttleWindow = Duration(hours: 2);

  /// 内容版本未变化时仍需定期完整拉取的兜底周期：服务端改动若未推进 updatedAt，最多延迟这么久。
  static const fullFetchInterval = Duration(days: 7);

  /// 每当本地新增需要从文件列表回填的字段时提升版本号，让已加入的合集重新完整拉取一次；
  /// v2 起回填内容标签。
  static const _lastFullFetchKeyPrefix =
      'community_collection_last_full_fetch_at_v2:';
  static const _legacyLastSyncAtKey = 'community_collection_last_sync_at_v2';

  static const _collectionLastSyncAtKeyPrefix =
      'community_collection_last_sync_at_v2:';

  CommunitySyncService({
    required db.AppDatabase database,
    required this._api,
    CommunityFileLifecycleService? fileLifecycle,
    this._preferences,
    DateTime Function()? now,
    CommunityContentFailureStore? contentFailures,
  }) : _db = database,
       _fileLifecycle =
           fileLifecycle ?? CommunityFileLifecycleService(database: database),
       _now = now ?? DateTime.now,
       _contentFailures = contentFailures ?? CommunityContentFailureStore() {
    _refresh = RefreshCoordinator<String, CommunitySyncOutcome>(now: _now);
  }

  /// 同一时刻只允许一个全量同步；后台逐个检查合集的 2 小时基线。
  /// [force] 会绕过基线并刷新全部合集。
  Future<CommunitySyncOutcome> syncAll({bool force = false}) {
    // 全量入口每次都需扫描订阅列表；是否请求远端由单合集基线决定。
    return _requestSync(
      key: force
          ? 'community-subscriptions-forced'
          : 'community-subscriptions-background',
      logScope: 'all force=$force',
      action: () => _runSyncAll(force: force),
    );
  }

  /// 强制同步单个本地合集，并只重置该合集自己的自动同步基线。
  /// 单合集同步。[onlyIfPending] 为 true 时，只有执行时仍处于待补全才拉取：
  /// 请求排队期间可能已被全量同步补全，此时跳过，避免重复拉取。
  Future<CommunitySyncOutcome> syncCollection(
    String localCollectionId, {
    bool onlyIfPending = false,
  }) {
    return _requestSync(
      key: 'community-collection:$localCollectionId',
      logScope:
          'collection target=${_shortId(localCollectionId)} onlyIfPending=$onlyIfPending',
      action: () =>
          _runSyncCollection(localCollectionId, onlyIfPending: onlyIfPending),
    );
  }

  /// 统一的同步请求入口。同 key 的在途任务会被共享而不再执行，
  /// 日志中的 merged=true 即表示本次请求没有真正执行。
  Future<CommunitySyncOutcome> _requestSync({
    required String key,
    required String logScope,
    required Future<CommunitySyncOutcome> Function() action,
  }) {
    var executed = false;
    final future = _refresh.run(
      key: key,
      force: true,
      lastRefreshedAt: null,
      throttleWindow: Duration.zero,
      refresh: () {
        executed = true;
        final queuedAt = _now();
        return _serializeSync(() async {
          AppLogger.log(
            'CommunitySync',
            'event=sync_started scope=$logScope '
                'waitedMs=${_now().difference(queuedAt).inMilliseconds}',
          );
          final startedAt = _now();
          final outcome = await action();
          AppLogger.log(
            'CommunitySync',
            'event=sync_done scope=$logScope outcome=${outcome.runtimeType} '
                'durationMs=${_now().difference(startedAt).inMilliseconds}',
          );
          return outcome;
        });
      },
    );
    AppLogger.log(
      'CommunitySync',
      'event=sync_requested scope=$logScope merged=${!executed}',
    );
    return future.then((result) {
      return switch (result) {
        RefreshThrottled<CommunitySyncOutcome>() =>
          const CommunitySyncThrottled(),
        RefreshCompleted<CommunitySyncOutcome>(:final result) => result,
      };
    });
  }

  /// 日志只输出本地合集 ID 的前 8 位，不输出完整标识。
  static String _shortId(String id) => id.length > 8 ? id.substring(0, 8) : id;

  /// 全量同步与单合集同步共用串行队列，避免并发写入同一批本地数据。
  Future<T> _serializeSync<T>(Future<T> Function() action) async {
    final previous = _syncQueue;
    final completer = Completer<void>();
    _syncQueue = completer.future;
    try {
      await previous;
      return await action();
    } finally {
      completer.complete();
    }
  }

  /// 读取合集独立基线；缺少时兼容旧版全局时间戳或加入合集的时间。
  DateTime _lastSyncAt(db.Collection local) {
    final collectionMillis = _preferences?.getInt(
      _collectionLastSyncAtKey(local.id),
    );
    if (collectionMillis != null) {
      return DateTime.fromMillisecondsSinceEpoch(collectionMillis);
    }

    final legacyMillis = _preferences?.getInt(_legacyLastSyncAtKey);
    if (legacyMillis == null) return local.createdDate;
    final legacyLastSyncAt = DateTime.fromMillisecondsSinceEpoch(legacyMillis);
    return local.createdDate.isAfter(legacyLastSyncAt)
        ? local.createdDate
        : legacyLastSyncAt;
  }

  /// 成功后只持久化当前合集的刷新时间，不影响其它合集。
  Future<void> _recordCollectionSyncAt(String localCollectionId) async {
    final stored = await _preferences?.setInt(
      _collectionLastSyncAtKey(localCollectionId),
      _now().millisecondsSinceEpoch,
    );
    if (stored == false) {
      throw StateError(
        'Failed to persist community collection sync baseline '
        'for $localCollectionId',
      );
    }
  }

  String _collectionLastSyncAtKey(String localCollectionId) =>
      '$_collectionLastSyncAtKeyPrefix$localCollectionId';

  /// 判断单合集是否需要同步；force 忽略基线。
  /// 缺少远端 ID 的失效合集只修复一次。
  bool _shouldSyncCollection(db.Collection local, {required bool force}) {
    if (force) return true;
    // 下架的待补全订阅不绕过节流，否则每轮同步都会请求一次已下架的合集。
    if (local.communityContentPending && local.deprecatedAt == null) {
      return true;
    }
    if (local.remoteId == null) return local.deprecatedAt == null;
    return _now().difference(_lastSyncAt(local)) >= throttleWindow;
  }

  Future<CommunitySyncOutcome> _runSyncAll({required bool force}) async {
    try {
      final locals =
          await (_db.select(_db.collections)..where(
                (t) => t.source.equals('community') & t.deletedAt.isNull(),
              ))
              .get();
      _contentFailures.retainOnly({for (final local in locals) local.id});
      AppLogger.log(
        'CommunitySync',
        'event=sync_snapshot snapshot=${locals.length} '
            'pending=${locals.where((local) => local.communityContentPending).length}',
      );
      return await _syncCollections(locals, force: force);
    } catch (error, stackTrace) {
      AppLogger.log('CommunitySync', 'sync failed: $error');
      AppLogger.log('CommunitySync', stackTrace.toString());
      return CommunitySyncFailed(error);
    }
  }

  /// 按本地合集 ID 加载仍有效的社区合集并执行单合集同步。
  Future<CommunitySyncOutcome> _runSyncCollection(
    String localCollectionId, {
    required bool onlyIfPending,
  }) async {
    try {
      final local =
          await (_db.select(_db.collections)..where(
                (t) =>
                    t.id.equals(localCollectionId) &
                    t.source.equals('community') &
                    t.deletedAt.isNull(),
              ))
              .getSingleOrNull();
      if (local == null) return const CommunitySyncSkipped();
      if (onlyIfPending && !local.communityContentPending) {
        // 排队期间已被全量同步补全，不再重复拉取。
        AppLogger.log(
          'CommunitySync',
          'event=sync_skipped target=${_shortId(localCollectionId)} reason=not_pending',
        );
        return const CommunitySyncSkipped();
      }
      return await _syncCollections([local], force: true);
    } catch (error, stackTrace) {
      AppLogger.log(
        'CommunitySync',
        'single collection sync failed localId=$localCollectionId: $error',
      );
      AppLogger.log('CommunitySync', stackTrace.toString());
      return CommunitySyncFailed(error);
    }
  }

  /// 同步给定的本地社区合集，并汇总每个合集及文件的结果。
  Future<CommunitySyncOutcome> _syncCollections(
    List<db.Collection> locals, {
    required bool force,
  }) async {
    if (locals.isEmpty) return const CommunitySyncSkipped();

    var scanned = 0;
    var deprecated = 0;
    var undeprecated = 0;
    var added = 0;
    var removed = 0;
    var unavailable = 0;
    var failedCollections = 0;
    var failedFiles = 0;
    var unchanged = 0;

    for (final local in locals) {
      if (!_shouldSyncCollection(local, force: force)) continue;
      scanned++;
      try {
        final remoteId = local.remoteId;
        if (remoteId == null) {
          if (local.deprecatedAt == null) {
            await _markDeprecated(local.id);
            deprecated++;
          }
          _contentFailures.recordAttempt(local.id, failed: false);
          continue;
        }

        // 只同步本地已加入的合集；详情第一页的 404 才代表合集已下架。
        final canSkipUnchanged = _canSkipUnchanged(local, force: force);
        final fetchStartedAt = _now();
        final snapshot = await _fetchCollection(
          remoteId,
          unchangedRevision: canSkipUnchanged ? local.updatedAt : null,
        );
        final fetchMs = _now().difference(fetchStartedAt).inMilliseconds;
        if (snapshot == null) {
          if (local.deprecatedAt == null) {
            await _markDeprecated(local.id);
            deprecated++;
          }
          await _recordCollectionSyncAt(local.id);
          _contentFailures.recordAttempt(local.id, failed: false);
          continue;
        }
        if (snapshot.unchanged) {
          // 内容版本未变：只拉了第一页，不应用远端文件，仅推进检查基线。
          // 统计信息不一定推进内容版本（含升级后首次取得），有差异时单独写入。
          if (!await _updateStats(local, snapshot.collection)) unchanged++;
          AppLogger.log(
            'CommunitySync',
            'event=collection_unchanged target=${_shortId(local.id)} fetchMs=$fetchMs',
          );
          await _recordCollectionSyncAt(local.id);
          _contentFailures.recordAttempt(local.id, failed: false);
          continue;
        }
        if (local.deprecatedAt != null) {
          await _restore(local.id);
          undeprecated++;
        }
        final applyStartedAt = _now();
        final result = await _applyCollection(
          local,
          snapshot.collection,
          snapshot.files,
        );
        AppLogger.log(
          'CommunitySync',
          'event=collection_synced target=${_shortId(local.id)} '
              'files=${snapshot.files.length} added=${result.added} '
              'removed=${result.removed} fetchMs=$fetchMs '
              'applyMs=${_now().difference(applyStartedAt).inMilliseconds}',
        );
        added += result.added;
        removed += result.removed;
        unavailable += result.unavailable;
        failedFiles += result.failedFiles;
        await _recordFullFetch(local.id, failedFiles: result.failedFiles);
        await _recordCollectionSyncAt(local.id);
        _contentFailures.recordAttempt(local.id, failed: false);
      } catch (error, stackTrace) {
        failedCollections++;
        _contentFailures.recordAttempt(local.id, failed: true);
        AppLogger.log(
          'CommunitySync',
          'collection sync failed localId=${local.id} remoteId=${local.remoteId}: $error',
        );
        AppLogger.log('CommunitySync', stackTrace.toString());
      }
    }

    AppLogger.log(
      'CommunitySync',
      'event=sync_summary scanned=$scanned unchanged=$unchanged '
          'added=$added removed=$removed failed=$failedCollections',
    );
    // 全部未变化与无需同步同样返回 Throttled，资源库不会因此重新加载。
    if (scanned == 0 || scanned == unchanged) {
      return const CommunitySyncThrottled();
    }

    return CommunitySyncCompleted(
      collectionsScanned: scanned,
      collectionsDeprecated: deprecated,
      collectionsUndeprecated: undeprecated,
      filesAdded: added,
      filesRemoved: removed,
      filesMarkedUnavailable: unavailable,
      failedCollections: failedCollections,
      failedFiles: failedFiles,
    );
  }

  /// 拉取单个已加入合集的详情页；第一页 404 返回 null 表示合集已下架。
  ///
  /// [unchangedRevision] 为本地记录的内容版本：第一页 updatedAt 与之一致时只返回第一页，
  /// 标记为未变化，避免为没有变化的合集拉取全部分页。
  Future<_CommunityCollectionSnapshot?> _fetchCollection(
    String collectionId, {
    DateTime? unchangedRevision,
  }) async {
    final result = <CommunityCollectionFile>[];
    late final CommunityCollectionDetailPage firstPage;
    try {
      firstPage = await _api.getCollectionDetail(collectionId);
    } on CommunityCollectionNotFound {
      return null;
    }
    if (unchangedRevision != null &&
        _isSameRevision(unchangedRevision, firstPage.collection.updatedAt)) {
      return _CommunityCollectionSnapshot(
        collection: firstPage.collection,
        files: const [],
        unchanged: true,
      );
    }
    result.addAll(firstPage.items);
    var cursor = firstPage.nextCursor;
    while (cursor?.isNotEmpty ?? false) {
      final page = await _api.getCollectionDetail(collectionId, cursor: cursor);
      result.addAll(page.items);
      cursor = page.nextCursor;
    }
    return _CommunityCollectionSnapshot(
      collection: firstPage.collection,
      files: result,
    );
  }

  /// 本地以整秒保存更新时间，比较前统一到秒，避免远端毫秒被截断后误判为有变化。
  static bool _isSameRevision(DateTime local, DateTime remote) =>
      local.millisecondsSinceEpoch ~/ 1000 ==
      remote.millisecondsSinceEpoch ~/ 1000;

  String _lastFullFetchKey(String localCollectionId) =>
      '$_lastFullFetchKeyPrefix$localCollectionId';

  /// 未变化跳过的前提：非强制、非待补全、未下架、有偏好存储，且距上次完整拉取未超过兜底周期。
  /// 缺少完整拉取记录（首次同步或升级后）时一律完整拉取。
  bool _canSkipUnchanged(db.Collection local, {required bool force}) {
    final prefs = _preferences;
    if (force || prefs == null) return false;
    if (local.communityContentPending || local.deprecatedAt != null) {
      return false;
    }
    final lastFullMillis = prefs.getInt(_lastFullFetchKey(local.id));
    if (lastFullMillis == null) return false;
    final age = _now().difference(
      DateTime.fromMillisecondsSinceEpoch(lastFullMillis),
    );
    return age >= Duration.zero && age < fullFetchInterval;
  }

  /// 完整拉取并应用后记录时间。移除文件失败时删除记录：该失败发生在事务之外，
  /// 合集 updatedAt 已前进，若不删除，下次扫描会误判为未变化而不再重试移除。
  Future<void> _recordFullFetch(
    String localCollectionId, {
    required int failedFiles,
  }) async {
    final prefs = _preferences;
    if (prefs == null) return;
    final key = _lastFullFetchKey(localCollectionId);
    if (failedFiles > 0) {
      await prefs.remove(key);
      AppLogger.log(
        'CommunitySync',
        'event=full_fetch_cleared target=${_shortId(localCollectionId)} '
            'failedFiles=$failedFiles',
      );
      return;
    }
    await prefs.setInt(key, _now().millisecondsSinceEpoch);
  }

  /// 标记下架但不清除待补全标记：从未展示过的订阅仍无资料，保持隐藏；
  /// 已展示过的合集本身不是待补全，标记不受影响。
  Future<void> _markDeprecated(String localId) async {
    final now = _now();
    await (_db.update(
      _db.collections,
    )..where((t) => t.id.equals(localId))).write(
      db.CollectionsCompanion(deprecatedAt: Value(now), updatedAt: Value(now)),
    );
  }

  Future<void> _restore(String localId) async {
    await (_db.update(
      _db.collections,
    )..where((t) => t.id.equals(localId))).write(
      db.CollectionsCompanion(
        deprecatedAt: const Value(null),
        source: const Value('community'),
        updatedAt: Value(_now()),
      ),
    );
  }

  /// 写入合集的词汇量与难度区间；与本地一致时不写库并返回 false。
  Future<bool> _updateStats(
    db.Collection local,
    PublicCollectionCatalogEntry entry,
  ) async {
    final range = entry.difficultyRange;
    if (local.vocabularyCount == entry.vocabularyCount &&
        local.difficultyMin == range?.min.code &&
        local.difficultyMax == range?.max.code) {
      return false;
    }
    await (_db.update(
      _db.collections,
    )..where((t) => t.id.equals(local.id))).write(
      db.CollectionsCompanion(
        vocabularyCount: Value(entry.vocabularyCount),
        difficultyMin: Value(entry.difficultyRange?.min.code),
        difficultyMax: Value(entry.difficultyRange?.max.code),
      ),
    );
    AppLogger.log(
      'CommunitySync',
      'event=collection_stats_updated target=${_shortId(local.id)}',
    );
    return true;
  }

  /// 复用已存在的远端音频行，并仅为当前合集补充关联。
  Future<_CollectionDiff> _applyCollection(
    db.Collection local,
    PublicCollectionCatalogEntry catalogEntry,
    List<CommunityCollectionFile> files,
  ) async {
    final junctions = await (_db.select(
      _db.collectionAudioItems,
    )..where((t) => t.collectionId.equals(local.id))).get();
    final sortOrderByAudioId = <String, int>{
      for (final junction in junctions)
        junction.audioItemId: junction.sortOrder,
    };
    final audioRows = <String, db.AudioItem>{};
    for (final junction in junctions) {
      final row = await _db.audioItemDao.getById(junction.audioItemId);
      if (row != null && row.deletedAt == null) audioRows[row.id] = row;
    }
    final localByRemoteId = <String, db.AudioItem>{};
    for (final row in audioRows.values) {
      final remoteId = row.remoteAudioId;
      if (remoteId != null) localByRemoteId[remoteId] = row;
    }
    final remoteIds = files.map((file) => file.id).toSet();
    var added = 0;
    var removed = 0;
    var unavailable = 0;
    var failedFiles = 0;

    await _db.transaction(() async {
      final current = await _db.collectionDao.getById(local.id);
      if (current == null ||
          current.deletedAt != null ||
          current.syncOwnerUserId != local.syncOwnerUserId) {
        throw StateError('社区订阅已移除，丢弃迟到的内容刷新');
      }
      for (final file in files) {
        final existingInCollection = localByRemoteId[file.id];
        final alreadyLinked = existingInCollection != null;
        final existingAudio =
            existingInCollection ??
            await _db.audioItemDao.getByRemoteAudioId(file.id);
        late final db.AudioItem audio;

        if (existingAudio == null) {
          final id = const Uuid().v4();
          final now = _now();
          await _db.audioItemDao.upsert(
            db.AudioItemsCompanion(
              id: Value(id),
              name: Value(file.title),
              addedDate: Value(now),
              totalDuration: Value(file.durationSec ?? 0),
              remoteAudioId: Value(file.id),
              originalDate: Value(file.publishedAt),
              communityUnavailableAt: const Value(null),
              difficulty: Value(file.difficulty?.code),
              communityTagsJson: Value(MediaTag.encodeForStorage(file.tags)),
              description: Value(file.normalizedDescription),
              updatedAt: Value(now),
            ),
          );
          final insertedAudio = await _db.audioItemDao.getById(id);
          if (insertedAudio == null) {
            throw StateError('Inserted community audio $id was not found');
          }
          audio = insertedAudio;
        } else {
          audio = existingAudio;
        }

        if (!alreadyLinked) {
          final now = _now();
          await _db
              .into(_db.collectionAudioItems)
              .insertOnConflictUpdate(
                db.CollectionAudioItemsCompanion(
                  collectionId: Value(local.id),
                  audioItemId: Value(audio.id),
                  sortOrder: Value(file.sortOrder),
                  addedAt: Value(now),
                ),
              );
          added++;
        } else if (sortOrderByAudioId[audio.id] != file.sortOrder) {
          await (_db.update(_db.collectionAudioItems)..where(
                (t) =>
                    t.collectionId.equals(local.id) &
                    t.audioItemId.equals(audio.id),
              ))
              .write(
                db.CollectionAudioItemsCompanion(
                  sortOrder: Value(file.sortOrder),
                ),
              );
        }
        sortOrderByAudioId[audio.id] = file.sortOrder;
        localByRemoteId[file.id] = audio;

        await (_db.update(
          _db.audioItems,
        )..where((t) => t.id.equals(audio.id))).write(
          db.AudioItemsCompanion(
            name: Value(file.title),
            totalDuration: file.durationSec == null
                ? const Value.absent()
                : Value(file.durationSec!),
            originalDate: Value(file.publishedAt),
            communityUnavailableAt: const Value(null),
            difficulty: Value(file.difficulty?.code),
            communityTagsJson: Value(MediaTag.encodeForStorage(file.tags)),
            description: Value(file.normalizedDescription),
            updatedAt: Value(_now()),
          ),
        );
      }

      await (_db.update(
        _db.collections,
      )..where((t) => t.id.equals(local.id))).write(
        db.CollectionsCompanion(
          source: const Value('community'),
          communityContentPending: const Value(false),
          name: Value(catalogEntry.name),
          description: Value(catalogEntry.description),
          coverUrl: Value(catalogEntry.coverUrl),
          coverUrlChina: Value(catalogEntry.coverUrlChina),
          authorNickname: Value(catalogEntry.authorNickname),
          vocabularyCount: Value(catalogEntry.vocabularyCount),
          difficultyMin: Value(catalogEntry.difficultyRange?.min.code),
          difficultyMax: Value(catalogEntry.difficultyRange?.max.code),
          publishedAt: Value(catalogEntry.publishedAt),
          updatedAt: Value(catalogEntry.updatedAt),
        ),
      );
    });

    for (final row in localByRemoteId.values) {
      if (remoteIds.contains(row.remoteAudioId)) continue;
      try {
        final result = await _fileLifecycle.markUnavailable(
          audioItemId: row.id,
          localCollectionId: local.id,
        );
        switch (result) {
          case CommunityFileRemovalResult.removed:
            removed++;
          case CommunityFileRemovalResult.markedUnavailable:
            unavailable++;
          case CommunityFileRemovalResult.unchanged:
            break;
        }
      } catch (error, stackTrace) {
        failedFiles++;
        AppLogger.log(
          'CommunitySync',
          'file removal failed audioItemId=${row.id}: $error',
        );
        AppLogger.log('CommunitySync', stackTrace.toString());
      }
    }
    return _CollectionDiff(
      added: added,
      removed: removed,
      unavailable: unavailable,
      failedFiles: failedFiles,
    );
  }
}

class _CollectionDiff {
  final int added;
  final int removed;
  final int unavailable;
  final int failedFiles;

  const _CollectionDiff({
    required this.added,
    required this.removed,
    required this.unavailable,
    required this.failedFiles,
  });
}

@Riverpod(keepAlive: true)
CommunitySyncService communitySyncService(Ref ref) {
  return CommunitySyncService(
    database: ref.watch(appDatabaseProvider),
    api: ref.watch(communityCollectionApiProvider),
    fileLifecycle: ref.watch(communityFileLifecycleServiceProvider),
    preferences: ref.read(sharedPreferencesProvider),
    contentFailures: ref.watch(communityContentFailureStoreProvider),
  );
}
