import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../analytics/models/event_names.dart';
import '../../../l10n/app_localizations.dart';
import '../../../router/app_router.dart';
import '../../../services/app_logger.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/dialogs/confirm_dialog.dart';
import '../../local_account/application/local_data_reset.dart';
import '../../local_account/domain/last_signed_in_account.dart';
import '../../local_account/providers/local_account_providers.dart';
import '../../local_account/widgets/local_data_reset_dialog.dart';
import '../../profile/widgets/user_avatar.dart';
import '../../user_region/user_region_providers.dart';
import '../auth_display_provider.dart';
import '../auth_form_utils.dart';
import '../oauth_browser.dart';
import '../providers/auth_providers.dart';
import '../third_party_sign_in_flow.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({
    super.key,
    this.onAppleSignIn,
    this.onGoogleSignIn,
    this.isAppleSignInSupportedOverride,
    this.isGoogleSignInSupportedOverride,
    this.resetData = resetLocalData,
  });

  final Future<void> Function()? onAppleSignIn;
  final Future<void> Function()? onGoogleSignIn;
  final bool? isAppleSignInSupportedOverride;
  final bool? isGoogleSignInSupportedOverride;
  final LocalDataResetter resetData;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  /// 连续点击 logo 进入隐藏密码登录入口所需次数（App Store / Google Play 审核用）。
  static const int _passwordEntryTapTarget = 5;

  /// 正在进行中的登录方式；同一时间只允许一个登录流程，其它入口禁用但不显示加载。
  AuthDisplayProvider? _activeMethod;

  /// 有上次登录账号时默认显示快捷登录；用户改用其它方式后显示全部登录方式。
  bool _showAllMethods = false;
  int _logoTapCount = 0;

  bool get _isBusy => _activeMethod != null;

  /// build 中已 watch，这里 read 以便事件回调里也能安全读取。
  ThirdPartySignInFlows? get _signInFlows =>
      ref.read(thirdPartySignInFlowsProvider).value;

  bool get _isAppleSignInSupported =>
      widget.isAppleSignInSupportedOverride ??
      _isFlowAvailable(_signInFlows?.apple);

  bool get _isGoogleSignInSupported =>
      widget.isGoogleSignInSupportedOverride ??
      _isFlowAvailable(_signInFlows?.google);

  /// 桌面端 Google 登录需经浏览器访问 Google，中国用户通常无法打开，因此不展示入口。
  /// 上次用 Google 登录的用户仍可通过「继续登录」使用。
  bool _shouldShowGoogleEntry({required bool isChinaUser}) {
    final isDesktop = switch (defaultTargetPlatform) {
      TargetPlatform.macOS || TargetPlatform.windows => true,
      _ => false,
    };
    return _isGoogleSignInSupported && !(isDesktop && isChinaUser);
  }

  /// 设备能力尚在检测时不展示入口，避免先出现再消失。
  bool _isFlowAvailable(ThirdPartySignInFlow? flow) =>
      flow != null && flow != ThirdPartySignInFlow.unavailable;

  /// 正在外部浏览器中授权，且系统不会告知页面被关闭，需由用户手动取消。
  bool get _canCancelBrowserSignIn {
    final flow = switch (_activeMethod) {
      AuthDisplayProvider.apple => _signInFlows?.apple,
      AuthDisplayProvider.google => _signInFlows?.google,
      _ => null,
    };
    return flow == ThirdPartySignInFlow.browser &&
        ref.read(oauthBrowserProvider).needsManualCancel;
  }

  String _authErrorMessage(BuildContext context, Object error) {
    final l10n = AppLocalizations.of(context)!;
    if (error is AuthException &&
        error.message == 'Supabase auth is not configured.') {
      return l10n.authUnavailable;
    }
    if (_isGooglePlayServicesOutdated(error)) {
      return l10n.authGoogleServicesOutdated;
    }
    if (_isGoogleSignInUnavailable(error)) {
      return l10n.authGoogleUnavailable;
    }
    return l10n.authUnknownError;
  }

  bool _isCanceledAppleSignIn(Object error) {
    return error is OAuthCanceledException ||
        (error is SignInWithAppleAuthorizationException &&
            error.code == AuthorizationErrorCode.canceled);
  }

  bool _isCanceledGoogleSignIn(Object error) {
    return error is OAuthCanceledException ||
        (error is GoogleSignInException &&
            error.code == GoogleSignInExceptionCode.canceled);
  }

  /// 识别 Google Play services 版本过低导致的 native Google 登录失败。
  ///
  /// 华为/出境易等环境可能能检测到 GMS 存在，但点击登录时才由
  /// Credential Manager 暴露 provider 依赖不可用错误；这里将该类错误
  /// 映射为明确的设备服务版本文案，而不是泛化成配置问题。
  bool _isGooglePlayServicesOutdated(Object error) {
    if (error is! GoogleSignInException) return false;

    final description = error.description?.toLowerCase() ?? '';
    return error.code == GoogleSignInExceptionCode.providerConfigurationError &&
        (description.contains('service_version_update_required') ||
            description.contains('out of date') ||
            description.contains('no provider dependencies found'));
  }

  bool _isGoogleSignInUnavailable(Object error) {
    if (error is AuthException) {
      return error.message == 'Google OAuth client is not configured.' ||
          error.message == 'Google identity token is missing.' ||
          error.message == 'Google access token is missing.';
    }
    if (error is GoogleSignInException) {
      return error.code ==
              GoogleSignInExceptionCode.providerConfigurationError ||
          error.code == GoogleSignInExceptionCode.clientConfigurationError ||
          error.code == GoogleSignInExceptionCode.uiUnavailable;
    }
    return false;
  }

  Future<void> _signInWithApple() async {
    if (_isBusy) return;

    _trackLoginMethod('apple');
    setState(() => _activeMethod = AuthDisplayProvider.apple);
    try {
      final action = widget.onAppleSignIn;
      if (action != null) {
        await action();
      } else {
        await ref.read(authControllerProvider).signInWithApple();
      }

      if (!mounted) return;
      _finishAuthAttempt(AuthAttemptResult.success);
    } catch (error) {
      if (!mounted) return;
      if (_isCanceledAppleSignIn(error)) {
        AppLogger.log('AuthApple', 'login canceled by user');
        _finishAuthAttempt(AuthAttemptResult.canceled);
        return;
      }
      AppLogger.log('AuthApple', 'login failed error=$error');
      _showAuthError(error);
      _finishAuthAttempt(AuthAttemptResult.failure);
    } finally {
      if (mounted) {
        setState(() => _activeMethod = null);
      }
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_isBusy) return;

    _trackLoginMethod('google');
    setState(() => _activeMethod = AuthDisplayProvider.google);
    try {
      final action = widget.onGoogleSignIn;
      if (action != null) {
        await action();
      } else {
        await ref.read(authControllerProvider).signInWithGoogle();
      }

      if (!mounted) return;
      _finishAuthAttempt(AuthAttemptResult.success);
    } catch (error) {
      if (!mounted) return;
      if (_isCanceledGoogleSignIn(error)) {
        AppLogger.log('AuthGoogle', 'login canceled by user');
        _finishAuthAttempt(AuthAttemptResult.failure);
        return;
      }
      AppLogger.log('AuthGoogle', 'login failed error=$error');
      _showAuthError(error);
      _finishAuthAttempt(AuthAttemptResult.failure);
    } finally {
      if (mounted) {
        setState(() => _activeMethod = null);
      }
    }
  }

  Future<void> _openPolicy(String path) async {
    await launchUrl(Uri.parse('https://www.echo-loop.top$path'));
  }

  void _showAuthError(Object error) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(_authErrorMessage(context, error))),
      );
  }

  /// 只有登录成功时结束认证流程；失败或取消时留在主登录页，方便改选其它方式。
  ///
  /// 独立深链进入登录页时没有可回退页面，继续使用“我的”页作为兜底。
  void _finishAuthAttempt(AuthAttemptResult result) {
    if (result != AuthAttemptResult.success) {
      return;
    }
    if (context.canPop()) {
      context.pop(result);
      return;
    }
    context.go(AppRoutes.settings);
  }

  /// 连续点击品牌 logo 满 [_passwordEntryTapTarget] 次后进入隐藏的密码登录页。
  ///
  /// 该入口仅供 App Store / Google Play 审核员使用，普通用户不可见。
  Future<void> _handleLogoTap() async {
    _logoTapCount += 1;
    if (_logoTapCount < _passwordEntryTapTarget) return;
    _logoTapCount = 0;
    _trackLoginMethod('password');
    final result = await context.push<AuthAttemptResult>(
      AppRoutes.passwordSignIn,
    );
    if (!mounted || result == null) return;
    _finishAuthAttempt(result);
  }

  Future<void> _openEmailSignIn({String? initialEmail}) async {
    _trackLoginMethod('email');
    final result = await context.push<AuthAttemptResult>(
      AppRoutes.emailSignIn,
      extra: initialEmail,
    );
    if (!mounted || result == null) return;
    _finishAuthAttempt(result);
  }

  /// 用上次的登录方式继续登录同一账号；当前设备不支持该方式时展开全部登录方式。
  /// 第三方登录可能选到另一个账号，登录后由账号切换确认兜底。
  Future<void> _continueWithLastAccount(LastSignedInAccount account) async {
    AppLogger.log(
      'AuthQuickLogin',
      '继续登录上次账号 event=quick_login method=${account.method.name}',
    );
    final email = account.email;
    switch (account.method) {
      case AuthDisplayProvider.apple when _isAppleSignInSupported:
        await _signInWithApple();
      case AuthDisplayProvider.google when _isGoogleSignInSupported:
        await _signInWithGoogle();
      case AuthDisplayProvider.email when email != null && email.isNotEmpty:
        await _openEmailSignIn(initialEmail: email);
      default:
        setState(() => _showAllMethods = true);
    }
  }

  /// 确认后立即清空本机数据，再以全新用户的状态进入登录页；清空失败时留在快捷登录。
  Future<void> _useAnotherAccount() async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showConfirmDialog(
      context: context,
      title: l10n.authSwitchAccountTitle,
      message: l10n.authSwitchAccountMessage,
      isDestructive: true,
      confirmLabel: l10n.authSwitchAccountConfirm,
      cancelLabel: l10n.cancel,
    );
    if (confirmed != true || !mounted) return;
    AppLogger.log(
      'LocalAccount',
      '用户确认清空本机数据并使用其它账号登录 event=account_switch_confirmed',
    );
    final overlay = Overlay.of(context, rootOverlay: true);
    final localAccount = ref.read(localAccountProvider.notifier);
    try {
      await resetLocalDataWithProgress(context, widget.resetData);
      await localAccount.clearOwner();
    } catch (error, stackTrace) {
      AppLogger.log(
        'LocalAccount',
        '登录前清空本机数据失败 event=reset_failed errorType=${error.runtimeType} error=$error\n$stackTrace',
      );
      showAppToast(
        overlayState: overlay,
        message: l10n.authEraseLocalDataFailed,
      );
      return;
    }
    if (!mounted) return;
    // 登录页可能从学习页、合集页等打开，重建导航栈以移除仍显示旧数据的页面。
    context.go(AppRoutes.login);
  }

  /// 仅记录用户选择的认证入口，不采集认证结果或表单操作。
  void _trackLoginMethod(String method) {
    ref.read(analyticsServiceProvider).track(Events.loginMethodSelected, {
      EventParams.method: method,
    });
  }

  void _goBack(BuildContext context) {
    if (context.canPop()) {
      context.pop();
      return;
    }
    context.go(AppRoutes.settings);
  }

  @override
  Widget build(BuildContext context) {
    // 设备能力检测完成后重建，展示可用的登录入口。
    ref.watch(thirdPartySignInFlowsProvider);
    final isChinaUser = ref.watch(isChinaUserProvider);
    final l10n = AppLocalizations.of(context)!;
    final colorScheme = Theme.of(context).colorScheme;
    final lastAccount = ref.watch(
      localAccountProvider.select((state) => state.owner),
    );
    if (lastAccount != null && !_showAllMethods) {
      return AuthScaffold(
        title: l10n.authWelcomeBackTitle,
        subtitle: l10n.authWelcomeBackSubtitle,
        showPolicyNotice: true,
        onTermsTap: () => _openPolicy('/terms'),
        onPrivacyTap: () => _openPolicy('/privacy'),
        onBack: () => _goBack(context),
        onLogoTap: _handleLogoTap,
        child: _LastAccountSignIn(
          account: lastAccount,
          isBusy: _isBusy,
          onContinue: () => _continueWithLastAccount(lastAccount),
          onUseAnotherAccount: _useAnotherAccount,
          onCancelBrowserSignIn: _canCancelBrowserSignIn
              ? ref.read(oauthBrowserProvider).cancel
              : null,
        ),
      );
    }

    return AuthScaffold(
      title: l10n.authSignInTitle,
      showPolicyNotice: true,
      onTermsTap: () => _openPolicy('/terms'),
      onPrivacyTap: () => _openPolicy('/privacy'),
      onBack: () => _goBack(context),
      onLogoTap: _handleLogoTap,
      topGap: 44,
      headerGap: 56,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isAppleSignInSupported) ...[
            _AuthMethodButton(
              icon: _activeMethod == AuthDisplayProvider.apple
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onSurface,
                      ),
                    )
                  : Icon(Icons.apple, size: 22, color: colorScheme.onSurface),
              label: l10n.authContinueWithApple,
              onPressed: _isBusy ? null : _signInWithApple,
            ),
            const SizedBox(height: AppSpacing.m),
          ],
          if (_shouldShowGoogleEntry(isChinaUser: isChinaUser)) ...[
            _AuthMethodButton(
              icon: _activeMethod == AuthDisplayProvider.google
                  ? SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: colorScheme.onSurface,
                      ),
                    )
                  : FaIcon(
                      FontAwesomeIcons.google,
                      size: 22,
                      color: colorScheme.onSurface,
                    ),
              label: l10n.authContinueWithGoogle,
              onPressed: _isBusy ? null : _signInWithGoogle,
            ),
            const SizedBox(height: AppSpacing.m),
          ],
          _AuthMethodButton(
            icon: Icon(
              Icons.mail_outline_rounded,
              size: 22,
              color: colorScheme.onSurface,
            ),
            label: l10n.authContinueWithEmail,
            onPressed: _isBusy ? null : _openEmailSignIn,
          ),
          if (_canCancelBrowserSignIn)
            _BrowserSignInPending(
              onCancel: ref.read(oauthBrowserProvider).cancel,
            ),
        ],
      ),
    );
  }
}

