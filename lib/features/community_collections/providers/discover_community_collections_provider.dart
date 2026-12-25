import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../services/app_logger.dart';
import '../data/community_collection_cache.dart';
import '../models/community_collection_models.dart';
import '../models/community_collection_paging.dart';

part 'discover_community_collections_provider.g.dart';

/// 获取公开社区合集的分页状态；页面只在滚动接近底部时加载下一页。
///
/// 每个类别各自保持分页状态，切换类别时互不覆盖；[categoryId] 为空表示全部合集。
@Riverpod(keepAlive: true)
class DiscoverCommunityCollections extends _$DiscoverCommunityCollections {
  int _operationToken = 0;

  @override
  Future<CommunityCollectionPagedState<PublicCollectionCatalogEntry>> build([
    String? categoryId,
  ]) {
    ref.onDispose(() => _operationToken++);
    return _loadFirstPage();
  }

  /// 手动刷新第一页，并丢弃已经不属于新 cursor 链的后续页面。
  Future<void> refresh({bool force = false}) async {
    final token = ++_operationToken;
    final service = ref.read(communityCollectionCatalogServiceProvider);
    final outcome = await service.refreshCollectionsPage(
      categoryId: categoryId,
      cursor: null,
      force: force,
    );
    if (token != _operationToken) {
      _logStaleResult('refresh');
      return;
    }

    switch (outcome) {
      case CommunityCollectionRefreshUpdated<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >(
        :final items,
      ):
        state = AsyncData(CommunityCollectionPagedState.fromFirstPage(items));
      case CommunityCollectionRefreshThrottled<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >():
        break;
      case CommunityCollectionRefreshFailed<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >(
        :final error,
        :final stackTrace,
      ):
        if (state.value == null) {
          state = AsyncError(error, stackTrace);
        }
    }
  }

  /// 加载当前 cursor 链上的下一页；同一时间只允许一个分页请求。
  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || current.isLoadingMore || !current.hasMore) return;

    final cursor = current.nextCursor;
    if (cursor == null || cursor.isEmpty) return;
    final token = ++_operationToken;
    final service = ref.read(communityCollectionCatalogServiceProvider);
    state = AsyncData(
      current.copyWith(isLoadingMore: true, clearLoadMoreError: true),
    );

    final cached = await service.loadCachedCollectionsPage(
      categoryId: categoryId,
      cursor: cursor,
    );
    if (token != _operationToken) return;
    var hasCachedPage = cached != null;
    var latest = state.value ?? current;
    if (cached != null) {
      latest = latest.replacePage(cached);
      state = AsyncData(latest.copyWith(isLoadingMore: true));
    }

    final outcome = await service.refreshCollectionsPage(
      categoryId: categoryId,
      cursor: cursor,
      force: true,
    );
    if (token != _operationToken) {
      _logStaleResult('loadMore');
      return;
    }
    latest = state.value ?? latest;
    switch (outcome) {
      case CommunityCollectionRefreshUpdated<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >(
        :final items,
      ):
        state = AsyncData(
          (hasCachedPage ? latest.replacePage(items) : latest.appendPage(items))
              .copyWith(isLoadingMore: false, clearLoadMoreError: true),
        );
      case CommunityCollectionRefreshThrottled<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >():
        state = AsyncData(
          latest.copyWith(isLoadingMore: false, clearLoadMoreError: true),
        );
      case CommunityCollectionRefreshFailed<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >(
        :final error,
      ):
        state = AsyncData(
          latest.copyWith(
            isLoadingMore: false,
            loadMoreError: hasCachedPage ? null : error,
            clearLoadMoreError: hasCachedPage,
          ),
        );
    }
  }

  Future<CommunityCollectionPagedState<PublicCollectionCatalogEntry>>
  _loadFirstPage() async {
    final token = ++_operationToken;
    final service = ref.read(communityCollectionCatalogServiceProvider);
    final cached = await service.loadCachedCollectionsPage(
      categoryId: categoryId,
      cursor: null,
    );
    if (token != _operationToken) {
      return state.value ??
          const CommunityCollectionPagedState(pages: []);
    }

    CommunityCollectionPagedState<PublicCollectionCatalogEntry>? cachedState;
    if (cached != null) {
      cachedState = CommunityCollectionPagedState.fromFirstPage(cached);
      state = AsyncData(cachedState);
    }

    // 缓存先展示；每次进入发现页都后台校验第一页，及时反映目录变更。
    final outcome = await service.refreshCollectionsPage(
      categoryId: categoryId,
      cursor: null,
      force: true,
    );
    if (token != _operationToken) {
      _logStaleResult('firstPage');
      return state.value ??
          cachedState ??
          const CommunityCollectionPagedState(pages: []);
    }
    switch (outcome) {
      case CommunityCollectionRefreshUpdated<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >(
        :final items,
      ):
        return CommunityCollectionPagedState.fromFirstPage(items);
      case CommunityCollectionRefreshThrottled<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >():
        return cachedState ?? const CommunityCollectionPagedState(pages: []);
      case CommunityCollectionRefreshFailed<
        CommunityCollectionCatalogPage<PublicCollectionCatalogEntry>
      >(
        :final error,
        :final stackTrace,
      ):
        if (cachedState != null) return cachedState;
        Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// 请求期间已有更新的操作，返回结果被丢弃。
  void _logStaleResult(String operation) {
    AppLogger.log(
      'CommunityCollectionCatalog',
      'stale result discarded category=${categoryId ?? 'all'} '
          'operation=$operation',
    );
  }
}
