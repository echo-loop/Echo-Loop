import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/providers.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/supabase_startup_gate.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../data/audio_progress_sync.dart';
import '../data/sync_repository.dart';
import 'favorite_sync_providers.dart';

final audioProgressSyncProvider = Provider<AudioProgressSync>((ref) {
  final database = ref.watch(appDatabaseProvider);
  return AudioProgressSync(
    database,
    ref.watch(favoriteSyncRepositoryProvider),
    SyncRepository(database: database),
  );
});

/// 未登录或同步关闭时保留进度重置的本机语义。
final clearSyncedAudioProgressProvider =
    Provider<Future<void> Function(String, Future<void> Function())>((ref) {
      return (id, clearLocal) async {
        if (!ref.read(supabaseSdkReadyProvider) ||
            !ref.read(remoteFeatureEnabledProvider(RemoteFeature.userSync))) {
          return clearLocal();
        }
        final userId = ref.read(supabaseAuthClientProvider).currentUser?.id;
        if (userId == null) return clearLocal();
        await ref
            .read(audioProgressSyncProvider)
            .clearProgress(userId, id, clearLocal);
      };
    });
