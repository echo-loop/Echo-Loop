import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:echo_loop/widgets/common/svg_action_icon.dart';

import '../../../l10n/app_localizations.dart';
import '../../../router/app_router.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/common/text_context_menu.dart';
import '../../../widgets/dialogs/stacked_choice_dialog.dart';
import '../../profile/widgets/profile_edit_section.dart';
import '../auth_display_provider.dart';
import '../providers/auth_providers.dart';
import '../../user_sync/providers/user_sync_providers.dart';

/// 将非 relay 账号标识压缩为适合设置页入口的短格式。
///
/// Apple private relay 使用明确的提供者文案展示，避免把域名改写成
/// `appleid.com` 造成误导；普通长邮箱仍保留短标识，详细邮箱在账号页展示。
String compactAccountListIdentifier(String value) {
  const maxLength = 24;
  final trimmed = value.trim();
  if (trimmed.length <= maxLength) return trimmed;

  final atIndex = trimmed.indexOf('@');
  if (atIndex <= 0) {
    return '${trimmed.substring(0, 8)}...${trimmed.substring(trimmed.length - 8)}';
  }

  final localPart = trimmed.substring(0, atIndex);
  final domain = trimmed.substring(atIndex + 1);
  final localPrefix = localPart.length <= 8
      ? localPart
      : localPart.substring(0, 8);
  final visibleDomain = domain.length <= 14
      ? domain
      : domain.substring(domain.length - 14);
  return '$localPrefix...@$visibleDomain';
}

class AccountScreen extends ConsumerStatefulWidget {
  const AccountScreen({super.key, this.onSignOut});

  final Future<void> Function()? onSignOut;

  @override
  ConsumerState<AccountScreen> createState() => _AccountScreenState();
}

class _AccountScreenState extends ConsumerState<AccountScreen> {
  bool _isSigningOut = false;

