import 'dart:async';

import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/features/subscription/state/entitlement_state.dart';
import 'package:echo_loop/providers/push_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  final membership = StateProvider<EntitlementStatus>(
    (ref) => EntitlementStatus.free,
  );
  final calls = <(PushTopic, bool)>[];
  final subscribed = <PushTopic>{};
  var offline = false;
  Completer<void>? blocked;

  ProviderContainer start({
    EntitlementStatus initial = EntitlementStatus.free,
    bool isFcmAvailable = true,
  }) {
    final app = ProviderContainer.test(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        pushMembershipProvider.overrideWith((ref) => ref.watch(membership)),
        fcmAvailableProvider.overrideWith((ref) async => isFcmAvailable),
        syncTopicProvider.overrideWithValue((topic, enabled) async {
          calls.add((topic, enabled));
          if (offline) throw TimeoutException('离线');
          if (enabled) {
            await blocked?.future;
            subscribed.add(topic);
          } else {
            subscribed.remove(topic);
          }
        }),
      ],
    );
    app.read(membership.notifier).state = initial;
    final tracking = startPushTracking(app);
    addTearDown(tracking.close);
    return app;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    calls.clear();
    subscribed.clear();
    offline = false;
    blocked = null;
  });

  test('默认关闭，权益变化不会自动开启推送', () async {
    final app = start();
    await app.read(pushProvider.notifier).restore();
    app.read(membership.notifier).state = EntitlementStatus.premium;
    await Future<void>.delayed(Duration.zero);
    expect(calls, isEmpty);
  });

  test('权益未知不进入免费组，确认后只订阅匹配的组，降级先退后订', () async {
    final app = start();
    final status = app.read(membership.notifier);
    status.state = EntitlementStatus.unknown;
    await app.pump();
    await app.read(pushProvider.notifier).update(true);
    expect(subscribed, isEmpty);
    status.state = EntitlementStatus.premium;
    await Future<void>.delayed(Duration.zero);
    expect(subscribed, {PushTopic.paid});
    calls.clear();
    status.state = EntitlementStatus.free;
    await Future<void>.delayed(Duration.zero);
    expect(calls, [(PushTopic.paid, false), (PushTopic.free, true)]);
    expect(subscribed, {PushTopic.free});
  });

  test('免费订阅在途升级，最终只保留付费组', () async {
    final app = start();
    blocked = Completer<void>();
    final pending = app.read(pushProvider.notifier).update(true);
    await Future<void>.delayed(Duration.zero);
    expect(calls.last, (PushTopic.free, true));
    app.read(membership.notifier).state = EntitlementStatus.premium;
    await Future<void>.delayed(Duration.zero);
    blocked!.complete();
    await pending;
    expect(subscribed, {PushTopic.paid});
  });

  test('离线退订失败会在重启补偿，成功后不再重复', () async {
    final app = start();
    await app.read(pushProvider.notifier).update(true);
    offline = true;
    await app.read(pushProvider.notifier).update(false);
    expect(app.read(pushProvider).failed, isTrue);
    offline = false;
    await start().read(pushProvider.notifier).restore();
    expect(subscribed, isEmpty);
    calls.clear();
    await start().read(pushProvider.notifier).restore();
    expect(calls, isEmpty);
  });

  test('切换组时退订失败不会加入另一组，重启恢复最新权益', () async {
    final app = start();
    await app.read(pushProvider.notifier).update(true);
    offline = true;
    app.read(membership.notifier).state = EntitlementStatus.premium;
    await Future<void>.delayed(Duration.zero);
    expect(app.read(pushProvider).failed, isTrue);
    expect(subscribed, {PushTopic.free});
    final restarted = start(initial: EntitlementStatus.premium);
    offline = false;
    await restarted.read(pushProvider.notifier).restore();
    expect(subscribed, {PushTopic.paid});
  });

  test('GMS 不可用时不同步且保留待退订记录，恢复后完成退订', () async {
    await prefs.setBool('push.enabled', false);
    await prefs.setBool('push.study', true);
    subscribed.addAll([PushTopic.free, PushTopic.study]);

    await start(isFcmAvailable: false).read(pushProvider.notifier).restore();
    expect(calls, isEmpty);
    expect(prefs.getBool('push.enabled'), isFalse);
    expect(prefs.containsKey('push.study'), isTrue);

    await start().read(pushProvider.notifier).restore();
    expect(subscribed, isEmpty);
    expect(prefs.containsKey('push.enabled'), isFalse);
    expect(prefs.containsKey('push.study'), isFalse);
  });

  test('APNs 令牌稍后到达时等待，始终未到达则超时失败', () async {
    var reads = 0;
    await waitForApnsToken(
      () async => ++reads < 3 ? null : 'token',
      timeout: const Duration(seconds: 1),
      interval: Duration.zero,
    );
    expect(reads, 3);

    await expectLater(
      waitForApnsToken(
        () async => null,
        timeout: Duration.zero,
        interval: Duration.zero,
      ),
      throwsA(isA<TimeoutException>()),
    );
  });

  test('旧版单类授权不扩大为统一授权', () async {
    await prefs.setBool('push.study', true);
    subscribed.add(PushTopic.study);
    final app = start();
    await app.read(pushProvider.notifier).restore();
    expect(subscribed, isEmpty);
    expect(app.read(pushProvider).enabled, isFalse);
    expect(prefs.containsKey('push.study'), isFalse);
  });
}
