import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_api_availability/google_api_availability.dart';

import '../features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../features/subscription/providers/subscription_controller.dart';
import '../features/subscription/state/entitlement_state.dart';
import '../services/app_logger.dart';
import 'startup_bootstrap_provider.dart';

bool get supportsPush => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

enum PushTopic { free, paid, study, offers }

typedef PushState = ({bool enabled, bool syncing, bool failed});
typedef SyncTopic = Future<void> Function(PushTopic topic, bool enabled);

final pushMembershipProvider = Provider<EntitlementStatus>((ref) {
  return ref.watch(
    subscriptionControllerProvider.select((state) => state.status),
  );
});

/// 本进程内只检查一次。Android 依赖 Google Play 服务，缺失时不注册 FCM。
final fcmAvailableProvider = FutureProvider<bool>((ref) => checkFcmAvailable());

/// 检查 Google Play 服务。只有 success 才视为可用；需更新、被禁用或检查失败都按不可用处理。
Future<bool> checkFcmAvailable() async {
  if (kIsWeb || !Platform.isAndroid) return true;
  try {
    final availability = await GoogleApiAvailability.instance
        .checkGooglePlayServicesAvailability();
    final isAvailable = availability == GooglePlayServicesAvailability.success;
    AppLogger.log(
      'Push',
      isAvailable ? 'GMS 可用，允许注册 FCM' : 'GMS 不可用 status=$availability，不注册 FCM',
    );
    return isAvailable;
  } on PlatformException catch (error) {
    AppLogger.log('Push', 'GMS 检查失败 code=${error.code}，不注册 FCM');
    return false;
  } on MissingPluginException {
    AppLogger.log('Push', 'GMS 检查插件未注册，不注册 FCM');
    return false;
  }
}

/// 等待系统异步返回 APNs 令牌；令牌未到时 FCM 的取令牌和订阅调用会直接报错。
///
/// 超过 [timeout] 仍未取得则抛出 [TimeoutException]，由分组同步记为失败并允许重试。
Future<void> waitForApnsToken(
  Future<String?> Function() readToken, {
  required Duration timeout,
  Duration interval = const Duration(milliseconds: 200),
}) async {
  final stopwatch = Stopwatch()..start();
  while (await readToken() == null) {
    if (stopwatch.elapsed >= timeout) {
      throw TimeoutException('等待 APNs 令牌超时', timeout);
    }
    await Future<void>.delayed(interval);
  }
}

final syncTopicProvider = Provider<SyncTopic>((ref) {
  return (PushTopic topic, bool enabled) async {
    const timeout = Duration(seconds: 15);
    await ref.read(thirdPartyStartupProvider.future).timeout(timeout);
    if (!ref.mounted) return;
    final messaging = FirebaseMessaging.instance;
    // 首次开启也会先退订另一组，需确保此时已有可用的注册令牌。
    final isFirstRegistration = !messaging.isAutoInitEnabled;
    if (isFirstRegistration) {
      AppLogger.log('Push', 'FCM 首次注册，开启自动初始化');
      await messaging.setAutoInitEnabled(true).timeout(timeout);
    }
    if (Platform.isIOS) {
      await waitForApnsToken(messaging.getAPNSToken, timeout: timeout);
    }
    if (isFirstRegistration) {
      await messaging.getToken().timeout(timeout);
      AppLogger.log('Push', 'FCM 注册令牌已就绪');
    }
    if (enabled) {
      await messaging.subscribeToTopic(topic.name).timeout(timeout);
    } else {
      await messaging.unsubscribeFromTopic(topic.name).timeout(timeout);
    }
  };
});

final pushProvider = NotifierProvider<PushSubscription, PushState>(
  PushSubscription.new,
);

/// 在应用根节点持有监听，确保离开设置页后 Riverpod 也不会暂停分组同步。
ProviderSubscription<EntitlementStatus> startPushTracking(
  ProviderContainer container,
) {
  return container.listen(pushMembershipProvider, (_, _) {
    unawaited(container.read(pushProvider.notifier).restore());
  });
}

