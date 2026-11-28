import '../../podcast/podcast_sync_key.dart';
import 'subscription_sync_handler.dart';
import 'sync_local_state.dart';

final class PodcastSubscriptionSyncHandler extends SubscriptionSyncHandler {
  PodcastSubscriptionSyncHandler(
    Future<void> Function(SyncScope, Set<String>) writeSubscriptions,
    Future<void> Function(SyncScope, String) detachSubscription,
  ) : super(
        entityType: 'podcast_subscription',
        keyField: 'podcastKey',
        validateKey: _validatePodcastKey,
        writeSubscriptions: writeSubscriptions,
        detachSubscription: (scope, _, key) => detachSubscription(scope, key),
      );
}

String _validatePodcastKey(String key) {
  if (PodcastSyncKey.parse(key) == null) {
    throw const FormatException('播客订阅自然键无效');
  }
  return key;
}