/// 快捷登录：展示上次登录的账号，继续登录或改用其它账号。
class _LastAccountSignIn extends StatelessWidget {
  const _LastAccountSignIn({
    required this.account,
    required this.isBusy,
    required this.onContinue,
    required this.onUseAnotherAccount,
    required this.onCancelBrowserSignIn,
  });

  final LastSignedInAccount account;
  final bool isBusy;
  final VoidCallback onContinue;
  final VoidCallback onUseAnotherAccount;

  /// 非空时表示正在等待外部浏览器授权，可由用户取消。
  final VoidCallback? onCancelBrowserSignIn;

  String _accountLabel(AppLocalizations l10n) {
    final email = account.email;
    if (email != null && email.isNotEmpty) return maskAccountEmail(email);
    return switch (account.method) {
      AuthDisplayProvider.apple => l10n.authAppleAccount,
      AuthDisplayProvider.google => l10n.authGoogleAccount,
      _ => l10n.account,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: isBusy ? null : onContinue,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.s,
                vertical: AppSpacing.m,
              ),
              child: Row(
                children: [
                  UserAvatar(size: 56, avatarUrl: account.avatarUrl),
                  const SizedBox(width: AppSpacing.m),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _accountLabel(l10n),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          l10n.authLastSignedInAccount,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, color: colorScheme.onSurfaceVariant),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.l),
        FilledButton(
          onPressed: isBusy ? null : onContinue,
          style: FilledButton.styleFrom(
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
          ),
          child: isBusy
              ? SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: colorScheme.onPrimary,
                  ),
                )
              : Text(
                  l10n.authContinueSignIn,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: colorScheme.onPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
        ),
        const SizedBox(height: AppSpacing.s),
        TextButton(
          onPressed: isBusy ? null : onUseAnotherAccount,
          child: Text(l10n.authUseAnotherAccount),
        ),
        if (onCancelBrowserSignIn case final onCancel?)
          _BrowserSignInPending(onCancel: onCancel),
      ],
    );
  }
}

/// 等待外部浏览器授权时的提示与取消入口。
class _BrowserSignInPending extends StatelessWidget {
  const _BrowserSignInPending({required this.onCancel});

  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.m),
      child: Column(
        children: [
          Text(
            l10n.authBrowserSignInPending,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          TextButton(onPressed: onCancel, child: Text(l10n.cancel)),
        ],
      ),
    );
  }
}

class _AuthMethodButton extends StatelessWidget {
  const _AuthMethodButton({
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final Widget icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        alignment: Alignment.center,
        foregroundColor: colorScheme.onSurface,
        side: BorderSide(color: colorScheme.outlineVariant),
        backgroundColor: colorScheme.surface.withValues(alpha: 0.88),
        minimumSize: const Size.fromHeight(58),
        padding: const EdgeInsets.symmetric(horizontal: 20),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          const Positioned.fill(child: SizedBox()),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(width: 24, child: Center(child: icon)),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              label,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: 0,
              ),
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
