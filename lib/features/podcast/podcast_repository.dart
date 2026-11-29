/// Podcast Repository
///
/// 负责：创建 podcast 合集、刷新 Feed（60 分钟节流 + inflight 合并）、
/// guid 去重入库。不触发字幕 API，由用户手动触发。
library;

import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../database/app_database.dart' show AppDatabase;
import '../../database/providers.dart';
import '../../models/audio_item.dart';
import '../../models/collection.dart';
import '../../providers/audio_library_provider.dart';
import '../../providers/collection_provider.dart';
import '../../services/app_logger.dart';
import '../../services/refresh_coordinator.dart';
import '../user_sync/providers/user_sync_providers.dart';
import 'anti_bot_detector.dart';
import 'podcast_feed_parser.dart';
import 'podcast_models.dart';
import 'podcast_url_resolver.dart';
import 'podcast_sync_key.dart';

part 'podcast_repository.g.dart';

/// 已订阅播客 Feed 的 60 分钟节流阈值。
const _refreshThrottleMinutes = 60;

/// 重复订阅同一播客时抛出，携带已有合集名供 UI 提示。
class PodcastAlreadySubscribedException implements Exception {
  final String collectionName;
  const PodcastAlreadySubscribedException(this.collectionName);
  @override
  String toString() => 'PodcastAlreadySubscribedException: $collectionName';
}

/// 源站返回反爬/人机验证挑战页、Dio 无法通过时抛出。
class PodcastFeedBlockedException implements Exception {
  const PodcastFeedBlockedException();
  @override
  String toString() => 'PodcastFeedBlockedException';
}

/// 播客仓库由 app 作用域持有：它持有 [Ref] 并在后台刷新（订阅启动刷新、回前台刷新）
/// 的异步 continuation 中继续读取 provider，不能因无人监听而被 autoDispose。
@Riverpod(keepAlive: true)
PodcastRepository podcastRepository(Ref ref) {
  return PodcastRepository(
    ref,
    database: () => ref.read(appDatabaseProvider),
    persist: (collection) =>
        ref.read(userSyncServiceProvider).subscribePodcast(collection),
  );
}

class PodcastRepository {
  final Ref _ref;
  final Dio _dio;
  final PodcastUrlResolver _urlResolver;
  final PodcastFeedParser _feedParser;
  final Future<void> Function(Collection)? _persist;
  final AppDatabase Function()? _database;

  final RefreshCoordinator<String, void> _refresh;

  PodcastRepository(
    this._ref, {
    Dio? dio,
    PodcastUrlResolver? urlResolver,
    PodcastFeedParser? feedParser,
    RefreshCoordinator<String, void>? refreshCoordinator,
    this._persist,
    this._database,
  }) : _dio = dio ?? Dio(),
       _urlResolver = urlResolver ?? PodcastUrlResolver(dio: dio),
       _feedParser = feedParser ?? PodcastFeedParser(),
       _refresh = refreshCoordinator ?? RefreshCoordinator<String, void>();

  // ── 创建 Podcast 合集 ─────────────────────────────────────────────────

