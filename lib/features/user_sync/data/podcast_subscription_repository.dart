import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart' as db;
import '../../podcast/podcast_sync_key.dart';
import '../../../models/collection.dart';
import 'subscription_collection_removal.dart';

class PodcastSubscriptionRepository {
  PodcastSubscriptionRepository(this._db, this._removal);

  final db.AppDatabase _db;
  final SubscriptionCollectionRemoval _removal;

  static PodcastSyncKey? keyOf(db.Collection row) => PodcastSyncKey.derive(
    inputUrl: row.podcastInputUrl,
    feedUrl: row.podcastFeedUrl,
  );

  Future<List<db.Collection>> subscriptions(
    String? userId, {
    bool includeLegacy = false,
  }) =>
      (_db.select(_db.collections)..where((row) {
            final owner = userId == null
                ? row.syncOwnerUserId.isNull()
                : row.syncOwnerUserId.equals(userId);
            return row.source.equals('podcast') &
                row.deletedAt.isNull() &
                (includeLegacy ? owner | row.syncOwnerUserId.isNull() : owner);
          }))
          .get();

  Future<db.Collection?> getById(String id) => _db.collectionDao.getById(id);

  Future<void> setOwner(String id, String? userId) async {
    await (_db.update(_db.collections)
          ..where((row) => row.id.equals(id) & row.source.equals('podcast')))
        .write(db.CollectionsCompanion(syncOwnerUserId: Value(userId)));
  }

  Future<void> insert(
    Collection collection, {
    required PodcastSyncKey? key,
    String? userId,
  }) async {
    final existing = (await subscriptions(userId, includeLegacy: true))
        .where(
          (row) => key == null
              ? row.podcastFeedUrl == collection.podcastFeedUrl
              : keyOf(row)?.value == key.value,
        )
        .firstOrNull;
    if (existing != null) throw StateError('播客已订阅：${existing.name}');
    await _db.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: collection.id,
        name: collection.name,
        createdDate: collection.createdDate,
        updatedAt: collection.createdDate,
        source: const Value('podcast'),
        syncOwnerUserId: Value(userId),
        podcastInputUrl: Value(collection.podcastInputUrl),
        podcastFeedUrl: Value(collection.podcastFeedUrl),
        coverUrl: Value(collection.coverUrl),
        description: Value(collection.description),
      ),
    );
  }

  Future<bool> project(String userId, Set<String> keys) async {
    final rows = await subscriptions(userId, includeLegacy: true);
    final remaining = {...keys};
    var changed = false;
    for (final row in rows.where((row) => row.syncOwnerUserId == userId)) {
      final key = keyOf(row)?.value;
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
      if (remaining.remove(keyOf(row)?.value)) {
        await setOwner(row.id, userId);
        changed = true;
      }
    }
    for (final key in remaining) {
      final podcast = PodcastSyncKey.parse(key);
      if (podcast == null) throw const FormatException('播客订阅自然键无效');
      final now = DateTime.now();
      await _db.collectionDao.upsert(
        db.CollectionsCompanion.insert(
          id: const Uuid().v4(),
          name: Collection.syncedPodcastPlaceholderName,
          createdDate: now,
          updatedAt: now,
          source: const Value('podcast'),
          syncOwnerUserId: Value(userId),
          podcastInputUrl: Value(podcast.inputUrl),
          podcastFeedUrl: Value(podcast.isApple ? null : podcast.inputUrl),
        ),
      );
      changed = true;
    }
    return changed;
  }

  Future<bool> detach(String userId, String key) async {
    final matches = (await subscriptions(userId))
        .where((row) => keyOf(row)?.value == key);
    for (final row in matches) {
      await setOwner(row.id, null);
    }
    return matches.isNotEmpty;
  }

  Future<void> releaseOwnership({String? userId}) async {
    await (_db.update(_db.collections)..where(
          (row) =>
              row.source.equals('podcast') &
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
                    row.source.equals('podcast') &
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

  Future<void> cleanupRemovedFiles() => _removal.cleanupRemovedFiles();
}
