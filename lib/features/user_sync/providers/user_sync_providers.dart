import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/providers.dart';
import '../../../providers/audio_library_provider.dart';
import '../../../providers/collection_provider.dart';
import '../../../providers/daily_study_time_provider.dart';
import '../../../providers/learning_session/favorite_review_due_count_provider.dart';
import '../../../providers/study_duration_provider.dart';
import '../../../providers/study_stats_provider.dart';
import '../../../services/runtime_endpoint_router.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/supabase_startup_gate.dart';
import '../../local_account/providers/local_account_providers.dart';
import '../../../services/app_logger.dart';
import '../../community_collections/data/community_collection_repository.dart';
import '../../community_collections/data/community_sync_service.dart';
import '../application/favorite_schedule_sync.dart';
import '../application/sync_manager.dart';
import 'audio_progress_sync_providers.dart';
import '../../../providers/learning_progress_provider.dart';
import 'favorite_sync_providers.dart';
import 'study_time_sync_providers.dart';
import '../application/user_sync_service.dart';
import '../data/sync_api_client.dart';
import '../data/sync_repository.dart';
import '../data/cloud_drive_subscription_repository.dart';
import '../data/podcast_subscription_repository.dart';
import '../data/subscription_collection_removal.dart';
import '../domain/user_sync_settings.dart';
import 'user_sync_settings_providers.dart';
import '../../memory_scheduler/providers/memory_scheduler_providers.dart';
import '../../podcast/podcast_repository.dart';
import '../../cloud_drive/cloud_subscriptions.dart';

/// 登录或主动开启同步后尚未展示的首次同步选择提示，值为所属账号。
///
/// 云端检查耗时较长，期间用户可能离开设置页，因此请求不绑定页面，由当前可见页面的
/// 监听组件展示一次。不从持久化的待选择状态推断，避免每次返回页面都补弹。
class InitialSyncPrompt extends Notifier<String?> {
  @override
  String? build() => null;

  void request(String userId) => state = userId;
  void clear() => state = null;
}

final initialSyncPromptProvider = NotifierProvider<InitialSyncPrompt, String?>(
  InitialSyncPrompt.new,
);