  /// 创建 podcast 合集：订阅立即生效，Feed 元信息与单集在后台补全。
  ///
  /// 合集以 [seed] 的标题与封面入库，调用方返回即可显示「已订阅」。首次拉取成功后名称改用
  /// Feed 标题。后台拉取失败只记录到 `podcastLastRefreshError` 并保留合集，之后可经刷新重试，
  /// 不回滚订阅。
  ///
  /// 仅当 [PodcastSubscriptionSeed.feedUrl] 为空时需先解析 [inputUrl]（网络请求），判重与创建
  /// 在解析完成后进行。[inputUrl] 始终保存为来源链接（通常是 Apple Podcasts）。
  Future<Collection> createAndFetch(
    String inputUrl, {
    required PodcastSubscriptionSeed seed,
  }) async {
    final knownFeedUrl = seed.feedUrl?.trim();
    final usedKnownFeedUrl = knownFeedUrl != null && knownFeedUrl.isNotEmpty;
    final feedUrl = usedKnownFeedUrl
        ? knownFeedUrl
        : await _urlResolver.resolve(inputUrl);

    final key = PodcastSyncKey.derive(inputUrl: inputUrl, feedUrl: feedUrl);
    // 可同步的订阅按来源键判重。
    final existing = _ref
        .read(collectionListProvider)
        .rawCollections
        .where(
          (c) =>
              c.isPodcast &&
              (key == null
                  ? c.podcastFeedUrl == feedUrl
                  : PodcastSyncKey.derive(
                          inputUrl: c.podcastInputUrl,
                          feedUrl: c.podcastFeedUrl,
                        )?.value ==
                        key.value),
        )
        .firstOrNull;
    if (existing != null) {
      throw PodcastAlreadySubscribedException(existing.name);
    }

    // 尚无 podcastMetaJson 表示 Feed 元信息未加载，首次刷新成功后才会写入。
    final collection = Collection(
      id: const Uuid().v4(),
      name: seed.title,
      createdDate: DateTime.now(),
      source: CollectionSource.podcast,
      coverUrl: seed.imageUrl,
      description: seed.description,
      podcastInputUrl: inputUrl,
      podcastFeedUrl: feedUrl,
    );

    if (_persist != null) {
      await _persist(collection);
    } else {
      await _ref
          .read(collectionListProvider.notifier)
          .createPodcastCollection(collection);
    }

    AppLogger.log(
      'PodcastSubscription',
      '播客订阅已写入本地 collectionId=${collection.id} '
          'applePodcastUrlSaved=${_isApplePodcastUrl(inputUrl)} '
          'usedKnownFeedUrl=$usedKnownFeedUrl',
    );

    // 失败已由 _doRefresh 记录到 podcastLastRefreshError 并写日志，这里只防止未处理的异步异常。
    unawaited(refresh(collection.id, force: true).catchError((Object _) {}));
    return collection;
  }

  // ── 刷新 ─────────────────────────────────────────────────────────────

  /// 刷新 podcast 合集的 Feed，写入新 episode。
  ///
  /// [force] = true 跳过 60 分钟节流。
  /// 同一合集若已有进行中的刷新，直接返回同一个 Future（inflight 合并）。
  Future<void> refresh(String collectionId, {bool force = false}) {
    final collections = _ref.read(collectionListProvider).rawCollections;
    final collection = collections
        .where((c) => c.id == collectionId)
        .firstOrNull;
    if (collection == null || !collection.isPodcast) return Future.value();

    AppLogger.log(
      'PodcastRefresh',
      'repo refresh start collectionId=${collection.id} '
          'name=${collection.name} force=$force '
          'lastRefreshedAt=${collection.podcastLastRefreshedAt?.toIso8601String() ?? "(null)"}',
    );

    return _refresh
        .run(
          key: collectionId,
          force: force,
          lastRefreshedAt: collection.podcastLastRefreshedAt,
          throttleWindow: const Duration(minutes: _refreshThrottleMinutes),
          refresh: () => _doRefresh(collection),
        )
        .then((result) {
          switch (result) {
            case RefreshThrottled<void>():
              AppLogger.log(
                'PodcastRefresh',
                'repo refresh throttled collectionId=${collection.id} '
                    'name=${collection.name}',
              );
            case RefreshCompleted<void>():
              AppLogger.log(
                'PodcastRefresh',
                'repo refresh done collectionId=${collection.id} '
                    'name=${collection.name}',
              );
          }
        });
  }