class PushSubscription extends Notifier<PushState> {
  static const _key = 'push.enabled';
  static const _legacyTopics = [PushTopic.study, PushTopic.offers];
  bool _needsSync = false;

  @override
  PushState build() {
    final prefs = ref.read(sharedPreferencesProvider);
    final desired = prefs.getBool(_key);
    return (enabled: desired == true, syncing: false, failed: desired == false);
  }

  Future<void> restore() async {
    final prefs = ref.read(sharedPreferencesProvider);
    if (prefs.containsKey(_key) ||
        _legacyTopics.any((topic) => prefs.containsKey('push.${topic.name}'))) {
      await _sync();
    }
  }

  Future<void> update(bool enabled) async {
    if (state.syncing) return;
    final previous = state;
    state = (enabled: enabled, syncing: true, failed: false);
    try {
      if (!await ref.read(sharedPreferencesProvider).setBool(_key, enabled)) {
        throw StateError('无法保存推送偏好');
      }
    } on Object catch (error) {
      AppLogger.log('Push', '保存推送偏好失败：${error.runtimeType}');
      if (ref.mounted) {
        state = (enabled: previous.enabled, syncing: false, failed: true);
      }
      return;
    }
    if (!ref.mounted) return;
    state = (enabled: enabled, syncing: false, failed: false);
    await _sync();
  }

  /// 只串行执行一轮分组切换。在途权益变化时按最新结果再同步一次。
  Future<void> _sync() async {
    _needsSync = true;
    if (state.syncing) return;
    final enabled = state.enabled;
    state = (enabled: enabled, syncing: true, failed: false);
    var failed = false;
    while (ref.mounted && _needsSync) {
      _needsSync = false;
      try {
        await _apply(enabled);
        failed = false;
      } on Object catch (error) {
        failed = true;
        AppLogger.log('Push', '推送分组同步失败：${_describeError(error)}');
      }
    }
    if (ref.mounted) state = (enabled: enabled, syncing: false, failed: failed);
  }

  Future<void> _apply(bool enabled) async {
    // 跳过不等于同步成功：保留本地偏好和待退订记录，GMS 恢复后的下次启动再补偿。
    if (!await ref.read(fcmAvailableProvider.future)) {
      AppLogger.log('Push', '跳过分组同步 enabled=$enabled reason=gms_unavailable');
      return;
    }
    if (!ref.mounted) return;
    final prefs = ref.read(sharedPreferencesProvider);
    final sync = ref.read(syncTopicProvider);
    // 旧版按内容授权，不能自动扩大为接收所有通知。
    for (final topic in _legacyTopics) {
      final key = 'push.${topic.name}';
      if (!prefs.containsKey(key)) continue;
      await sync(topic, false);
      if (!await prefs.remove(key)) throw StateError('无法清理旧推送偏好');
    }
    if (!ref.mounted || !prefs.containsKey(_key)) return;
    final target = enabled
        ? switch (ref.read(pushMembershipProvider)) {
            EntitlementStatus.free => PushTopic.free,
            EntitlementStatus.premium => PushTopic.paid,
            EntitlementStatus.unknown => null,
          }
        : null;
    // 包括冷启动权益未知和切换账号的过渡期，不能将未知权益视作免费。
    for (final topic in [PushTopic.free, PushTopic.paid]) {
      if (topic != target) await sync(topic, false);
    }
    if (!ref.mounted || _needsSync) return;
    if (target != null) await sync(target, true);
    if (!enabled && !await prefs.remove(_key)) throw StateError('无法清除退订记录');
    AppLogger.log('Push', '推送分组已同步 enabled=$enabled topic=${target?.name}');
  }
}

/// Firebase 错误码（如 SERVICE_NOT_AVAILABLE）是区分 GMS 与网络故障的关键线索，日志需保留。
String _describeError(Object error) => switch (error) {
  FirebaseException() => 'FirebaseException(${error.code})',
  _ => error.runtimeType.toString(),
};
