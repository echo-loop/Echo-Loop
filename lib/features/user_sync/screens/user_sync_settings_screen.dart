import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';
import '../../../services/app_logger.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/dialogs/confirm_dialog.dart';
import '../../auth/providers/auth_providers.dart';
import '../../auth/sign_in_required_dialog.dart';
import '../../subscription/providers/subscription_controller.dart';
import '../../subscription/state/entitlement_state.dart';
import '../../subscription/widgets/feature_gate.dart';
import '../application/sync_manager.dart';
import '../application/user_sync_service.dart';
import '../domain/sync_local_state.dart';
import '../domain/user_sync_settings.dart';
import '../providers/user_sync_providers.dart';
import '../providers/user_sync_settings_providers.dart';
import '../widgets/user_sync_entry.dart';
import '../widgets/user_sync_prompts.dart';

/// 分组标题与说明文字的横向缩进，与卡片内列表项的文字左缘对齐（主题中列表项横向留白为 12）。
const double _textInset = 12;

/// 多端同步设置：总开关（会员功能）、同步状态与按类别选择同步内容。
class UserSyncSettingsScreen extends ConsumerStatefulWidget {
  const UserSyncSettingsScreen({super.key});

  @override
  ConsumerState<UserSyncSettingsScreen> createState() =>
      _UserSyncSettingsScreenState();
}

