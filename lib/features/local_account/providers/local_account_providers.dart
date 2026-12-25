import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../services/app_logger.dart';
import '../../../utils/provider_override_error.dart';
import '../../auth/auth_display_provider.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../data/last_account_store.dart';
import '../domain/last_signed_in_account.dart';

const _logTag = 'LocalAccount';

/// 本机数据归属与账号切换状态。
class LocalAccountState {
  const LocalAccountState({this.owner, this.switchCandidateUserId});

  /// 上次登录的账号，即本机数据的归属账号；全新安装或清空本机数据后为 null。
  final LastSignedInAccount? owner;

  /// 已登录但不是 [owner] 的账号：本机数据清空前不为它启动同步，等待用户确认。
  final String? switchCandidateUserId;

  LocalAccountState copyWith({
    LastSignedInAccount? owner,
    String? switchCandidateUserId,
    bool clearSwitchCandidate = false,
  }) => LocalAccountState(
    owner: owner ?? this.owner,
    switchCandidateUserId: clearSwitchCandidate
        ? null
        : switchCandidateUserId ?? this.switchCandidateUserId,
  );
}

/// 本机数据归属账号的唯一修改入口。
///
/// 登录态变化时由 [resolveSession] 判定该账号能否使用本机数据（并启动同步）：
/// 全新安装、已清空本机数据或同一账号直接使用；其它账号先进入待确认状态，由界面确认清空本机数据后
/// 调用 [completeSwitch]，取消时退出该账号并调用 [dismissSwitch]。
class LocalAccountController extends Notifier<LocalAccountState> {
  LastAccountStore? _store;

  @override
  LocalAccountState build() {
    try {
      _store = LastAccountStore(ref.read(sharedPreferencesProvider));
    } catch (error) {
      // 独立容器（测试）未注入 SharedPreferences 时不持久化。
      if (!isProviderNotOverriddenError(error)) rethrow;
      _store = null;
    }
    return LocalAccountState(owner: _store?.read());
  }

  /// 返回可以使用本机数据的登录账号；未登录或账号待切换时返回 null。
  String? resolveSession(Session? session) {
    if (session == null) {
      if (state.switchCandidateUserId != null) {
        state = state.copyWith(clearSwitchCandidate: true);
      }
      return null;
    }
    final userId = session.user.id;
    final owner = state.owner;
    if (owner == null || owner.userId == userId) {
      if (owner == null) {
        AppLogger.log(_logTag, '本机数据归属当前账号 event=owner_adopted');
      }
      _remember(session);
      if (state.switchCandidateUserId != null) {
        state = state.copyWith(clearSwitchCandidate: true);
      }
      return userId;
    }
    if (state.switchCandidateUserId != userId) {
      AppLogger.log(
        _logTag,
        '登录账号与本机数据归属账号不同，暂停同步等待确认 event=account_switch_detected',
      );
      state = state.copyWith(switchCandidateUserId: userId);
    }
    return null;
  }

  /// 登录前已清空本机数据：不再有归属账号，下一个登录的账号按全新安装处理。
  Future<void> clearOwner() async {
    state = const LocalAccountState();
    await _store?.clear();
    AppLogger.log(_logTag, '本机数据已无归属账号 event=owner_cleared');
  }

  /// 本机数据已清空，新账号成为归属账号。
  void completeSwitch(Session session) {
    if (session.user.id != state.switchCandidateUserId) {
      throw StateError('切换完成时登录账号已变化');
    }
    _remember(session);
    state = state.copyWith(clearSwitchCandidate: true);
    AppLogger.log(_logTag, '账号切换完成 event=account_switch_completed');
  }

  /// 用户取消切换（新账号随之退出），本机数据仍归原账号。
  void dismissSwitch() {
    AppLogger.log(_logTag, '取消账号切换 event=account_switch_dismissed');
    state = state.copyWith(clearSwitchCandidate: true);
  }

  /// 记录归属账号的最新头像；其它账号（例如等待确认切换的账号）的头像忽略。
  void rememberAvatar({required String userId, required String? avatarUrl}) {
    final owner = state.owner;
    if (owner == null || owner.userId != userId) return;
    _saveOwner(owner.withAvatarUrl(avatarUrl));
  }

  void _remember(Session session) {
    final owner = state.owner;
    _saveOwner(
      LastSignedInAccount(
        userId: session.user.id,
        email: session.user.email,
        method: authDisplayProviderForSession(session),
        // 登录态不含头像，同一账号沿用已记录的头像。
        avatarUrl: owner?.userId == session.user.id ? owner?.avatarUrl : null,
      ),
    );
  }

  void _saveOwner(LastSignedInAccount account) {
    if (account == state.owner) return;
    state = state.copyWith(owner: account);
    final store = _store;
    if (store == null) return;
    store
        .write(account)
        .then(
          (_) {},
          onError: (Object error) {
            AppLogger.log(
              _logTag,
              '保存上次登录账号失败 event=last_account_save_failed errorType=${error.runtimeType}',
            );
          },
        );
  }
}

final localAccountProvider =
    NotifierProvider<LocalAccountController, LocalAccountState>(
      LocalAccountController.new,
    );
