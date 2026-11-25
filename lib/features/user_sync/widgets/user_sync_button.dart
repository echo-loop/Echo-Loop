import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/svg_action_icon.dart';
import '../../auth/sign_in_required_dialog.dart';
import '../application/sync_manager.dart';
import '../application/user_sync_service.dart';
import '../providers/user_sync_providers.dart';
import 'user_sync_prompts.dart';

/// 「我的」页的同步入口。同步未启用时不显示；按状态决定点击动作：
/// 首次选择未完成时打开选择弹窗，登录失效时引导重新登录，其它状态手动同步。
class UserSyncButton extends ConsumerWidget {
  const UserSyncButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(userSyncStateProvider).value;
    if (state == null || state.phase == SyncPhase.stopped) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    return IconButton(
      tooltip: l10n.userSyncTitle,
      icon: const SvgActionIcon(assetName: 'assets/icon/refresh.svg'),
      // 同步进行中不再重复触发，避免排队多次手动同步。
      onPressed: state.phase == SyncPhase.syncing
          ? null
          : () => _performAction(context, ref, state),
    );
  }

  void _performAction(
    BuildContext context,
    WidgetRef ref,
    UserSyncState state,
  ) {
    if (state.awaitingChoice) {
      showInitialSyncChoice(context, ref, state);
    } else if (state.phase == SyncPhase.authenticationRequired) {
      openSignInPage(context);
    } else {
      ref.read(userSyncServiceProvider).requestSync();
    }
  }
}
