import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/app_logger.dart';
import '../../../services/refresh_coordinator.dart';
import '../../../utils/app_data_dir.dart';
import '../models/community_collection_category.dart';
import '../models/community_collection_models.dart';
import '../models/community_collection_paging.dart';
import 'community_collection_api.dart';

const _logTag = 'CommunityCollectionCatalog';
const _cacheVersion = 4;
const _legacyDiscoveryCacheKey = 'community_collection_discovery_v2';
const _firstPageKey = 'first';

/// 社区合集 catalog 刷新结果。
sealed class CommunityCollectionRefreshOutcome<T> {
  const CommunityCollectionRefreshOutcome();
}

/// 本次刷新命中节流窗口，没有发起网络请求。
class CommunityCollectionRefreshThrottled<T>
    extends CommunityCollectionRefreshOutcome<T> {
  const CommunityCollectionRefreshThrottled();
}

/// 刷新成功。
class CommunityCollectionRefreshUpdated<T>
    extends CommunityCollectionRefreshOutcome<T> {
  final T items;

  const CommunityCollectionRefreshUpdated(this.items);
}

/// 刷新失败；调用方可根据是否已有缓存决定是否降级。
class CommunityCollectionRefreshFailed<T>
    extends CommunityCollectionRefreshOutcome<T> {
  final Object error;
  final StackTrace stackTrace;

  const CommunityCollectionRefreshFailed(this.error, this.stackTrace);
}

class _PageCacheDocument<T> {
  final Map<String, CommunityCollectionCatalogPage<T>> pages;
  final Map<String, DateTime> fetchedAt;

  _PageCacheDocument({required this.pages, required this.fetchedAt});
}

/// 社区合集 catalog 的统一分页缓存与刷新服务。
///
/// 公开合集目录和详情文件元数据都使用同一套 Application Support/cache 下的
/// JSON + meta 文件格式，并通过 [RefreshCoordinator] 合并同页并发请求。
/// 媒体文件与字幕不属于本服务的缓存范围。
class CommunityCollectionCatalogService {
  final CommunityCollectionApi _api;
  final Future<Directory> Function() _resolveDir;
  final DateTime Function() _now;
  late final RefreshCoordinator<
    String,
    CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
  >
  _collectionsRefresh;
  late final RefreshCoordinator<
    String,
    CommunityCollectionCatalogPage<CommunityCollectionFile>
  >
  _filesRefresh;

  final _categoriesRefresh =
      RefreshCoordinator<String, CommunityCollectionCategoryList>();

  /// 以类别 id 为键；null 表示不筛选的完整目录，各类别的分页链互不影响。
  final _collectionsDocuments =
      <String?, _PageCacheDocument<PublicCollectionCatalogEntry>>{};
  final _filesDocuments =
      <String, _PageCacheDocument<CommunityCollectionFile>>{};
  final _collectionsLoaded = <String?>{};
  final _filesLoaded = <String>{};
  final _collectionsWriteTails = <String?, Future<void>>{};
  final _filesWriteTails = <String, Future<void>>{};

  CommunityCollectionCatalogService({
    required this._api,
    Future<Directory> Function()? resolveDir,
    DateTime Function()? now,
    RefreshCoordinator<
      String,
      CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
    >?
    collectionsRefresh,
    RefreshCoordinator<
      String,
      CommunityCollectionCatalogPage<CommunityCollectionFile>
    >?
    filesRefresh,
  }) : _resolveDir = resolveDir ?? _defaultDir,
       _now = now ?? DateTime.now {
    _collectionsRefresh =
        collectionsRefresh ??
        RefreshCoordinator<
          String,
          CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
        >(now: _now);
    _filesRefresh =
        filesRefresh ??
        RefreshCoordinator<
          String,
          CommunityCollectionCatalogPage<CommunityCollectionFile>
        >(now: _now);
  }

  /// 读取公开合集指定页面的缓存；不存在或损坏时返回 null。
  Future<CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>?>
  loadCachedCollectionsPage({
    String? categoryId,
    required String? cursor,
  }) async {
    final stopwatch = Stopwatch()..start();
    await _ensureCollectionsDocument(categoryId);
    final page = _collectionsDocuments[categoryId]?.pages[_pageKey(cursor)];
    AppLogger.log(
      _logTag,
      'collections cache read category=${categoryId ?? 'all'} '
      'page=${_pageLabel(cursor)} hit=${page != null} '
      'items=${page?.items.length ?? 0} '
      'elapsedMs=${stopwatch.elapsedMilliseconds}',
    );
    return page;
  }

