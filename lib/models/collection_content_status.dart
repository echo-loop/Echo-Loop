import 'collection.dart';

/// 合集资料的加载状态，决定资源库标记与详情页空态文案。
enum CollectionContentStatus {
  /// 资料已就绪：本地合集、已补全的社区订阅、已加载的播客。
  ready,

  /// 资料仍在后台补全，最近一次尚未失败。
  loading,

  /// 最近一次资料加载失败；用户下拉可重试，后台也会继续尝试。
  failed,
}

/// 计算合集的资料加载状态。
///
/// [failedCommunityIds] 是最近一次社区同步中资料加载失败的本地合集 ID，只在内存中保存：
/// App 重启后由下一次同步重新判定，因此不需要持久化。
CollectionContentStatus collectionContentStatus(
  Collection collection, {
  required Set<String> failedCommunityIds,
}) {
  if (collection.isCommunity) {
    if (!collection.communityContentPending) {
      return CollectionContentStatus.ready;
    }
    return failedCommunityIds.contains(collection.id)
        ? CollectionContentStatus.failed
        : CollectionContentStatus.loading;
  }
  if (collection.isPodcast) {
    if (collection.hasPodcastRefreshError) {
      return CollectionContentStatus.failed;
    }
    // Feed 元信息未加载前仍在补全，而不是「暂无文件」。
    if (!collection.hasPodcastFeedMeta) {
      return CollectionContentStatus.loading;
    }
  }
  return CollectionContentStatus.ready;
}