  Future<void> _doRefresh(Collection collection) async {
    final inputUrl = collection.podcastInputUrl;
    if ((collection.podcastFeedUrl?.isEmpty ?? true) &&
        (inputUrl?.isEmpty ?? true)) {
      return;
    }

    final refreshedAt = DateTime.now();
    try {
      final storedFeedUrl = collection.podcastFeedUrl;
      final feedUrl = storedFeedUrl == null || storedFeedUrl.isEmpty
          ? await _urlResolver.resolve(inputUrl!)
          : storedFeedUrl;
      AppLogger.log(
        'PodcastRefresh',
        'load feed start collectionId=${collection.id} '
            'event=podcast_feed_started',
      );
      final feed = await _loadFeedWithAppleFallback(collection, feedUrl);
      final result = feed.result;

      // 更新 feed 元信息 + 刷新状态。
      final updated = collection.copyWith(
        podcastLastRefreshedAt: refreshedAt,
        clearPodcastLastRefreshError: true,
        // 订阅时的名称来自列表（搜索/精选）；首次拉到 Feed（元信息尚无）后改用 Feed 标题，
        // 与旧版「以 Feed 标题为准」保持一致，之后刷新不再改名。
        name: collection.hasPodcastFeedMeta
            ? collection.name
            : result.meta.title,
        podcastMetaJson: jsonEncode(result.meta.toJson()),
        // 描述随刷新写回：订阅时的 description 可能是旧版清洗逻辑生成（段落被
        // 压成空格），刷新后用最新 parser 结果覆盖，保持与 podcastMetaJson 同源。
        // meta 无描述时保留原值，避免被清空。
        description: result.meta.description ?? collection.description,
        coverUrl: result.meta.imageUrl ?? collection.coverUrl,
        podcastFeedUrl: feed.url,
      );
      final addedCount = await _writeIfSubscribed(collection.id, () async {
        final added = await _importEpisodes(
          result.episodes,
          collectionId: collection.id,
        );
        await _ref
            .read(collectionListProvider.notifier)
            .updatePodcastCollection(updated);
        return added;
      });
      if (addedCount == null) return;
      AppLogger.log(
        'PodcastRefresh',
        'load feed success collectionId=${collection.id} '
            'event=podcast_feed_loaded '
            'episodes=${result.episodes.length} added=$addedCount',
      );
    } catch (e) {
      final failed = collection.copyWith(
        podcastLastRefreshedAt: refreshedAt,
        podcastLastRefreshError: e.toString(),
      );
      await _writeIfSubscribed(collection.id, () async {
        await _ref
            .read(collectionListProvider.notifier)
            .updatePodcastCollection(failed, touchUpdatedAt: false);
      });
      AppLogger.log(
        'PodcastRefresh',
        'load feed failed collectionId=${collection.id} '
            'event=podcast_feed_failed errorType=${e.runtimeType}',
      );
      rethrow;
    }
  }

  /// 刷新期间可能收到远端退订。写入前重新核对原合集，在同一事务中完成资料写入。
  Future<T?> _writeIfSubscribed<T>(
    String id,
    Future<T> Function() write,
  ) async {
    if (!_ref.mounted) return null;
    final database = _database?.call();
    if (database == null) return write();
    return database.transaction(() async {
      final current = await database.collectionDao.getById(id);
      if (!_ref.mounted ||
          current?.source != 'podcast' ||
          current?.deletedAt != null) {
        return null;
      }
      return write();
    });
  }

  // ── 内部辅助 ─────────────────────────────────────────────────────────

  Future<_PodcastFeedLoadResult> _loadFeedWithAppleFallback(
    Collection collection,
    String feedUrl,
  ) async {
    try {
      return await _loadFeed(feedUrl);
    } catch (_) {
      final inputUrl = collection.podcastInputUrl;
      if (inputUrl == null || !_isApplePodcastUrl(inputUrl)) rethrow;

      AppLogger.log(
        'PodcastRefresh',
        'RSS 加载失败，开始通过 Apple Podcasts 回查 collectionId=${collection.id}',
      );
      final resolvedFeedUrl = await _urlResolver.resolve(inputUrl);
      if (resolvedFeedUrl == feedUrl) rethrow;

      return _loadFeed(resolvedFeedUrl);
    }
  }

