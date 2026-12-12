import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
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
import '../../../services/app_logger.dart';
import '../../community_collections/data/community_collection_repository.dart';
import '../../community_collections/data/community_sync_service.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../application/favorite_schedule_sync.dart';
import '../application/sync_manager.dart';
import '../data/account_study_data_cleaner.dart';
import 'audio_progress_sync_providers.dart';
import '../../../providers/learning_progress_provider.dart';
import 'favorite_sync_providers.dart';
import 'study_time_sync_providers.dart';
import '../application/user_sync_service.dart';
import '../data/sync_api_client.dart';
import '../data/sync_repository.dart';
import '../data/podcast_subscription_repository.dart';
import '../data/subscription_collection_removal.dart';
import '../../memory_scheduler/providers/memory_scheduler_providers.dart';
import '../../podcast/podcast_repository.dart';

final userSyncServiceProvider = Provider<UserSyncService>((ref) {
  final database = ref.watch(appDatabaseProvider);
  String? currentUserId() => ref.mounted && ref.read(supabaseSdkReadyProvider)
      ? ref.read(supabaseAuthClientProvider).currentUser?.id
      : null;
  Future<void> refreshLocal() async {
    if (!ref.mounted) return;
    await Future.wait([
      ref.read(audioLibraryProvider.notifier).loadLibrary(),
      ref.read(learningProgressProvider.notifier).loadAll(),
      ref.read(collectionListProvider.notifier).loadCollections(),
    ]);
    if (!ref.mounted) return;
    ref.invalidate(favoriteSentenceDueCountProvider);
    // 其它设备的学习时长投影后，学习统计需要重新读取派生合计。
    ref.invalidate(studyDurationRecordsProvider);
    ref.invalidate(studyStatsProvider);
    ref.invalidate(dailyStudyTimeProvider);
  }

  final enabledFlag = remoteFeatureEnabledProvider(RemoteFeature.userSync);
  final repository = SyncRepository(database: database);
  final service = UserSyncService(
    audioProgress: ref.watch(audioProgressSyncProvider),
    enabled: ref.read(enabledFlag),
    repository: repository,
    accountStudyData: AccountStudyDataCleaner(database: database),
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
  ref.listen<bool>(enabledFlag, (_, enabled) {
    unawaited(service.setEnabled(enabled));
  });
  final connectivity = Connectivity().onConnectivityChanged.listen(
    (_) {
      unawaited(service.requestSync(reason: 'network'));
    },
    onError: (Object error) {
      AppLogger.log(
        'UserSyncNetwork',
        '网络辅助监听不可用 errorType=${error.runtimeType}',
      );
    },
  );
  ref.onDispose(() {
    unawaited(connectivity.cancel());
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