final userSyncServiceProvider = Provider<UserSyncService>((ref) {
  final database = ref.watch(appDatabaseProvider);
  // 只有本机数据归属的账号才视为同步账号；登录其它账号、等待确认清空本机数据期间不同步。
  String? currentUserId() {
    if (!ref.mounted || !ref.read(supabaseSdkReadyProvider)) return null;
    final userId = ref.read(supabaseAuthClientProvider).currentUser?.id;
    return userId != null &&
            ref.read(localAccountProvider).owner?.userId == userId
        ? userId
        : null;
  }

  Future<void> refreshLocal() async {
    if (!ref.mounted) return;
    await Future.wait([
      ref.read(audioLibraryProvider.notifier).loadLibrary(),
      ref.read(learningProgressProvider.notifier).loadAll(),
      ref.read(collectionListProvider.notifier).loadCollections(),
    ]);
    if (!ref.mounted) return;
    invalidateFavoriteSentenceDueCounts(ref.invalidate);
    ref.invalidate(favoriteVocabularyDueCountProvider);
    // 其它设备的学习时长投影后，学习统计需要重新读取派生合计。
    ref.invalidate(studyDurationRecordsProvider);
    ref.invalidate(studyStatsProvider);
    ref.invalidate(dailyStudyTimeProvider);
  }

  final repository = SyncRepository(database: database);
  final service = UserSyncService(
    audioProgress: ref.watch(audioProgressSyncProvider),
    enabled: ref.read(userSyncRunEnabledProvider),
    categories: ref.read(userSyncSettingsProvider).categories,
    repository: repository,
    collections: ref.watch(communityCollectionRepositoryProvider),
    podcasts: PodcastSubscriptionRepository(
      database,
      ref.watch(subscriptionCollectionRemovalProvider),
    ),
    refreshPodcasts: () async {
      if (!ref.mounted) return;
      final pending = ref
          .read(collectionListProvider)
          .rawCollections
          .where(
            (row) =>
                row.isPodcast &&
                !row.hasPodcastFeedMeta &&
                (!row.hasPodcastRefreshError || row.isAwaitingLibraryContent),
          )
          .iterator;
      Future<void> refreshNext() async {
        while (ref.mounted && pending.moveNext()) {
          final id = pending.current.id;
          try {
            await ref.read(podcastRepositoryProvider).refresh(id);
          } catch (error) {
            AppLogger.log(
              'UserSync',
              '播客补全失败 event=podcast_refresh_failed errorType=${error.runtimeType}',
            );
          }
        }
      }

      await Future.wait([refreshNext(), refreshNext()]);
    },
    cloudDrives: CloudDriveSubscriptionRepository(
      database,
      ref.watch(subscriptionCollectionRemovalProvider),
    ),
    refreshCloudDrives: () async {
      if (!ref.mounted) return;
      await ref.read(cloudSubscriptionsProvider).refreshPending();
    },
    favorites: ref.watch(favoriteSyncRepositoryProvider),
    favoriteOutbox: ref.watch(favoriteSyncOutboxProvider),
    favoriteReviews: ref.watch(favoriteReviewSyncRepositoryProvider),
    favoriteReviewOutbox: ref.watch(favoriteReviewSyncOutboxProvider),
    studyTimeOutbox: ref.watch(studyTimeSyncOutboxProvider),
    studyStatistics: database.studyStatisticsDao,
    favoriteSchedules: (changes) async {
      if (!ref.mounted) return;
      await applyFavoriteScheduleChanges(
        ref.read(memorySchedulerProvider),
        ref.read(favoriteSyncRepositoryProvider),
        changes,
      );
    },
    currentUserId: currentUserId,
    createRemote: (userId) {
      final coordinator = ref.read(supabaseTokenCoordinatorProvider);
      if (coordinator == null) throw StateError('同步鉴权尚未就绪');
      return SyncApiClient.authenticated(
        tokenCoordinator: coordinator,
        endpointRouter: runtimeEndpointRouter,
        expectedUserId: userId,
        currentUserId: currentUserId,
      );
    },
    refreshLocal: refreshLocal,
    refreshContent: (localCollectionId) async {
      if (!ref.mounted) return;
      final outcome = await ref
          .read(communitySyncServiceProvider)
          .syncCollection(localCollectionId, onlyIfPending: true);
      // 未请求远端（节流、已补全或无订阅）时数据未变，不重新加载列表，避免界面闪烁。
      if (outcome is CommunitySyncCompleted) await refreshLocal();
    },
  );
  ref.listen<bool>(userSyncRunEnabledProvider, (_, enabled) {
    unawaited(service.setEnabled(enabled));
  });
  ref.listen<Set<UserSyncCategory>>(
    userSyncSettingsProvider.select((settings) => settings.categories),
    (_, categories) => unawaited(service.setCategories(categories)),
  );
  // 收藏属于用户操作，入队后立即同步，不等定时轮询。
  final favoriteEnqueued = ref
      .watch(favoriteSyncOutboxProvider)
      .enqueued
      .listen((_) {
        // 退出登录或账号待切换时只留记录，不能借此启动会话。
        if (service.activeUserId == null) return;
        unawaited(service.requestSync(reason: 'favorite_change'));
      });
  // 学习任务结束时批量上传本次学习时长、学习进度与收藏复习；学习过程中的轮询不为它们单独推送。
  final studySessionEnded = ref
      .watch(studyTimeServiceProvider)
      .studySessionEnded
      .listen((_) {
        unawaited(service.requestSync(reason: 'study_session_end'));
      });
  ref.onDispose(() {
    unawaited(favoriteEnqueued.cancel());
    unawaited(studySessionEnded.cancel());
    unawaited(service.dispose());
  });
  return service;
});

final userSyncStateProvider = StreamProvider<UserSyncState>((ref) async* {
  final service = ref.watch(userSyncServiceProvider);
  yield service.state;
  yield* service.states;
});

/// 同步入口是否可见：同步已启用且有账号（状态未停止）。未启用时设置页隐藏同步行。
final userSyncAvailableProvider = Provider<bool>((ref) {
  final phase = ref.watch(userSyncStateProvider).value?.phase;
  return phase != null && phase != SyncPhase.stopped;
});
