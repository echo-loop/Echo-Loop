import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/app_logger.dart';
import '../../../utils/provider_override_error.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../../subscription/providers/subscription_controller.dart';
import '../domain/user_sync_settings.dart';

/// 多端同步设置在 SharedPreferences 中的键。清空本机数据时一并删除。
const userSyncSettingsPreferenceKey = 'user_sync_settings';

const _logTag = 'UserSyncSettings';

/// 本机多端同步设置：总开关与同步内容。唯一修改入口是本 Notifier。
class UserSyncSettingsNotifier extends Notifier<UserSyncSettings> {
  @override
  UserSyncSettings build() {
    final String? stored;
    try {
      stored = ref
          .read(sharedPreferencesProvider)
          .getString(userSyncSettingsPreferenceKey);
    } catch (error) {
      // 独立容器（测试）未注入 SharedPreferences 时使用默认设置。
      if (!isProviderNotOverriddenError(error)) rethrow;
      return const UserSyncSettings();
    }
    if (stored == null) return const UserSyncSettings();
    try {
      return UserSyncSettings.decode(stored);
    } on FormatException catch (error) {
      AppLogger.log(
        _logTag,
        '同步设置无法解析，使用默认值 event=settings_invalid detail=${error.message}',
      );
      return const UserSyncSettings();
    }
  }

  Future<void> setEnabled(bool isEnabled) =>
      _save(state.copyWith(isEnabled: isEnabled));

  Future<void> setCategory(UserSyncCategory category, bool isIncluded) => _save(
    state.copyWith(
      categories: isIncluded
          ? {...state.categories, category}
          : ({...state.categories}..remove(category)),
    ),
  );

  Future<void> _save(UserSyncSettings next) async {
    if (next == state) return;
    final previous = state;
    state = next;
    AppLogger.log(
      _logTag,
      '同步设置已变化 event=settings_changed enabled=${next.isEnabled} '
      'categories=${(next.categories.map((c) => c.name).toList()..sort()).join(',')} '
      'previousEnabled=${previous.isEnabled}',
    );
    await ref
        .read(sharedPreferencesProvider)
        .setString(userSyncSettingsPreferenceKey, next.encode());
  }
}

final userSyncSettingsProvider =
    NotifierProvider<UserSyncSettingsNotifier, UserSyncSettings>(
      UserSyncSettingsNotifier.new,
    );

/// 多端同步功能是否对本机开放（远程开关）；关闭时隐藏设置入口且不同步。
final userSyncFeatureAvailableProvider = Provider<bool>((ref) {
  return ref.watch(remoteFeatureEnabledProvider(RemoteFeature.userSync));
});

/// 当前账号是否拥有多端同步所需的会员权益。权益未知（冷启动对账中）按无权益处理，
/// 确认后再开始同步，避免免费用户短暂同步。
final userSyncEntitledProvider = Provider<bool>((ref) {
  return ref.watch(
    subscriptionControllerProvider.select((state) => state.isActive),
  );
});

/// 同步是否实际运行：功能开放、用户开启且拥有会员权益。
///
/// 按顺序短路读取：总开关关闭时不读取权益，避免未开启同步的场景创建订阅控制器。
final userSyncRunEnabledProvider = Provider<bool>((ref) {
  if (!ref.watch(userSyncFeatureAvailableProvider)) return false;
  if (!ref.watch(userSyncSettingsProvider.select((s) => s.isEnabled))) {
    return false;
  }
  return ref.watch(userSyncEntitledProvider);
});
