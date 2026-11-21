import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/app_toast.dart';
import '../../auth/sign_in_required_dialog.dart';
import '../application/sync_manager.dart';
import '../application/user_sync_service.dart';
import '../domain/initial_sync_plan.dart';
import '../providers/user_sync_providers.dart';

Future<void> showInitialSyncChoice(
  BuildContext context,
  WidgetRef ref,
  UserSyncState state,
) async {
  final l10n = AppLocalizations.of(context)!;
  final service = ref.read(userSyncServiceProvider);
  final userId = state.userId ?? service.activeUserId;
  if (service.activeUserId != userId) return;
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
              const SizedBox(height: 12),
              Text(l10n.userSyncCounts(state.localCount, state.cloudCount)),
              if (state.hasCloudHistory) ...[
                const SizedBox(height: 12),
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
                if (strategy == InitialSyncStrategy.cloud)
                  Text(l10n.userSyncRemovalWarning),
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
  if (chosen == null || !context.mounted) return;
  try {
    await ref
        .read(userSyncServiceProvider)
        .chooseInitialStrategy(chosen, expectedUserId: userId);
  } catch (_) {
    if (context.mounted) {
      showAppToast(
        overlayState: Overlay.of(context, rootOverlay: true),
        message: l10n.userSyncFailed,
      );
    }
  }
}

/// 失败提示指明合集和原因；多个合集时只列出第一个名称并给出总数。
String _failureMessage(AppLocalizations l10n, List<UserSyncFailure> failures) {
  final first = failures.first;
  final name = first.collectionName ?? l10n.userSyncFailureUnknownCollection;
  if (failures.length > 1) {
    return l10n.userSyncFailuresMultiple(failures.length, name);
  }
  return switch (first.reason) {
    UserSyncFailureReason.unavailable => l10n.userSyncFailureUnavailable(name),
    UserSyncFailureReason.conflict => l10n.userSyncFailureConflict(name),
    UserSyncFailureReason.notApplied => l10n.userSyncFailureNotApplied(name),
  };
}

/// 导航壳持有提示生命周期；选择可推迟，合集页保留入口。
class UserSyncPromptListener extends ConsumerStatefulWidget {
  const UserSyncPromptListener({super.key, this.enabled = true});
  final bool enabled;
  @override
  ConsumerState<UserSyncPromptListener> createState() =>
      _UserSyncPromptListenerState();
}

class _UserSyncPromptListenerState
    extends ConsumerState<UserSyncPromptListener> {
  bool _offered = false;
  bool _open = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _offer(ref.read(userSyncStateProvider).value);
    });
  }

  @override
  void didUpdateWidget(covariant UserSyncPromptListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.enabled && !oldWidget.enabled) {
      _offer(ref.read(userSyncStateProvider).value);
    }
  }

  void _offer(UserSyncState? state) {
    if (state == null) return;
    if (state.phase == SyncPhase.stopped) _offered = false;
    if (!widget.enabled || !state.awaitingChoice || _offered || _open) return;
    _offered = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (!widget.enabled) {
        _offered = false;
        return;
      }
      final current = ref.read(userSyncStateProvider).value;
      if (current == null || !current.awaitingChoice) {
        _offered = false;
        return;
      }
      _open = true;
      try {
        await showInitialSyncChoice(context, ref, current);
      } finally {
        _open = false;
      }
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(userSyncStateProvider, (previous, next) => _offer(next.value));
    return const SizedBox.shrink();
  }
}

class UserSyncBanner extends ConsumerWidget {
  const UserSyncBanner({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(userSyncStateProvider).value;
    if (state == null || state.phase == SyncPhase.stopped) {
      return const SizedBox.shrink();
    }
    final l10n = AppLocalizations.of(context)!;
    final showFailures = !state.awaitingChoice && state.failures.isNotEmpty;
    final message = state.awaitingChoice
        ? l10n.userSyncChoose
        : showFailures
        ? _failureMessage(l10n, state.failures)
        : switch (state.phase) {
            SyncPhase.syncing => l10n.userSyncRunning,
            SyncPhase.offline => l10n.userSyncOffline,
            SyncPhase.authenticationRequired => l10n.userSyncSignIn,
            SyncPhase.error => l10n.userSyncFailed,
            _ =>
              state.isInitializing
                  ? l10n.userSyncChecking
                  : state.pendingCount > 0
                  ? l10n.userSyncPending(state.pendingCount)
                  : l10n.userSyncSynced,
          };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.cloud_sync_outlined, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(message, style: Theme.of(context).textTheme.bodySmall),
                if (state.lastSuccess case final last?)
                  Text(
                    l10n.userSyncLastSuccess(
                      MaterialLocalizations.of(context)
                          .formatTimeOfDay(TimeOfDay.fromDateTime(last)),
                    ),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
              ],
            ),
          ),
          TextButton(
            onPressed: state.awaitingChoice
                ? () => showInitialSyncChoice(context, ref, state)
                : showFailures
                // 失败是终态，重试不会改变结果；确认知晓后清除提示。
                ? () => ref.read(userSyncServiceProvider).dismissFailures()
                : state.phase == SyncPhase.authenticationRequired
                ? () => openSignInPage(context)
                : () => ref.read(userSyncServiceProvider).requestSync(),
            child: Text(
              state.awaitingChoice
                  ? l10n.userSyncChoose
                  : showFailures
                  ? l10n.userSyncDismissFailures
                  : state.phase == SyncPhase.authenticationRequired
                  ? l10n.authSignInButton
                  : l10n.retry,
            ),
          ),
        ],
      ),
    );
  }
}