  /// 账号页只服务已登录用户；一旦 session 消失，下一帧立即回到设置页，
  /// 避免退出登录过程中短暂渲染 `/account` 的已登出占位卡片。
  void _redirectToSettingsIfSignedOut() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.go(AppRoutes.settings);
    });
  }

  /// 退出登录只清除凭证，本机数据保留。有未同步修改时先让用户选择同步后退出或直接退出；
  /// 没有时直接退出。
  Future<void> _signOut() async {
    if (_isSigningOut) return;

    setState(() => _isSigningOut = true);
    var syncFirst = false;
    try {
      final action = widget.onSignOut;
      if (action != null) {
        await action();
      } else {
        final service = ref.read(userSyncServiceProvider);
        final userId = service.activeUserId;
        final pending = await service.unsyncedCountBeforeSignOut();
        if (!mounted) return;
        if (pending > 0) {
          final l10n = AppLocalizations.of(context)!;
          final choice = await showStackedChoiceDialog<bool>(
            context: context,
            title: l10n.authSignOut,
            message: l10n.userSyncSignOutPendingMessage,
            choices: [
              StackedChoice(
                label: l10n.userSyncSyncAndSignOut,
                value: true,
                isPrimary: true,
              ),
              StackedChoice(label: l10n.userSyncSignOutDirectly, value: false),
            ],
            cancelLabel: l10n.cancel,
          );
          if (choice == null || !mounted) return;
          syncFirst = choice;
        }
        await service.signOut(
          syncFirst: syncFirst,
          expectedUserId: userId,
          signOut: ref.read(authControllerProvider).signOut,
        );
      }
      if (!mounted) return;
      context.go(AppRoutes.settings);
    } catch (_) {
      if (mounted) {
        final l10n = AppLocalizations.of(context)!;
        showAppToast(
          overlayState: Overlay.of(context, rootOverlay: true),
          message: syncFirst
              ? l10n.userSyncSignOutSyncFailed
              : l10n.userSyncFailed,
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSigningOut = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final sessionState = ref.watch(supabaseSessionProvider);
    final session = sessionState.value;

    if (session == null) {
      if (sessionState.hasValue) {
        _redirectToSettingsIfSignedOut();
      }
      return const Scaffold(body: SizedBox.shrink());
    }
    final user = session.user;
    final email = user.email?.trim();

    return Scaffold(
      appBar: AppBar(title: Text(l10n.account)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(AppSpacing.m),
          children: [
            const ProfileEditSection(),
            const SizedBox(height: AppSpacing.l),
            _SectionHeader(title: l10n.signInSection),
            _SignInMethodCard(
              email: email,
              provider: authDisplayProviderForSession(session),
            ),
            const SizedBox(height: AppSpacing.l),
            _SectionHeader(title: l10n.usageTitle),
            const _UsageEntryCard(),
            // 退出登录与账号信息分开放置，避免误触。
            const SizedBox(height: AppSpacing.xl),
            _SignOutCard(isSigningOut: _isSigningOut, onSignOut: _signOut),
          ],
        ),
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(AppSpacing.s, 0, 0, AppSpacing.s),
      child: Text(
        title,
        style: Theme.of(context).textTheme.labelLarge
            ?.copyWith(color: scheme.onSurfaceVariant),
      ),
    );
  }
}

/// 只读的登录方式信息：不可点击，因此不显示箭头与水波纹。
class _SignInMethodCard extends StatelessWidget {
  const _SignInMethodCard({required this.email, required this.provider});

  final String? email;
  final AuthDisplayProvider provider;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final emailText = email?.isNotEmpty == true
        ? email.toString()
        : l10n.authEmailUnavailable;
    final title = switch (provider) {
      AuthDisplayProvider.apple => l10n.authAppleAccount,
      AuthDisplayProvider.google => l10n.authGoogleAccount,
      AuthDisplayProvider.email || AuthDisplayProvider.unknown => l10n.account,
    };
    // 没有真实邮箱时（占位文案）不提供复制菜单，避免把提示语写入剪贴板。
    final accountEmail = email;
    final hasCopyableEmail = accountEmail != null && accountEmail.isNotEmpty;
    return Card(
      child: GestureDetector(
        // 桌面右键与移动端长按都在指针处弹出「复制」菜单，与其他文本的交互一致。
        onSecondaryTapDown: hasCopyableEmail
            ? (details) => _showCopyMenu(
                context,
                details.globalPosition,
                accountEmail,
              )
            : null,
        onLongPressStart: hasCopyableEmail
            ? (details) => _showCopyMenu(
                context,
                details.globalPosition,
                accountEmail,
              )
            : null,
        child: ListTile(
          leading: const SvgActionIcon(assetName: 'assets/icon/account-1.svg'),
          title: Text(title),
          subtitle: Text(emailText),
        ),
      ),
    );
  }

  /// 在指针处弹出「复制」菜单；复制成功后用统一 toast 提示。
  void _showCopyMenu(BuildContext context, Offset position, String value) {
    final l10n = AppLocalizations.of(context)!;
    TextContextMenu.show(
      context,
      position,
      value,
      onCopied: () => showAppToast(
        overlayState: Overlay.of(context, rootOverlay: true),
        message: l10n.copied,
        icon: Icons.check,
      ),
    );
  }
}

/// 用量入口只负责跳转，用量数据在子页进入时加载，账户页不发起额外请求。
class _UsageEntryCard extends StatelessWidget {
  const _UsageEntryCard();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Card(
      child: ListTile(
        leading: const _UsageGaugeIcon(),
        title: Text(l10n.usageEntryTitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(AppRoutes.accountUsage),
      ),
    );
  }
}

/// 用量入口的 gauge 图标。SVG 使用 currentColor，颜色与尺寸取自所在 ListTile 的 IconTheme，
/// 与同一列表中的 Material 图标保持一致。
class _UsageGaugeIcon extends StatelessWidget {
  const _UsageGaugeIcon();

  static const _asset = 'assets/icon/gauge.svg';

  @override
  Widget build(BuildContext context) {
    final iconTheme = IconTheme.of(context);
    final size = iconTheme.size ?? 24;
    return SvgPicture.asset(
      _asset,
      width: size,
      height: size,
      colorFilter: ColorFilter.mode(
        iconTheme.color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        BlendMode.srcIn,
      ),
    );
  }
}

/// 退出登录是唯一的危险操作，使用错误色并独立成卡片。
class _SignOutCard extends StatelessWidget {
  const _SignOutCard({required this.isSigningOut, required this.onSignOut});

  final bool isSigningOut;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final errorColor = Theme.of(context).colorScheme.error;
    return Card(
      child: ListTile(
        leading: isSigningOut
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Icons.logout, color: errorColor),
        title: Text(l10n.authSignOut, style: TextStyle(color: errorColor)),
        enabled: !isSigningOut,
        onTap: isSigningOut ? null : onSignOut,
      ),
    );
  }
}