class _UserSyncSettingsScreenState
    extends ConsumerState<UserSyncSettingsScreen> {
  String? _pendingEnableUserId;

  void _offerAfterEnable(UserSyncState? state) {
    final userId = _pendingEnableUserId;
    if (userId == null ||
        state == null ||
        state.userId != userId ||
        state.phase == SyncPhase.stopped ||
        state.phase == SyncPhase.syncing) {
      return;
    }
    _pendingEnableUserId = null;
    if (state.phase != SyncPhase.idle ||
        !state.awaitingChoice ||
        state.initialChoiceDeferred) {
      return;
    }
    if (!ref.read(userSyncRunEnabledProvider) ||
        ref.read(supabaseSessionProvider).value?.user.id != userId ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    showInitialSyncChoice(context, ref, state, source: 'enable');
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(
      userSyncStateProvider,
      (_, next) => _offerAfterEnable(next.value),
    );
    ref.listen(supabaseSessionProvider, (_, next) {
      if (next.value?.user.id != _pendingEnableUserId) {
        _pendingEnableUserId = null;
      }
    });
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(userSyncSettingsProvider);
    final entitlement = ref.watch(
      subscriptionControllerProvider.select((state) => state.status),
    );
    final isSignedIn = ref.watch(isAuthenticatedProvider);
    final isRunning = ref.watch(userSyncRunEnabledProvider);
    final isEntitled = entitlement == EntitlementStatus.premium;
    final isPausedByMembership =
        isSignedIn &&
        settings.isEnabled &&
        entitlement == EntitlementStatus.free;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.userSyncSettingsTitle)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.m),
          children: [
            Card(
              child: SwitchListTile(
                title: Text(l10n.userSyncMasterSwitchTitle),
                subtitle: Text(
                  isPausedByMembership
                      ? l10n.userSyncMembershipPaused
                      : isSignedIn && !isEntitled
                      ? l10n.userSyncMembersOnlySubtitle
                      : l10n.userSyncMasterSwitchSubtitle,
                ),
                value: isSignedIn && settings.isEnabled && isEntitled,
                // 已登录但权益尚在确认中时暂不可切换，避免付费用户冷启动时被误判为免费。
                onChanged:
                    isSignedIn && entitlement == EntitlementStatus.unknown
                    ? null
                    : (value) => _onMasterChanged(
                        context,
                        ref,
                        value,
                        isSignedIn: isSignedIn,
                        isEntitled: isEntitled,
                      ),
              ),
            ),
            if (isRunning) ...[
              _SectionHeader(title: l10n.userSyncStatusSection),
              const Card(child: _SyncStatusTiles()),
            ],
            _SectionHeader(title: l10n.userSyncContentSection),
            Card(
              child: Column(
                children: [
                  for (final category in UserSyncCategory.values)
                    SwitchListTile(
                      title: Text(_categoryTitle(l10n, category)),
                      subtitle: switch (_categorySubtitle(l10n, category)) {
                        final text? => Text(text),
                        null => null,
                      },
                      value: settings.categories.contains(category),
                      onChanged: isRunning
                          ? (value) => ref
                                .read(userSyncSettingsProvider.notifier)
                                .setCategory(category, value)
                          : null,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                _textInset,
                AppSpacing.s,
                _textInset,
                AppSpacing.l,
              ),
              child: Text(
                l10n.userSyncContentFooter,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 开启前依次检查登录与会员：未登录引导登录，免费用户提示会员功能。
  Future<void> _onMasterChanged(
    BuildContext context,
    WidgetRef ref,
    bool value, {
    required bool isSignedIn,
    required bool isEntitled,
  }) async {
    final notifier = ref.read(userSyncSettingsProvider.notifier);
    if (!value) {
      _pendingEnableUserId = null;
      await notifier.setEnabled(false);
      return;
    }
    final l10n = AppLocalizations.of(context)!;
    if (!isSignedIn) {
      AppLogger.log(
        'UserSyncSettings',
        '未登录尝试开启同步 event=enable_blocked reason=signed_out',
      );
      await ensureSignedInForAction(
        context: context,
        ref: ref,
        title: l10n.userSyncSignInRequiredTitle,
        message: l10n.userSyncSignInRequiredMessage,
      );
      return;
    }
    if (!isEntitled) {
      AppLogger.log(
        'UserSyncSettings',
        '免费用户尝试开启同步 event=enable_blocked reason=not_member',
      );
      final viewMembership = await showConfirmDialog(
        context: context,
        title: l10n.userSyncMembersOnlyTitle,
        message: l10n.userSyncMembersOnlyMessage,
        confirmLabel: l10n.userSyncViewMembership,
        cancelLabel: l10n.cancel,
      );
      if (viewMembership == true && context.mounted) {
        await openPaywall(context, ref);
      }
      return;
    }
    _pendingEnableUserId = ref.read(supabaseSessionProvider).value?.user.id;
    ref.read(syncLoginPromptProvider.notifier).clear();
    await notifier.setEnabled(true);
    if (mounted) _offerAfterEnable(ref.read(userSyncStateProvider).value);
  }

  static String _categoryTitle(
    AppLocalizations l10n,
    UserSyncCategory category,
  ) => switch (category) {
    UserSyncCategory.collections => l10n.userSyncCategoryCollections,
    UserSyncCategory.favorites => l10n.userSyncCategoryFavorites,
    UserSyncCategory.learningProgress => l10n.userSyncCategoryLearningProgress,
    UserSyncCategory.studyTime => l10n.userSyncCategoryStudyTime,
  };

  static String? _categorySubtitle(
    AppLocalizations l10n,
    UserSyncCategory category,
  ) => switch (category) {
    UserSyncCategory.collections => l10n.userSyncCategoryCollectionsSubtitle,
    UserSyncCategory.favorites => l10n.userSyncCategoryFavoritesSubtitle,
    UserSyncCategory.learningProgress || UserSyncCategory.studyTime => null,
  };
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _textInset,
        AppSpacing.l,
        _textInset,
        AppSpacing.s,
      ),
      child: Text(
        title,
        style: theme.textTheme.labelLarge?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

/// 同步状态与手动操作：上次同步时间、立即同步，以及待完成的首次同步选择。
class _SyncStatusTiles extends ConsumerWidget {
  const _SyncStatusTiles();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(userSyncStateProvider).value;
    final phase = state?.phase ?? SyncPhase.stopped;
    final isSyncing = phase == SyncPhase.syncing;
    // 待选择首次同步方式时只读检查过云端，本机数据尚未参与同步：状态行的按钮换成「启动同步」。
    final isAwaitingChoice = state != null && state.awaitingChoice;
    return Column(
      children: [
        ListTile(
          leading: UserSyncSpinningIcon(
            spinning: isSyncing,
            child: const Icon(Icons.sync_rounded),
          ),
          title: Text(_statusText(context, l10n, state)),
          trailing: isAwaitingChoice
              ? TextButton(
                  onPressed: isSyncing
                      ? null
                      : () => showInitialSyncChoice(context, ref, state),
                  child: Text(l10n.userSyncStartFromSettings),
                )
              : TextButton(
                  onPressed: isSyncing || phase == SyncPhase.stopped
                      ? null
                      : () => triggerUserSyncEntry(context, ref),
                  child: Text(l10n.userSyncNow),
                ),
        ),
      ],
    );
  }

  String _statusText(
    BuildContext context,
    AppLocalizations l10n,
    UserSyncState? state,
  ) {
    if (state?.error is SyncIdentityException) {
      return l10n.userSyncIdentityHalted;
    }
    switch (state?.phase) {
      case SyncPhase.syncing:
        return l10n.userSyncSyncingNow;
      case SyncPhase.offline || SyncPhase.error:
        return l10n.userSyncRetrying;
      case SyncPhase.authenticationRequired:
        return l10n.userSyncSignInExpired;
      case _ when state != null && state.awaitingChoice:
        return l10n.userSyncNeverSynced;
      case _:
        final lastSuccess = state?.lastSuccess;
        if (lastSuccess == null) return l10n.userSyncNeverSynced;
        final locale = Localizations.localeOf(context).toLanguageTag();
        return l10n.userSyncLastSynced(
          DateFormat.MMMd(locale).add_Hm().format(lastSuccess.toLocal()),
        );
    }
  }
}
