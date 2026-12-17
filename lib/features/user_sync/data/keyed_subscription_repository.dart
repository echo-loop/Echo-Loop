import 'package:drift/drift.dart';

import '../../../database/app_database.dart' as db;
import '../../../models/collection.dart';
import 'subscription_collection_removal.dart';

/// 以客户端派生的键同步的订阅合集（播客、网盘目录）的本机读写。
///
/// 只做数据库操作，全部查询按 [source] 过滤；同步编排由同步服务负责。
/// [syncKeyOf] 为 null 的行无法同步，只保存在本机。
abstract class KeyedSubscriptionRepository {
  KeyedSubscriptionRepository(this._db, this._removal);

  final db.AppDatabase _db;
  final SubscriptionCollectionRemoval _removal;

  /// 本机合集来源（`collections.source`）。
  String get source;

  /// 对应的同步实体类型与业务数据中承载自然键的字段。
  String get entityType;
  String get keyField;

  /// 本机行的同步键；不可同步时返回 null。
  String? syncKeyOf(db.Collection row);

  /// 新建订阅的同步键；不可同步时返回 null。
  String? syncKeyOfCollection(Collection collection);

  /// 新建订阅写入的本机行。
  db.CollectionsCompanion rowOf(Collection collection, String? userId);

  /// 其它设备的订阅在本机的占位行：只写来源信息，内容由刷新补全。
  db.CollectionsCompanion placeholderOf(String key, String userId);

  /// 不可同步的新建订阅与已有行是否为同一订阅。
  bool isSameLocalOnly(db.Collection row, Collection collection) => false;

  Future<List<db.Collection>> subscriptions(
    String? userId, {
    bool includeLegacy = false,
  }) =>
      (_db.select(_db.collections)..where((row) {
            final owner = userId == null
                ? row.syncOwnerUserId.isNull()
                : row.syncOwnerUserId.equals(userId);
            return row.source.equals(source) &
                row.deletedAt.isNull() &
                (includeLegacy ? owner | row.syncOwnerUserId.isNull() : owner);
          }))
          .get();

  Future<db.Collection?> getById(String id) => _db.collectionDao.getById(id);

  Future<void> setOwner(String id, String? userId) async {
    await (_db.update(_db.collections)
          ..where((row) => row.id.equals(id) & row.source.equals(source)))
        .write(db.CollectionsCompanion(syncOwnerUserId: Value(userId)));
  }

  /// 写入新建订阅；同一键（或不可同步时的同一订阅）已存在时抛出 [StateError]。
  Future<void> insert(Collection collection, {String? userId}) async {
    final key = syncKeyOfCollection(collection);
    final existing = (await subscriptions(userId, includeLegacy: true))
        .where(
          (row) => key == null
              ? isSameLocalOnly(row, collection)
              : syncKeyOf(row) == key,
        )
        .firstOrNull;
    if (existing != null) throw StateError('已订阅：${existing.name}');
    await _db.collectionDao.upsert(rowOf(collection, userId));
  }

  /// 把账号的订阅投影为 [keys]：移除云端已取消的、认领本机同键的、为新增的写入占位。
  Future<bool> project(String userId, Set<String> keys) async {
    final rows = await subscriptions(userId, includeLegacy: true);
    final remaining = {...keys};
    var changed = false;
    for (final row in rows.where((row) => row.syncOwnerUserId == userId)) {
      final key = syncKeyOf(row);
      if (key == null) {
        await setOwner(row.id, null);
      } else if (remaining.remove(key)) {
        continue;
      } else {
        await removeDatabase(row.id);
      }
      changed = true;
    }
    for (final row in rows.where((row) => row.syncOwnerUserId == null)) {
      if (remaining.remove(syncKeyOf(row))) {
        await setOwner(row.id, userId);
        changed = true;
      }
    }
    for (final key in remaining) {
      await _db.collectionDao.upsert(placeholderOf(key, userId));
      changed = true;
    }
    return changed;
  }

  Future<bool> detach(String userId, String key) async {
    final matches = (await subscriptions(userId))
        .where((row) => syncKeyOf(row) == key);
    for (final row in matches) {
      await setOwner(row.id, null);
    }
    return matches.isNotEmpty;
  }

  Future<void> releaseOwnership({String? userId}) async {
    await (_db.update(_db.collections)..where(
          (row) =>
              row.source.equals(source) &
              (userId == null
                  ? row.syncOwnerUserId.isNotNull()
                  : row.syncOwnerUserId.equals(userId)),
        ))
        .write(const db.CollectionsCompanion(syncOwnerUserId: Value(null)));
  }

  Future<void> clearOwners({
    required bool Function() isCurrent,
    String? only,
    String? except,
  }) async {
    await _db.transaction(() async {
      final owned =
          await (_db.select(_db.collections)..where(
                (row) =>
                    row.source.equals(source) &
                    row.syncOwnerUserId.isNotNull() &
                    (only == null
                        ? const Constant(true)
                        : row.syncOwnerUserId.equals(only)) &
                    (except == null
                        ? const Constant(true)
                        : row.syncOwnerUserId.equals(except).not()),
              ))
              .get();
      for (final row in owned) {
        if (!isCurrent()) throw StateError('账号清理会话已失效');
        await removeDatabase(row.id);
      }
      if (!isCurrent()) throw StateError('账号清理会话已失效');
    });
    await cleanupRemovedFiles();
  }

  Future<void> removeDatabase(String id) => _removal.removeDatabase(id);

  Future<Set<String>> audioIdsRemovedWith(String id) =>
      _removal.audioIdsRemovedWith(id);

  Future<void> cleanupRemovedFiles() => _removal.cleanupRemovedFiles();
}
