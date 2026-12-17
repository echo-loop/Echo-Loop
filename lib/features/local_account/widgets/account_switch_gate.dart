import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../services/app_logger.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/dialogs/confirm_dialog.dart';
import '../../auth/auth_display_provider.dart';
import '../../auth/providers/auth_providers.dart';
import '../../user_sync/providers/user_sync_providers.dart';
import '../application/local_data_reset.dart';
import '../domain/last_signed_in_account.dart';
import '../providers/local_account_providers.dart';

const _logTag = 'LocalAccount';

/// 账号切换的界面入口：登录了与本机数据归属不同的账号时，确认后清空本机数据并为新账号
/// 启动同步；取消则退出新账号，本机数据仍归原账号。
///
/// 用户已在登录页确认「使用其他账号登录」时不再二次确认。导航壳持有本组件，
/// [enabled] 为假（根路由被覆盖）时延后处理，避免与路由切换同时弹窗。
class AccountSwitchGate extends ConsumerStatefulWidget {
  const AccountSwitchGate({
    super.key,
    this.enabled = true,
    this.resetData = resetLocalData,
  });

  final bool enabled;

  /// 清空本机数据的实现；测试替换为不触碰真实文件与数据库的版本。
  final Future<void> Function(WidgetRef ref) resetData;

  @override
  ConsumerState<AccountSwitchGate> createState() => _AccountSwitchGateState();
}

class _AccountSwitchGateState extends ConsumerState<AccountSwitchGate> {
  bool _isHandling = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check());
  }

  @override
  void didUpdateWidget(covariant AccountSwitchGate oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled) _check();
  }

  void _check() {
    if (!mounted || !widget.enabled || _isHandling) return;
    final candidate = ref.read(localAccountProvider).switchCandidateUserId;
    if (candidate == null) return;
    _isHandling = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_handle(candidate).whenComplete(() => _isHandling = false));
    });
  }

  Future<void> _handle(String candidateUserId) async {
    if (!mounted) return;
    final session = ref.read(supabaseSessionProvider).value;
    final state = ref.read(localAccountProvider);
    if (session == null ||
        session.user.id != candidateUserId ||
        state.switchCandidateUserId != candidateUserId) {
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    final controller = ref.read(localAccountProvider.notifier);
    final confirmed =
        state.isSwitchConfirmed ||
        await showConfirmDialog(
              context: context,
              title: l10n.authAccountMismatchTitle,
              message: l10n.authAccountMismatchMessage(
                _ownerLabel(l10n, state.owner),
              ),
              isDestructive: true,
              confirmLabel: l10n.authAccountMismatchConfirm,
              cancelLabel: l10n.authAccountMismatchCancel,
            ) ==
            true;
    if (!mounted) return;
    if (!confirmed) {
      AppLogger.log(_logTag, '用户取消切换，退出新账号 event=account_switch_canceled');
      controller.dismissSwitch();
      await ref.read(authControllerProvider).signOut();
      return;
    }
    final overlay = Overlay.of(context, rootOverlay: true);
    final navigator = Navigator.of(context, rootNavigator: true);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => _ResettingDialog(message: l10n.authResettingLocalData),
      ),
    );
    try {
      await widget.resetData(ref);
      controller.completeSwitch(session);
      final sync = ref.read(userSyncServiceProvider);
      unawaited(sync.onSessionChanged(session.user.id));
      navigator.pop();
      showAppToast(overlayState: overlay, message: l10n.authResetLocalDataDone);
    } catch (error, stackTrace) {
      AppLogger.log(
        _logTag,
        '清空本机数据失败 event=reset_failed errorType=${error.runtimeType}\n$stackTrace',
      );
      navigator.pop();
      controller.dismissSwitch();
      showAppToast(
        overlayState: overlay,
        message: l10n.authResetLocalDataFailed,
      );
      await ref.read(authControllerProvider).signOut();
    }
  }

  String _ownerLabel(AppLocalizations l10n, LastSignedInAccount? owner) {
    final email = owner?.email;
    if (email != null && email.isNotEmpty) return maskAccountEmail(email);
    return switch (owner?.method) {
      AuthDisplayProvider.apple => l10n.authAppleAccount,
      AuthDisplayProvider.google => l10n.authGoogleAccount,
      _ => l10n.account,
    };
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      localAccountProvider.select((state) => state.switchCandidateUserId),
      (_, _) => _check(),
    );
    return const SizedBox.shrink();
  }
}

/// 清空期间的阻塞提示，不可返回或点击关闭。
class _ResettingDialog extends StatelessWidget {
  const _ResettingDialog({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        content: Row(
          children: [
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(width: 16),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }
}
