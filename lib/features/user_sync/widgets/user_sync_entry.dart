import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/common/svg_action_icon.dart';
import '../../auth/sign_in_required_dialog.dart';
import '../application/sync_manager.dart';
import '../providers/user_sync_providers.dart';
import 'user_sync_prompts.dart';

/// 同步入口的统一动作，设置页同步行与资源库标题双击共用。
/// 同步未启用或进行中时不做任何事；否则首次选择未完成时打开选择弹窗，
/// 登录失效时引导重新登录，其它状态手动同步。
void triggerUserSyncEntry(BuildContext context, WidgetRef ref) {
  final state = ref.read(userSyncStateProvider).value;
  if (state == null ||
      state.phase == SyncPhase.stopped ||
      state.phase == SyncPhase.syncing) {
    return;
  }
  if (state.awaitingChoice) {
    showInitialSyncChoice(context, ref, state);
  } else if (state.phase == SyncPhase.authenticationRequired) {
    openSignInPage(context);
  } else {
    ref.read(userSyncServiceProvider).requestSync();
  }
}

/// 同步进行中持续旋转，空闲时静止。设置页同步行与资源库标题共用，便于调试时看到同步正在进行。
class UserSyncSpinningIcon extends StatefulWidget {
  const UserSyncSpinningIcon({
    super.key,
    required this.spinning,
    required this.child,
  });

  final bool spinning;
  final Widget child;

  @override
  State<UserSyncSpinningIcon> createState() => _UserSyncSpinningIconState();
}

class _UserSyncSpinningIconState extends State<UserSyncSpinningIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    _updateSpinning();
  }

  @override
  void didUpdateWidget(UserSyncSpinningIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateSpinning();
  }

  void _updateSpinning() {
    if (widget.spinning) {
      if (!_controller.isAnimating) _controller.repeat();
    } else {
      _controller.stop();
      _controller.value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(turns: _controller, child: widget.child);
  }
}

/// 设置页「开发者选项」中的同步数据行。同步未启用时由调用方隐藏；同步进行中图标旋转并禁用。
class UserSyncTile extends ConsumerWidget {
  const UserSyncTile({super.key, required this.leading});

  /// 行首图标，由所在列表提供，以保持与同组其它行一致的图标样式。
  final Widget leading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final syncing =
        ref.watch(userSyncStateProvider).value?.phase == SyncPhase.syncing;
    return ListTile(
      leading: UserSyncSpinningIcon(spinning: syncing, child: leading),
      title: Text(l10n.userSyncDataTitle),
      enabled: !syncing,
      onTap: () => triggerUserSyncEntry(context, ref),
    );
  }
}

/// 资源库标题：双击触发同步（快捷方式）；同步进行中在标题旁显示旋转的同步图标。
class UserSyncShortcutTitle extends ConsumerWidget {
  const UserSyncShortcutTitle({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final syncing =
        ref.watch(userSyncStateProvider).value?.phase == SyncPhase.syncing;
    return GestureDetector(
      onDoubleTap: () => triggerUserSyncEntry(context, ref),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(title),
          if (syncing) ...[
            const SizedBox(width: AppSpacing.xs),
            const UserSyncSpinningIcon(
              spinning: true,
              child: SvgActionIcon(
                assetName: 'assets/icon/refresh.svg',
                size: 20,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
