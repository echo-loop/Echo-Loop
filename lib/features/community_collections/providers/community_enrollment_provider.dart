import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../analytics/models/event_names.dart';
import '../../../services/app_logger.dart';
import '../data/community_collection_repository.dart';
import '../models/community_collection_models.dart';
import '../../user_sync/providers/user_sync_providers.dart';

part 'community_enrollment_provider.g.dart';

const _logTag = 'CommunityEnrollment';

/// enroll 的结果：本地合集 ID 和是否刚创建。
class CommunityEnrollResult {
  final String localCollectionId;
  final bool createdNew;

  const CommunityEnrollResult({
    required this.localCollectionId,
    required this.createdNew,
  });
}

/// 社区合集加入和移除的业务入口。
@Riverpod(keepAlive: true)
class CommunityEnrollment extends _$CommunityEnrollment {
  @override
  void build() {}

  /// 使用已缓存元数据立即加入本地，并排队同步订阅关系。
  Future<CommunityEnrollResult> enroll(
    String remoteId, {
    PublicCollectionCatalogEntry? metadata,
  }) async {
    final service = ref.read(userSyncServiceProvider);
    try {
      final localId = await service.subscribe(remoteId, metadata: metadata);
      if (!ref.mounted) {
        return CommunityEnrollResult(
          localCollectionId: localId,
          createdNew: true,
        );
      }
      ref.read(analyticsServiceProvider).track(
        Events.communityCollectionEnroll,
        {EventParams.remoteId: remoteId},
      );
      return CommunityEnrollResult(
        localCollectionId: localId,
        createdNew: true,
      );
    } on CommunityCollectionAlreadyEnrolledError catch (error) {
      return CommunityEnrollResult(
        localCollectionId: error.localId,
        createdNew: false,
      );
    } catch (error, stackTrace) {
      AppLogger.log(_logTag, '加入社区订阅失败 errorType=${error.runtimeType}');
      AppLogger.log(_logTag, stackTrace.toString());
      rethrow;
    }
  }

  /// 移除社区合集及其本地媒体和学习记录。失败时记录异常后继续抛出，由界面提示用户。
  Future<void> remove(String localCollectionId) async {
    try {
      await ref.read(userSyncServiceProvider).unsubscribe(localCollectionId);
    } catch (error, stackTrace) {
      AppLogger.log(_logTag, '移除社区订阅失败 errorType=${error.runtimeType}');
      AppLogger.log(_logTag, stackTrace.toString());
      rethrow;
    }
  }
}
