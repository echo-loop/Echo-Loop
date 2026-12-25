import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../data/community_collection_cache.dart';
import '../models/community_collection_category.dart';

part 'community_collection_categories_provider.g.dart';

/// 发现页的类别筛选项；先展示缓存，再用服务端数据更新。
///
/// 加载失败只影响筛选栏是否显示，不影响合集列表。
@Riverpod(keepAlive: true)
class CommunityCollectionCategories extends _$CommunityCollectionCategories {
  @override
  Future<CommunityCollectionCategoryList> build() async {
    final service = ref.read(communityCollectionCatalogServiceProvider);
    final cached = await service.loadCachedCategories();
    if (cached != null) state = AsyncData(cached);

    final outcome = await service.refreshCategories();
    return switch (outcome) {
      CommunityCollectionRefreshUpdated(:final items) => items,
      CommunityCollectionRefreshFailed(:final error, :final stackTrace)
          when cached == null =>
        Error.throwWithStackTrace(error, stackTrace),
      _ =>
        cached ??
            (throw StateError('Community collection categories unavailable')),
    };
  }

  /// 重新获取筛选项；失败时保留当前内容。
  Future<void> refresh() async {
    final outcome = await ref
        .read(communityCollectionCatalogServiceProvider)
        .refreshCategories();
    if (!ref.mounted) return;
    if (outcome case CommunityCollectionRefreshUpdated(:final items)) {
      state = AsyncData(items);
    }
  }
}
