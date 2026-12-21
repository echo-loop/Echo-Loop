import 'dart:async';
import 'dart:io';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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

final syncTopicProvider = Provider<SyncTopic>((ref) {
  return (PushTopic topic, bool enabled) async {
    const timeout = Duration(seconds: 15);
    await ref.read(thirdPartyStartupProvider.future).timeout(timeout);
    if (!ref.mounted) return;
    final messaging = FirebaseMessaging.instance;
    // 首次开启也会先退订另一组，需确保此时已有可用的注册令牌。
    if (!messaging.isAutoInitEnabled) {
      await messaging.setAutoInitEnabled(true).timeout(timeout);
      await messaging.getToken().timeout(timeout);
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
        AppLogger.log('Push', '推送分组同步失败：${error.runtimeType}');
      }
    }
    if (ref.mounted) state = (enabled: enabled, syncing: false, failed: failed);
  }

  Future<void> _apply(bool enabled) async {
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
  }
}