  Future<_PodcastFeedLoadResult> _loadFeed(String feedUrl) async {
    final content = await _fetchFeedContent(feedUrl);
    return _PodcastFeedLoadResult(
      url: feedUrl,
      result: _feedParser.parse(content, feedUrl: feedUrl),
    );
  }

  Future<String> _fetchFeedContent(String feedUrl) async {
    AppLogger.log('PodcastRefresh', '请求播客资料 event=podcast_rss_request');
    final response = await _dio.get<String>(
      feedUrl,
      options: Options(responseType: ResponseType.plain),
    );
    final content = response.data;
    AppLogger.log(
      'PodcastRefresh',
      '收到播客资料 event=podcast_rss_response '
          '${response.statusCode ?? "(null)"} '
          'bytes=${content?.length ?? 0}',
    );
    if (content == null || content.isEmpty) {
      throw const PodcastParseException('Feed 内容为空');
    }
    if (isAntiBotChallenge(
      contentType: response.headers.value('content-type'),
      body: content,
    )) {
      throw const PodcastFeedBlockedException();
    }
    return content;
  }

  bool _isApplePodcastUrl(String inputUrl) {
    final uri = Uri.tryParse(inputUrl.trim());
    final host = uri?.host.toLowerCase();
    return host != null &&
        (host == 'podcasts.apple.com' || host == 'itunes.apple.com');
  }

  /// 将 episodes 入库；只在同一合集内按 guid 去重。
  Future<int> _importEpisodes(
    List<PodcastEpisode> episodes, {
    required String collectionId,
  }) async {
    final audioLib = _ref.read(audioLibraryProvider.notifier);
    final collList = _ref.read(collectionListProvider.notifier);

    // 获取该合集已有条目（按 guid 索引）：用于去重，并为未下载的老单集补写字幕地址。
    final existingItems = _ref.read(audioLibraryProvider).audioItems;
    final collectionAudioIds = _ref
        .read(collectionListProvider)
        .getAudioIds(collectionId)
        .toSet();
    final existingByGuid = <String, AudioItem>{
      for (final item in existingItems)
        if (collectionAudioIds.contains(item.id) &&
            item.podcastEpisodeGuid != null)
          item.podcastEpisodeGuid!: item,
    };

    final newItems = <AudioItem>[];
    for (final episode in episodes) {
      final existing = existingByGuid[episode.guid];
      if (existing != null) {
        // 老单集只补写字幕地址：未下载音频、且 feed 现在提供了字幕。不触发下载。
        if (existing.audioPath == null &&
            existing.podcastTranscriptUrl == null &&
            episode.transcriptUrl != null) {
          await audioLib.updateAudioItem(
            existing.copyWith(
              podcastTranscriptUrl: episode.transcriptUrl,
              podcastTranscriptFormat: episode.transcriptFormat,
            ),
          );
        }
        continue;
      }

      final now = DateTime.now();
      final item = AudioItem(
        id: const Uuid().v4(),
        name: episode.title,
        addedDate: episode.pubDate ?? now,
        originalDate: episode.pubDate,
        totalDuration: episode.durationSeconds ?? 0,
        // audioPath = null：懒下载，用户点击后才下载
        podcastEpisodeGuid: episode.guid,
        podcastEnclosureUrl: episode.enclosureUrl,
        podcastEnclosureType: episode.enclosureType,
        description: episode.description,
        podcastImageUrl: episode.imageUrl,
        podcastLink: episode.link,
        podcastTranscriptUrl: episode.transcriptUrl,
        podcastTranscriptFormat: episode.transcriptFormat,
      );

      newItems.add(item);
    }

    if (newItems.isEmpty) return 0;
    await audioLib.addAudioItems(newItems);
    await collList.addAudiosToCollection(
      collectionId,
      newItems.map((item) => item.id).toList(),
    );
    return newItems.length;
  }
}

class _PodcastFeedLoadResult {
  final String url;
  final PodcastFeedResult result;

  const _PodcastFeedLoadResult({required this.url, required this.result});
}
