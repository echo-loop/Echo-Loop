import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../models/audio_item.dart';
import '../../models/collection.dart';
import '../../providers/audio_library_provider.dart';
import '../../providers/collection_provider.dart';
import '../../services/app_logger.dart';
import '../../services/refresh_coordinator.dart';
import '../user_sync/providers/user_sync_providers.dart';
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
    // 经同步服务写入：本机写入与多端同步入队同事务，写入后刷新合集列表。
    await ref.read(userSyncServiceProvider).subscribeCloudDrive(collection);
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

  /// 补全尚未拉取过文件列表的网盘合集（例如其它设备同步来的订阅）。
  ///
  /// 刷新开始即记录尝试时间，失败（如本机未连接该网盘账号）后不再视为待补全，
  /// 改由每小时检查或用户手动刷新重试。
  Future<void> refreshPending() async {
    final pending = ref
        .read(collectionListProvider)
        .rawCollections
        .where((c) => c.isCloudDrive && c.podcastLastRefreshedAt == null)
        .toList(growable: false);
    if (pending.isEmpty) return;
    AppLogger.log('CloudDrive', '补全同步来的网盘合集 合集数=${pending.length}');
    for (final c in pending) {
      try {
        await refresh(c.id, force: false);
      } catch (error) {
        AppLogger.log(
          'CloudDrive',
          '补全失败 id=${c.id} 原因=${CloudFailure.from(error).name} 类型=${error.runtimeType}',
        );
      }
    }
  }

  /// 账号重新连接后刷新该账号下的全部合集；单个合集失败只记日志。
  Future<void> refreshAccount(String provider, String accountId) async {
    final collections = ref
        .read(collectionListProvider)
        .rawCollections
        .where(
          (c) =>
              c.isCloudDrive &&
              c.cloudFolder?.provider == provider &&
              c.cloudFolder?.accountId == accountId,
        )
        .toList(growable: false);
    AppLogger.log('CloudDrive', '账号已连接，刷新其合集 合集数=${collections.length}');
    for (final c in collections) {
      try {
        await refresh(c.id);
      } catch (error) {
        AppLogger.log(
          'CloudDrive',
          '连接后刷新失败 id=${c.id} 原因=${CloudFailure.from(error).name} 类型=${error.runtimeType}',
        );
      }
    }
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

  /// 同步可能刚为本目录写入占位条目而内存列表尚未重载；先对齐，避免重复创建同一文件。
  Future<void> _loadStoredItems(String id) async {
    final stored = await ref
        .read(collectionListProvider.notifier)
        .getAudioIdsForCollection(id);
    final loaded = ref.read(collectionListProvider).getAudioIds(id).toSet();
    if (loaded.containsAll(stored)) return;
    AppLogger.log(
      'CloudDrive',
      '本机条目列表落后，重新加载 id=$id 已载=${loaded.length} 已存=${stored.length}',
    );
    await ref.read(audioLibraryProvider.notifier).loadLibrary();
    await ref.read(collectionListProvider.notifier).loadCollections();
  }

  static String? _subtitleFormat(CloudMedia file) =>
      file.subtitle?.pathSegments.last.split('.').last;

  Future<void> _merge(String id, List<CloudMedia> files) async {
    if (_find(id) == null) return;
    await _loadStoredItems(id);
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
    final listed = <(String, CloudMedia)>[];
    final items = <AudioItem>[];
    for (final file in files) {
      final key = file.uri.toString();
      if (known[key] case final existing?) {
        listed.add((existing.id, file));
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
          podcastTranscriptUrl: file.subtitle?.toString(),
          podcastTranscriptFormat: _subtitleFormat(file),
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
    // 新增先于更新：逐条更新耗时较长，期间同步可能为尚未新增的文件写入占位条目。
    var changed = 0;
    for (final (itemId, file) in listed) {
      // 写入前重新读取：期间条目可能已完成下载，不能用旧内容覆盖。
      final current = library.getItemById(itemId);
      if (current == null) continue;
      // 同步写入的占位条目没有文件日期，名称也可能只是文件 ID，列出目录后补全。
      final isUnnamed = current.name == file.uri.pathSegments.last;
      final lacksDate = current.originalDate == null && file.modified != null;
      final url = file.subtitle?.toString();
      final subtitleChanged = current.podcastTranscriptUrl != url;
      if (!isUnnamed && !lacksDate && !subtitleChanged) continue;
      await library.updateAudioItem(
        current.copyWith(
          name: isUnnamed ? file.name : current.name,
          originalDate: lacksDate ? file.modified : current.originalDate,
          podcastTranscriptUrl: url,
          podcastTranscriptFormat: _subtitleFormat(file),
        ),
      );
      changed++;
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
      '目录同步完成 id=$id 文件=${files.length} 新增=${items.length} 更新=$changed',
    );
  }
}
