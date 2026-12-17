import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart' as db;
import '../../podcast/podcast_sync_key.dart';
import '../../../models/collection.dart';
import 'keyed_subscription_repository.dart';

/// 播客订阅：键为创建时保存的来源链接，缺省时用 Feed 地址。
class PodcastSubscriptionRepository extends KeyedSubscriptionRepository {
  PodcastSubscriptionRepository(super.database, super.removal);

  static PodcastSyncKey? keyOf(db.Collection row) => PodcastSyncKey.derive(
    inputUrl: row.podcastInputUrl,
    feedUrl: row.podcastFeedUrl,
  );

  @override
  String get source => 'podcast';

  @override
  String get entityType => 'podcast_subscription';

  @override
  String get keyField => 'podcastKey';

  @override
  String? syncKeyOf(db.Collection row) => keyOf(row)?.value;

  @override
  String? syncKeyOfCollection(Collection collection) => PodcastSyncKey.derive(
    inputUrl: collection.podcastInputUrl,
    feedUrl: collection.podcastFeedUrl,
  )?.value;

  @override
  bool isSameLocalOnly(db.Collection row, Collection collection) =>
      row.podcastFeedUrl == collection.podcastFeedUrl;

  @override
  db.CollectionsCompanion rowOf(Collection collection, String? userId) =>
      db.CollectionsCompanion.insert(
        id: collection.id,
        name: collection.name,
        createdDate: collection.createdDate,
        updatedAt: collection.createdDate,
        source: Value(source),
        syncOwnerUserId: Value(userId),
        podcastInputUrl: Value(collection.podcastInputUrl),
        podcastFeedUrl: Value(collection.podcastFeedUrl),
        coverUrl: Value(collection.coverUrl),
        description: Value(collection.description),
      );

  @override
  db.CollectionsCompanion placeholderOf(String key, String userId) {
    final podcast = PodcastSyncKey.parse(key);
    if (podcast == null) throw const FormatException('播客订阅自然键无效');
    final now = DateTime.now();
    return db.CollectionsCompanion.insert(
      id: const Uuid().v4(),
      name: Collection.syncedPodcastPlaceholderName,
      createdDate: now,
      updatedAt: now,
      source: Value(source),
      syncOwnerUserId: Value(userId),
      podcastInputUrl: Value(podcast.inputUrl),
      podcastFeedUrl: Value(podcast.isApple ? null : podcast.inputUrl),
    );
  }
}
