import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/app_toast.dart';
import '../../../services/app_logger.dart';
import '../application/sync_manager.dart';
import '../application/user_sync_service.dart';
import '../domain/initial_sync_plan.dart';
import '../providers/user_sync_providers.dart';

Future<void> showInitialSyncChoice(
  BuildContext context,
  WidgetRef ref,
  UserSyncState state, {
  String source = 'manual',
}) async {
  final l10n = AppLocalizations.of(context)!;
  final service = ref.read(userSyncServiceProvider);
  final userId = state.userId ?? service.activeUserId;
  if (service.activeUserId != userId) return;
  AppLogger.log(
    'UserSync',
    '展示首次同步选择 event=initial_choice_shown source=$source hasCloudHistory=${state.hasCloudHistory}',
  );
  var strategy = InitialSyncStrategy.merge;
  final chosen = await showDialog<InitialSyncStrategy>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: Text(l10n.userSyncTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(l10n.userSyncScope),
              const SizedBox(height: 8),
              Text(l10n.userSyncDeferredSetupHint),
              if (state.hasCloudHistory) ...[
                const SizedBox(height: 8),
                RadioGroup<InitialSyncStrategy>(
                  groupValue: strategy,
                  onChanged: (value) {
                    if (value != null) setState(() => strategy = value);
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final option in InitialSyncStrategy.values)
                        RadioListTile<InitialSyncStrategy>(
                          contentPadding: EdgeInsets.zero,
                          value: option,
                          title: Text(switch (option) {
                            InitialSyncStrategy.cloud => l10n.userSyncCloud,
                            InitialSyncStrategy.merge => l10n.userSyncMerge,
                            InitialSyncStrategy.local => l10n.userSyncLocal,
                          }),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(l10n.userSyncLater),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, strategy),
            child: Text(l10n.userSyncStart),
          ),
        ],
      ),
    ),
  );
  if (!context.mounted) return;
  try {
    if (chosen == null) {
      await service.deferInitialChoice(expectedUserId: userId);
      return;
    }
    await service.chooseInitialStrategy(chosen, expectedUserId: userId);
  } catch (_) {
    if (context.mounted) {
      showAppToast(
        overlayState: Overlay.of(context, rootOverlay: true),
        message: l10n.userSyncFailed,
      );
    }
  }
}

/// 所在页面可见（[enabled]）且云端检查完成后，展示一次待处理的首次同步选择。
///
/// 主导航壳与同步设置页各挂一个，由当前可见的一方展示；普通页面返回不会创建新的提示。
class UserSyncPromptListener extends ConsumerStatefulWidget {
  const UserSyncPromptListener({super.key, this.enabled = true});
  final bool enabled;
  @override
  ConsumerState<UserSyncPromptListener> createState() =>
      _UserSyncPromptListenerState();
}

class _UserSyncPromptListenerState
    extends ConsumerState<UserSyncPromptListener> {
  bool _scheduled = false;

  @override
  void initState() {
    super.initState();
    _schedulePrompt();
  }

  @override
  void didUpdateWidget(covariant UserSyncPromptListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.enabled && widget.enabled) _schedulePrompt();
  }

  void _schedulePrompt() {
    if (_scheduled ||
        !widget.enabled ||
        ref.read(initialSyncPromptProvider) == null) {
      return;
    }
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _scheduled = false;
      if (!mounted || !widget.enabled) return;
      final userId = ref.read(initialSyncPromptProvider);
      if (userId == null) return;
      final current = ref.read(userSyncStateProvider).value;
      if (current == null ||
          current.userId != userId ||
          current.phase != SyncPhase.idle) {
        return;
      }
      ref.read(initialSyncPromptProvider.notifier).clear();
      if (!current.awaitingChoice || current.initialChoiceDeferred) return;
      await showInitialSyncChoice(context, ref, current, source: 'auto');
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(initialSyncPromptProvider, (_, _) => _schedulePrompt());
    ref.listen(userSyncStateProvider, (_, _) => _schedulePrompt());
    return const SizedBox.shrink();
  }
}
