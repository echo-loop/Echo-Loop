import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../data/community_content_failure_store.dart';

part 'community_content_failure_provider.g.dart';

/// 资料加载失败记录的 App 级存储，同步服务写入，资源库与详情页读取。
@Riverpod(keepAlive: true)
CommunityContentFailureStore communityContentFailureStore(Ref ref) {
  final store = CommunityContentFailureStore();
  ref.onDispose(store.dispose);
  return store;
}

/// 资料加载失败的社区合集本地 ID（只读）。
///
/// 只依赖 [communityContentFailureStoreProvider]，不依赖同步服务，读取状态不会拉起数据库等依赖。
/// 记录仅在内存中保存，App 重启后由下一次同步重新判定。
@Riverpod(keepAlive: true)
class CommunityContentFailures extends _$CommunityContentFailures {
  @override
  Set<String> build() {
    final store = ref.watch(communityContentFailureStoreProvider);
    final subscription = store.changes.listen((ids) => state = ids);
    ref.onDispose(subscription.cancel);
    return store.ids;
  }
}
