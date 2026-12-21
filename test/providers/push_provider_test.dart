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
  }) {
    final app = ProviderContainer.test(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        pushMembershipProvider.overrideWith((ref) => ref.watch(membership)),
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
