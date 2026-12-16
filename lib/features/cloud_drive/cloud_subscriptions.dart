import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/audio_item.dart';
import '../../models/collection.dart';
import '../../providers/audio_library_provider.dart';
import '../../providers/collection_provider.dart';
import '../../services/app_logger.dart';
import '../../services/refresh_coordinator.dart';
import 'cloud_source.dart';
import 'cloud_failure.dart';

final cloudSubscriptionsProvider = Provider<CloudSubscriptions>(
  CloudSubscriptions.new,
);

class CloudSubscriptions {
  CloudSubscriptions(this.ref);
  final Ref ref;
  final _pending = <CloudFolder, Future<Collection>>{};
  final _refresh = RefreshCoordinator<String, void>();
  Collection? _find(String id) => ref
      .read(collectionListProvider)
      .rawCollections
      .where((c) => c.id == id && c.isCloudDrive)
      .firstOrNull;

  // 同一账号下的同一目录共用订阅请求。
  Future<Collection> subscribe(CloudFolder folder, String name) =>
      _pending.putIfAbsent(
        folder,
        () => _subscribe(folder, name).whenComplete(() {
          _pending.remove(folder);
        }),
      );
  Future<Collection> _subscribe(CloudFolder folder, String name) async {
    final existing = ref
        .read(collectionListProvider)
        .rawCollections
        .where((c) => c.isCloudDrive && c.cloudFolder == folder)
        .firstOrNull;
    if (existing != null) {
      await refresh(existing.id);
      return existing;
    }
    final files = await ref
        .read(cloudSourcesProvider)[folder.provider]!
        .list(folder);
    final collection = Collection(
      id: const Uuid().v4(),
      name: name,
      createdDate: DateTime.now(),
      source: CollectionSource.cloudDrive,
      cloudFolder: folder,
    );
    await ref
        .read(collectionListProvider.notifier)
        .createPodcastCollection(collection);
    await _merge(collection.id, files);
    return _find(collection.id)!;
  }

  Future<void> refreshDue() async {
    final collections = ref
        .read(collectionListProvider)
        .rawCollections
        .where((c) => c.isCloudDrive)
        .toList(growable: false);
    AppLogger.log('CloudDrive', '自动刷新检查开始 合集数=${collections.length}');
    for (final c in collections) {
      try {
        await refresh(c.id, force: false);
      } catch (error) {
        AppLogger.log(
          'CloudDrive',
          '自动刷新失败 id=${c.id} 原因=${CloudFailure.from(error).name} 类型=${error.runtimeType}',
        );
      }
    }
    AppLogger.log('CloudDrive', '自动刷新检查完成 合集数=${collections.length}');
  }

  Future<void> refresh(String id, {bool force = true}) async {
    final c = _find(id);
    if (c == null) return;
    final lastRefreshedAt = c.podcastLastRefreshedAt;
    AppLogger.log(
      'CloudDrive',
      '合集刷新请求 id=$id force=$force '
          'lastAttemptAt=${lastRefreshedAt?.toIso8601String() ?? "(null)"}',
    );
    final result = await _refresh.run(
      key: id,
      force: force,
      lastRefreshedAt: lastRefreshedAt,
      throttleWindow: const Duration(minutes: 60),
      refresh: () => _refreshCollection(c),
    );
    if (result is RefreshThrottled<void>) {
      AppLogger.log(
        'CloudDrive',
        '合集刷新跳过 id=$id 原因=throttled '
            'lastAttemptAt=${lastRefreshedAt?.toIso8601String() ?? "(null)"}',
      );
    }
  }

  Future<void> _refreshCollection(Collection c) async {
    try {
      final attemptedAt = DateTime.now();
      AppLogger.log(
        'CloudDrive',
        '合集刷新开始 id=${c.id} attemptedAt=${attemptedAt.toIso8601String()}',
      );
      final latest = _find(c.id);
      if (latest != null) {
        await ref
            .read(collectionListProvider.notifier)
            .updatePodcastCollection(
              latest.copyWith(podcastLastRefreshedAt: attemptedAt),
              touchUpdatedAt: false,
            );
      }
      final folder = c.cloudFolder;
      if (folder == null) throw CloudFailure.missingFolder;
      final files = await ref
          .read(cloudSourcesProvider)[folder.provider]!
          .list(folder);
      await _merge(c.id, files);
    } catch (error) {
      final latest = _find(c.id);
      if (latest != null) {
        await ref
            .read(collectionListProvider.notifier)
            .updatePodcastCollection(
              latest.copyWith(
                podcastLastRefreshError: CloudFailure.from(error).name,
              ),
              touchUpdatedAt: false,
            );
      }
      AppLogger.log(
        'CloudDrive',
        '目录刷新失败 id=${c.id} 原因=${CloudFailure.from(error).name} 类型=${error.runtimeType}',
      );
      rethrow;
    }
  }

  Future<void> _merge(String id, List<CloudMedia> files) async {
    if (_find(id) == null) return;
    final ids = ref.read(collectionListProvider).getAudioIds(id).toSet();
    final known = {
      for (final item
          in ref
              .read(audioLibraryProvider)
              .audioItems
              .where((a) => ids.contains(a.id)))
        item.podcastEpisodeGuid: item,
    };
    final library = ref.read(audioLibraryProvider.notifier);
    var changed = 0;
    final items = <AudioItem>[];
    for (final file in files) {
      final key = file.uri.toString();
      final url = file.subtitle?.toString();
      final format = file.subtitle?.pathSegments.last.split('.').last;
      final existing = known[key];
      if (existing != null) {
        if (existing.podcastTranscriptUrl == url) continue;
        final current = library.getItemById(existing.id);
        if (current != null && current.podcastTranscriptUrl != url) {
          await library.updateAudioItem(
            current.copyWith(
              podcastTranscriptUrl: url,
              podcastTranscriptFormat: format,
            ),
          );
          changed++;
        }
        continue;
      }
      items.add(
        AudioItem(
          id: const Uuid().v4(),
          name: file.name,
          addedDate: file.modified ?? DateTime.now(),
          originalDate: file.modified,
          totalDuration: 0,
          podcastEpisodeGuid: key,
          podcastEnclosureUrl: key,
          podcastTranscriptUrl: url,
          podcastTranscriptFormat: format,
        ),
      );
    }
    final collections = ref.read(collectionListProvider.notifier);
    if (items.isNotEmpty) {
      await ref.read(audioLibraryProvider.notifier).addAudioItems(items);
      await collections.addAudiosToCollection(
        id,
        items.map((a) => a.id).toList(),
      );
    }
    final latest = _find(id);
    if (latest != null) {
      await collections.updatePodcastCollection(
        latest.copyWith(
          podcastLastRefreshedAt: DateTime.now(),
          clearPodcastLastRefreshError: true,
        ),
        touchUpdatedAt: items.isNotEmpty,
      );
    }
    AppLogger.log(
      'CloudDrive',
      '目录同步完成 id=$id 文件=${files.length} 新增=${items.length} 字幕变更=$changed',
    );
  }
}