  /// 读取类别筛选项的缓存；不存在或损坏时返回 null。
  Future<CommunityCollectionCategoryList?> loadCachedCategories() async {
    try {
      final file = await _categoriesFile();
      if (!await file.exists()) return null;
      return CommunityCollectionCategoryList.fromJson(
        _decodeObject(await file.readAsString()),
      );
    } catch (error, stackTrace) {
      AppLogger.log(_logTag, 'categories cache load failed: $error');
      AppLogger.log(_logTag, stackTrace.toString());
      return null;
    }
  }

  /// 从服务端获取类别筛选项并写入缓存；同时发起的请求会合并。
  Future<CommunityCollectionRefreshOutcome<CommunityCollectionCategoryList>>
  refreshCategories() async {
    final stopwatch = Stopwatch()..start();
    try {
      final run = await _categoriesRefresh.run(
        key: 'categories',
        force: true,
        lastRefreshedAt: null,
        throttleWindow: Duration.zero,
        refresh: () async {
          final categories = await _api.getCollectionCategories();
          final file = await _categoriesFile();
          await file.parent.create(recursive: true);
          await file.writeAsString(jsonEncode(categories.toJson()));
          AppLogger.log(
            _logTag,
            'categories refreshed count=${categories.items.length} '
            'total=${categories.totalCollectionCount} '
            'elapsedMs=${stopwatch.elapsedMilliseconds}',
          );
          return categories;
        },
      );
      return switch (run) {
        RefreshThrottled<CommunityCollectionCategoryList>() =>
          const CommunityCollectionRefreshThrottled(),
        RefreshCompleted<CommunityCollectionCategoryList>(:final result) =>
          CommunityCollectionRefreshUpdated(result),
      };
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'categories refresh failed '
        'elapsedMs=${stopwatch.elapsedMilliseconds} error=$error',
      );
      AppLogger.log(_logTag, stackTrace.toString());
      return CommunityCollectionRefreshFailed(error, stackTrace);
    }
  }

  /// 读取指定合集文件指定页面的缓存；空页面仍返回非 null 页面。
  Future<CommunityCollectionCatalogPage<CommunityCollectionFile>?>
  loadCachedFilesPage(String remoteId, {required String? cursor}) async {
    await _ensureFilesDocument(remoteId);
    return _filesDocuments[remoteId]?.pages[_pageKey(cursor)];
  }

  /// 刷新公开合集的单个页面；一次只发起一个 API 请求。
  Future<
    CommunityCollectionRefreshOutcome<
      CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
    >
  >
  refreshCollectionsPage({
    String? categoryId,
    required String? cursor,
    bool force = false,
  }) async {
    await _ensureCollectionsDocument(categoryId);
    final normalizedCursor = _normalizeCursor(cursor);
    final pageKey = _pageKey(normalizedCursor);
    final stopwatch = Stopwatch()..start();
    try {
      final result = await _collectionsRefresh.run(
        key: 'collections:${categoryId ?? ''}:$pageKey',
        force: force,
        lastRefreshedAt: null,
        throttleWindow: Duration.zero,
        refresh: () async {
          final response = await _api.getCollections(
            categoryId: categoryId,
            cursor: normalizedCursor,
          );
          final requestMs = stopwatch.elapsedMilliseconds;
          final page =
              CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>(
                cursor: normalizedCursor,
                items: response.items,
                nextCursor: _normalizeCursor(response.nextCursor),
              );
          await _writeCollectionsPage(categoryId, page, fetchedAt: _now());
          AppLogger.log(
            _logTag,
            'collections page refreshed category=${categoryId ?? 'all'} '
            'page=${_pageLabel(normalizedCursor)} items=${page.items.length} '
            'hasMore=${page.nextCursor != null} requestMs=$requestMs '
            'cacheWriteMs=${stopwatch.elapsedMilliseconds - requestMs}',
          );
          return page;
        },
      );
      return switch (result) {
        RefreshThrottled<
          CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
        >() =>
          const CommunityCollectionRefreshThrottled(),
        RefreshCompleted<
          CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
        >(
          :final result,
        ) =>
          CommunityCollectionRefreshUpdated(result),
      };
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'collections page refresh failed category=${categoryId ?? 'all'} '
        'page=${_pageLabel(normalizedCursor)} '
        'elapsedMs=${stopwatch.elapsedMilliseconds} error=$error',
      );
      AppLogger.log(_logTag, stackTrace.toString());
      return CommunityCollectionRefreshFailed<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >(error, stackTrace);
    }
  }

  /// 刷新指定合集文件的单个页面；一次只发起一个 API 请求。
  Future<
    CommunityCollectionRefreshOutcome<
      CommunityCollectionCatalogPage<CommunityCollectionFile>
    >
  >
  refreshFilesPage(
    String remoteId, {
    required String? cursor,
    bool force = false,
  }) async {
    await _ensureFilesDocument(remoteId);
    final normalizedCursor = _normalizeCursor(cursor);
    final pageKey = _pageKey(normalizedCursor);
    try {
      final result = await _filesRefresh.run(
        key: 'files:$remoteId:$pageKey',
        force: force,
        lastRefreshedAt: null,
        throttleWindow: Duration.zero,
        refresh: () async {
          final response = await _api.getCollectionDetail(
            remoteId,
            cursor: normalizedCursor,
          );
          final page = CommunityCollectionCatalogPage<CommunityCollectionFile>(
            cursor: normalizedCursor,
            collection: response.collection,
            items: response.items,
            nextCursor: _normalizeCursor(response.nextCursor),
          );
          await _writeFilesPage(remoteId, page, fetchedAt: _now());
          return page;
        },
      );
      return switch (result) {
        RefreshThrottled<
          CommunityCollectionCatalogPage<CommunityCollectionFile>
        >() =>
          const CommunityCollectionRefreshThrottled(),
        RefreshCompleted<
          CommunityCollectionCatalogPage<CommunityCollectionFile>
        >(
          :final result,
        ) =>
          CommunityCollectionRefreshUpdated(result),
      };
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'files page refresh failed remoteId=$remoteId '
        'cursor=$normalizedCursor error=$error',
      );
      AppLogger.log(_logTag, stackTrace.toString());
      return CommunityCollectionRefreshFailed<
        CommunityCollectionCatalogPage<CommunityCollectionFile>
      >(error, stackTrace);
    }
  }

  static Future<Directory> _defaultDir() async {
    final base = await resolveAppCacheDirectory();
    final directory = Directory(
      p.join(base.path, 'community_collection_catalog'),
    );
    await directory.create(recursive: true);
    return directory;
  }

  /// 完整目录沿用原有文件名；类别 id 来自服务端，取哈希后再用作文件名。
  Future<File> _collectionsFile(String? categoryId) async => File(
    p.join(
      (await _resolveDir()).path,
      '${_collectionsCacheStem(categoryId)}.json',
    ),
  );

  Future<File> _collectionsMetaFile(String? categoryId) async => File(
    p.join(
      (await _resolveDir()).path,
      '${_collectionsCacheStem(categoryId)}.meta.json',
    ),
  );

  String _collectionsCacheStem(String? categoryId) => categoryId == null
      ? 'catalog'
      : 'catalog-${sha256.convert(utf8.encode(categoryId))}';

  Future<File> _categoriesFile() async =>
      File(p.join((await _resolveDir()).path, 'categories.json'));

  Future<Directory> _filesDirectory() async {
    final directory = Directory(p.join((await _resolveDir()).path, 'files'));
    await directory.create(recursive: true);
    return directory;
  }

  String _fileCacheStem(String remoteId) =>
      sha256.convert(utf8.encode(remoteId)).toString();

  Future<(File, File)> _filesCacheFiles(String remoteId) async {
    final directory = await _filesDirectory();
    final stem = _fileCacheStem(remoteId);
    return (
      File(p.join(directory.path, '$stem.json')),
      File(p.join(directory.path, '$stem.meta.json')),
    );
  }

  Future<void> _ensureCollectionsDocument(String? categoryId) async {
    if (_collectionsLoaded.contains(categoryId)) return;
    try {
      final document = await _readCollectionsDocument(categoryId);
      if (document != null) {
        _collectionsDocuments[categoryId] = document;
      } else if (categoryId == null) {
        // 旧版缓存只有完整目录，没有按类别的缓存。
        final legacy = await _readLegacyCollectionsPage();
        if (legacy != null) {
          final migrated = _PageCacheDocument(
            pages: {_firstPageKey: legacy},
            fetchedAt: {_firstPageKey: DateTime.fromMillisecondsSinceEpoch(0)},
          );
          _collectionsDocuments[null] = migrated;
          await _writeCollectionsDocument(null, migrated);
          await (await SharedPreferences.getInstance()).remove(
            _legacyDiscoveryCacheKey,
          );
        }
      }
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'collections cache load failed category=$categoryId error=$error',
      );
      AppLogger.log(_logTag, stackTrace.toString());
      _collectionsDocuments.remove(categoryId);
    }
    _collectionsLoaded.add(categoryId);
  }

  Future<void> _ensureFilesDocument(String remoteId) async {
    if (_filesLoaded.contains(remoteId)) return;
    try {
      final document = await _readFilesDocument(remoteId);
      if (document != null) _filesDocuments[remoteId] = document;
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        'files cache load failed remoteId=$remoteId error=$error',
      );
      AppLogger.log(_logTag, stackTrace.toString());
      _filesDocuments.remove(remoteId);
    }
    _filesLoaded.add(remoteId);
  }

  Future<_PageCacheDocument<PublicCollectionCatalogEntry>?>
  _readCollectionsDocument(String? categoryId) async {
    final file = await _collectionsFile(categoryId);
    final metaFile = await _collectionsMetaFile(categoryId);
    if (!await file.exists() || !await metaFile.exists()) return null;
    return _readDocument(
      file: file,
      metaFile: metaFile,
      decodeItem: _decodePublicCollectionCatalogEntry,
    );
  }

  Future<_PageCacheDocument<CommunityCollectionFile>?> _readFilesDocument(
    String remoteId,
  ) async {
    final (file, metaFile) = await _filesCacheFiles(remoteId);
    if (!await file.exists() || !await metaFile.exists()) return null;
    final document = await _readDocument(
      file: file,
      metaFile: metaFile,
      decodeItem: _decodeCommunityCollectionFile,
    );
    if (document == null) {
      final legacy = await _readLegacyFilesPage(file, remoteId);
      if (legacy == null) return null;
      return _PageCacheDocument(
        pages: {_firstPageKey: legacy},
        fetchedAt: {_firstPageKey: DateTime.fromMillisecondsSinceEpoch(0)},
      );
    }
    return document;
  }

  Future<_PageCacheDocument<T>?> _readDocument<T>({
    required File file,
    required File metaFile,
    required T Function(Object? value) decodeItem,
  }) async {
    final body = _decodeObject(await file.readAsString());
    final meta = _decodeObject(await metaFile.readAsString());
    if (body['version'] != _cacheVersion || meta['version'] != _cacheVersion) {
      return null;
    }
    final rawPages = body['pages'];
    final rawMetaPages = meta['pages'];
    if (rawPages is! Map || rawMetaPages is! Map) return null;

    final pages = <String, CommunityCollectionCatalogPage<T>>{};
    for (final entry in rawPages.entries) {
      final key = entry.key;
      final rawPage = entry.value;
      if (key is! String || rawPage is! Map) return null;
      final page = Map<String, Object?>.from(rawPage);
      final rawItems = page['items'];
      if (rawItems is! List) return null;
      pages[key] = CommunityCollectionCatalogPage(
        cursor: _normalizeCursor(_readNullableString(page['cursor'])),
        collection: page['collection'] is Map
            ? _decodePublicCollectionCatalogEntry(page['collection'])
            : null,
        items: rawItems.map(decodeItem).toList(growable: false),
        nextCursor: _normalizeCursor(_readNullableString(page['nextCursor'])),
      );
    }

    final fetchedAt = <String, DateTime>{};
    for (final entry in rawMetaPages.entries) {
      final key = entry.key;
      final rawPageMeta = entry.value;
      if (key is! String || rawPageMeta is! Map) return null;
      final pageMeta = Map<String, Object?>.from(rawPageMeta);
      final value = pageMeta['lastFetchedAt'];
      if (value is! String) return null;
      fetchedAt[key] = DateTime.parse(value);
    }
    if (!pages.keys.every(fetchedAt.containsKey)) return null;
    return _PageCacheDocument(pages: pages, fetchedAt: fetchedAt);
  }

  Future<CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>?>
  _readLegacyCollectionsPage() async {
    final file = await _collectionsFile(null);
    if (await file.exists()) {
      final body = _decodeObject(await file.readAsString());
      final rawItems = body['collections'];
      if (body['version'] != _cacheVersion && rawItems is List) {
        return CommunityCollectionCatalogPage(
          cursor: null,
          items: rawItems
              .map(_decodePublicCollectionCatalogEntry)
              .toList(growable: false),
          nextCursor: null,
        );
      }
    }

    final preferences = await SharedPreferences.getInstance();
    final raw = preferences.getString(_legacyDiscoveryCacheKey);
    if (raw == null || raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is! List) return null;
    return CommunityCollectionCatalogPage(
      cursor: null,
      items: decoded
          .map(_decodePublicCollectionCatalogEntry)
          .toList(growable: false),
      nextCursor: null,
    );
  }

  Future<CommunityCollectionCatalogPage<CommunityCollectionFile>?>
  _readLegacyFilesPage(File file, String remoteId) async {
    final body = _decodeObject(await file.readAsString());
    if (body['remoteId'] != remoteId) return null;
    final rawItems = body['files'];
    if (body['version'] == _cacheVersion || rawItems is! List) return null;
    return CommunityCollectionCatalogPage(
      cursor: null,
      items: rawItems
          .map(_decodeCommunityCollectionFile)
          .toList(growable: false),
      nextCursor: null,
    );
  }

  Future<void> _writeCollectionsPage(
    String? categoryId,
    CommunityCollectionCatalogPage<PublicCollectionCatalogEntry> page, {
    required DateTime fetchedAt,
  }) async {
    await _ensureCollectionsDocument(categoryId);
    final document =
        _collectionsDocuments[categoryId] ??
        _PageCacheDocument<PublicCollectionCatalogEntry>(
          pages: {},
          fetchedAt: {},
        );
    _setPage(document, page, fetchedAt: fetchedAt);
    _collectionsDocuments[categoryId] = document;
    await _writeCollectionsDocument(categoryId, document);
  }

  Future<void> _writeFilesPage(
    String remoteId,
    CommunityCollectionCatalogPage<CommunityCollectionFile> page, {
    required DateTime fetchedAt,
  }) async {
    await _ensureFilesDocument(remoteId);
    final document =
        _filesDocuments[remoteId] ??
        _PageCacheDocument<CommunityCollectionFile>(pages: {}, fetchedAt: {});
    _setPage(document, page, fetchedAt: fetchedAt);
    _filesDocuments[remoteId] = document;
    await _writeFilesDocument(remoteId, document);
  }

  void _setPage<T>(
    _PageCacheDocument<T> document,
    CommunityCollectionCatalogPage<T> page, {
    required DateTime fetchedAt,
  }) {
    final key = _pageKey(page.cursor);
    document.pages[key] = page;
    document.fetchedAt[key] = fetchedAt;
    _pruneDisconnectedPages(document);
  }

  void _pruneDisconnectedPages<T>(_PageCacheDocument<T> document) {
    final first = document.pages[_firstPageKey];
    if (first == null) return;

    final reachable = <String>{_firstPageKey};
    var cursor = first.nextCursor;
    while (cursor != null && cursor.isNotEmpty) {
      final key = _pageKey(cursor);
      if (!reachable.add(key)) break;
      final page = document.pages[key];
      if (page == null) break;
      cursor = page.nextCursor;
    }

    document.pages.removeWhere((key, _) => !reachable.contains(key));
    document.fetchedAt.removeWhere((key, _) => !reachable.contains(key));
  }

  Future<void> _writeCollectionsDocument(
    String? categoryId,
    _PageCacheDocument<PublicCollectionCatalogEntry> document,
  ) async {
    final previous =
        _collectionsWriteTails[categoryId] ?? Future<void>.value();
    final write = previous.then<void>(
      (_) => _writeCollectionsDocumentNow(categoryId, document),
    );
    _collectionsWriteTails[categoryId] = write.catchError((_) {});
    await write;
  }

  Future<void> _writeCollectionsDocumentNow(
    String? categoryId,
    _PageCacheDocument<PublicCollectionCatalogEntry> document,
  ) async {
    final file = await _collectionsFile(categoryId);
    final metaFile = await _collectionsMetaFile(categoryId);
    await file.parent.create(recursive: true);
    final body = jsonEncode({
      'version': _cacheVersion,
      'pages': _encodePages(document.pages),
    });
    await file.writeAsString(body);
    await metaFile.writeAsString(
      jsonEncode({
        'version': _cacheVersion,
        'contentHash': sha256.convert(utf8.encode(body)).toString(),
        'pages': _encodePageMeta(document.fetchedAt),
      }),
    );
  }

  Future<void> _writeFilesDocument(
    String remoteId,
    _PageCacheDocument<CommunityCollectionFile> document,
  ) async {
    final previous = _filesWriteTails[remoteId] ?? Future<void>.value();
    final write = previous.then<void>(
      (_) => _writeFilesDocumentNow(remoteId, document),
    );
    _filesWriteTails[remoteId] = write.catchError((_) {});
    await write;
  }

  Future<void> _writeFilesDocumentNow(
    String remoteId,
    _PageCacheDocument<CommunityCollectionFile> document,
  ) async {
    final (file, metaFile) = await _filesCacheFiles(remoteId);
    final body = jsonEncode({
      'version': _cacheVersion,
      'remoteId': remoteId,
      'pages': _encodePages(document.pages),
    });
    await file.writeAsString(body);
    await metaFile.writeAsString(
      jsonEncode({
        'version': _cacheVersion,
        'contentHash': sha256.convert(utf8.encode(body)).toString(),
        'pages': _encodePageMeta(document.fetchedAt),
      }),
    );
  }

  Map<String, Object?> _encodePages<T>(
    Map<String, CommunityCollectionCatalogPage<T>> pages,
  ) {
    return pages.map(
      (key, page) => MapEntry(key, {
        'cursor': page.cursor,
        'collection': page.collection?.toJson(),
        'nextCursor': page.nextCursor,
        'items': page.items.map(_encodeItem).toList(growable: false),
      }),
    );
  }

  Object? _encodeItem<T>(T item) {
    return switch (item) {
      final PublicCollectionCatalogEntry catalogEntry => catalogEntry.toJson(),
      final CommunityCollectionFile file => file.toJson(),
      _ => throw StateError('Unsupported community catalog item'),
    };
  }

  Map<String, Object?> _encodePageMeta(Map<String, DateTime> fetchedAt) {
    return fetchedAt.map(
      (key, value) => MapEntry(key, {'lastFetchedAt': value.toIso8601String()}),
    );
  }

  /// 日志中的页面标识：首页或游标哈希的前 8 位，不输出完整游标。
  String _pageLabel(String? cursor) {
    final key = _pageKey(cursor);
    return key == _firstPageKey ? key : key.substring(0, 8);
  }

  String _pageKey(String? cursor) {
    final normalized = _normalizeCursor(cursor);
    if (normalized == null) return _firstPageKey;
    return sha256.convert(utf8.encode(normalized)).toString();
  }

  String? _normalizeCursor(String? cursor) {
    final value = cursor?.trim();
    return value == null || value.isEmpty ? null : value;
  }
}

Map<String, Object?> _decodeObject(String raw) {
  final decoded = jsonDecode(raw);
  if (decoded is! Map) throw const FormatException('Expected JSON object');
  return Map<String, Object?>.from(decoded);
}

String? _readNullableString(Object? value) {
  if (value == null) return null;
  if (value is String) return value;
  throw const FormatException('Expected nullable string');
}

PublicCollectionCatalogEntry _decodePublicCollectionCatalogEntry(
  Object? value,
) {
  if (value is! Map) {
    throw const FormatException('Invalid collection catalog entry');
  }
  return PublicCollectionCatalogEntry.fromJson(
    Map<String, Object?>.from(value),
  );
}

CommunityCollectionFile _decodeCommunityCollectionFile(Object? value) {
  if (value is! Map) throw const FormatException('Invalid collection file');
  return CommunityCollectionFile.fromJson(Map<String, Object?>.from(value));
}

final communityCollectionCatalogServiceProvider =
    Provider<CommunityCollectionCatalogService>((ref) {
      return CommunityCollectionCatalogService(
        api: ref.watch(communityCollectionApiProvider),
      );
    });
