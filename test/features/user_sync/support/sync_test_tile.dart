import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/features/user_sync/widgets/user_sync_entry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 在独立测试环境中触发同步，无需挂载完整设置页。
class SyncTestTile extends ConsumerWidget {
  const SyncTestTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncing =
        ref.watch(userSyncStateProvider).value?.phase == SyncPhase.syncing;
    return ListTile(
      leading: UserSyncSpinningIcon(
        spinning: syncing,
        child: const Icon(Icons.sync),
      ),
      title: const Text('同步数据'),
      enabled: !syncing,
      onTap: () => triggerUserSyncEntry(context, ref),
    );
  }
}
