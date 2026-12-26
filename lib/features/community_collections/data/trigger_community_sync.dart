import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/audio_library_provider.dart';
import '../../../providers/collection_provider.dart';
import '../../../widgets/app_toast.dart';
import 'community_sync_service.dart';

/// 触发社区合集同步，并刷新本地派生状态。
///
/// 传入 [localCollectionId] 时始终强制同步该本地合集，不受 [force] 影响，
/// 也不会更新时间戳为全量同步的节流时间。未传入时同步全部合集，并由 [force]
/// 决定是否跳过全量同步节流。
Future<CommunitySyncOutcome> triggerCommunitySync(
  WidgetRef ref, {
  bool force = false,
  String? localCollectionId,
}) async {
  final service = ref.read(communitySyncServiceProvider);
  final outcome = localCollectionId == null
      ? await service.syncAll(force: force)
      : await service.syncCollection(localCollectionId);
  if (outcome is CommunitySyncCompleted) {
    await ref.read(audioLibraryProvider.notifier).loadLibrary();
    await ref.read(collectionListProvider.notifier).loadCollections();

    final removed = outcome.filesRemoved + outcome.filesMarkedUnavailable;
    if (removed > 0) {
      showRootToast((l10n) => l10n.communityFilesRemoved(removed));
    }
  }
  return outcome;
}
