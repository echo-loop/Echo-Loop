import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/providers.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/supabase_startup_gate.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../application/study_time_sync.dart';
import '../data/sync_repository.dart';

/// 学习时长的拥有者端口与出站入口：学习统计写入事务内取拥有者并同事务入队。
final studyTimeSyncOutboxProvider = Provider<StudyTimeSyncOutbox>((ref) {
  final database = ref.watch(appDatabaseProvider);
  final enabledFlag = remoteFeatureEnabledProvider(RemoteFeature.userSync);
  return StudyTimeSyncOutbox(
    repository: SyncRepository(database: database),
    statistics: database.studyStatisticsDao,
    // 切库后旧实例上仍在排队的写入可能晚于 Provider 销毁，此时按未登录处理。
    activeUserId: () => ref.mounted && ref.read(supabaseSdkReadyProvider)
        ? ref.read(supabaseAuthClientProvider).currentUser?.id
        : null,
    isSyncEnabled: () => ref.mounted && ref.read(enabledFlag),
  );
});
