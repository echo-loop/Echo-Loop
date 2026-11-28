import 'subscription_sync_handler.dart';
import 'sync_local_state.dart';
import 'sync_protocol.dart';

String collectionSubscriptionKey(String id) {
  if (!RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
      .hasMatch(id)) {
    throw const FormatException('社区订阅合集 UUID 无效');
  }
  return id;
}

/// 服务端拒绝订阅时表示合集不可再订阅（已下架或不存在）的错误码。
const _unavailableCollectionCodes = {
  'COLLECTION_NOT_SUBSCRIBABLE',
  'COLLECTION_NOT_FOUND',
};

/// 保留未能同步的本机订阅：解除账号归属，使其不再受云端投影管理。
/// [unavailable] 为 true 时同时标记合集不可用（已下架或不存在）。
typedef DetachSubscription = Future<void> Function(
  SyncScope scope,
  String collectionId, {
  required bool unavailable,
});

class CollectionSubscriptionSyncHandler extends SubscriptionSyncHandler {
  CollectionSubscriptionSyncHandler({
    required super.writeSubscriptions,
    required DetachSubscription detachSubscription,
  }) : super(
         entityType: 'collection_subscription',
         keyField: 'collectionId',
         validateKey: collectionSubscriptionKey,
         detachSubscription: (scope, entry, key) {
           final result = entry.result;
           return detachSubscription(
             scope,
             key,
             unavailable:
                 result is SyncMutationRejected &&
                 _unavailableCollectionCodes.contains(result.code),
           );
         },
       );
}
