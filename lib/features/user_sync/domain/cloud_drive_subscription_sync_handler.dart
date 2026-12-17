import '../../cloud_drive/cloud_drive_sync_key.dart';
import 'subscription_sync_handler.dart';
import 'sync_local_state.dart';

const cloudDriveSubscriptionEntityType = 'cloud_drive_subscription';

/// 网盘目录订阅：业务数据为 `{folderKey}`，自然键同 folderKey。
final class CloudDriveSubscriptionSyncHandler extends SubscriptionSyncHandler {
  CloudDriveSubscriptionSyncHandler(
    Future<void> Function(SyncScope, Set<String>) writeSubscriptions,
    Future<void> Function(SyncScope, String) detachSubscription,
  ) : super(
        entityType: cloudDriveSubscriptionEntityType,
        keyField: 'folderKey',
        validateKey: _validateFolderKey,
        writeSubscriptions: writeSubscriptions,
        detachSubscription: (scope, _, key) => detachSubscription(scope, key),
      );
}

String _validateFolderKey(String key) {
  if (CloudDriveSyncKey.parse(key) == null) {
    throw const FormatException('网盘订阅自然键无效');
  }
  return key;
}
