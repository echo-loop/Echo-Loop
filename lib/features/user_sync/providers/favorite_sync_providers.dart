import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/providers.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/supabase_startup_gate.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../application/favorite_review_sync.dart';
import '../application/favorite_sync_outbox.dart';
import '../data/favorite_review_sync_repository.dart';
import '../data/favorite_sync_repository.dart';
import '../data/sync_repository.dart';

/// 收藏同步的本机读写入口（不发起网络请求）。同步服务与出站入口共用这一实例。
final favoriteSyncRepositoryProvider = Provider<FavoriteSyncRepository>((ref) {
  return FavoriteSyncRepository(database: ref.watch(appDatabaseProvider));
});

/// 收藏本机变化的出站入口。生命周期 provider 只依赖本文件，不依赖同步服务的启动流程。
final favoriteSyncOutboxProvider = Provider<FavoriteSyncOutbox>((ref) {
  final enabledFlag = remoteFeatureEnabledProvider(RemoteFeature.userSync);
  return FavoriteSyncOutbox(
    repository: SyncRepository(database: ref.watch(appDatabaseProvider)),
    favorites: ref.watch(favoriteSyncRepositoryProvider),
    activeUserId: () => ref.read(supabaseSdkReadyProvider)
        ? ref.read(supabaseAuthClientProvider).currentUser?.id
        : null,
    isSyncEnabled: () => ref.read(enabledFlag),
  );
});

/// 收藏复习进度的本机读写入口（不发起网络请求）。
final favoriteReviewSyncRepositoryProvider =
    Provider<FavoriteReviewSyncRepository>((ref) {
      return FavoriteReviewSyncRepository(
        database: ref.watch(appDatabaseProvider),
        favorites: ref.watch(favoriteSyncRepositoryProvider),
      );
    });

/// 收藏复习的出站入口：作为记忆调度的评分提交观察者，与评分同事务入队。
final favoriteReviewSyncOutboxProvider = Provider<FavoriteReviewSyncOutbox>((
  ref,
) {
  final enabledFlag = remoteFeatureEnabledProvider(RemoteFeature.userSync);
  return FavoriteReviewSyncOutbox(
    repository: SyncRepository(database: ref.watch(appDatabaseProvider)),
    reviews: ref.watch(favoriteReviewSyncRepositoryProvider),
    activeUserId: () => ref.read(supabaseSdkReadyProvider)
        ? ref.read(supabaseAuthClientProvider).currentUser?.id
        : null,
    isSyncEnabled: () => ref.read(enabledFlag),
  );
});
