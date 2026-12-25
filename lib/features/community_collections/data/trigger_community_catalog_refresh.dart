import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/community_collection_categories_provider.dart';
import '../providers/discover_community_collections_provider.dart';

/// 触发社区合集公开 catalog 的唯一刷新入口。
///
/// 只强制更新当前类别的第一页和类别筛选项；后续页面由用户滚动时按需加载。
Future<void> triggerCommunityCatalogRefresh(
  WidgetRef ref, {
  String? categoryId,
  bool force = false,
}) async {
  await Future.wait([
    ref
        .read(discoverCommunityCollectionsProvider(categoryId).notifier)
        .refresh(force: force),
    ref.read(communityCollectionCategoriesProvider.notifier).refresh(),
  ]);
}
