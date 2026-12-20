import 'package:clock/clock.dart';
import 'package:echo_loop/features/account_usage/data/account_usage_api.dart';
import 'package:echo_loop/features/account_usage/domain/account_usage.dart';
import 'package:echo_loop/features/account_usage/providers/account_usage_provider.dart';
import 'package:echo_loop/features/account_usage/providers/ai_pace_provider.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Usage implements AccountUsageRemoteDataSource {
  int used = 0;
  @override
  Future<AccountUsage> getUsage() async => AccountUsage(
    plan: 'paid',
    periods: [
      CreditPeriodUsage(
        type: 'weekly',
        limit: 700,
        used: used,
        resetAt: DateTime(2027, 1, 7),
      ),
    ],
  );
}

void main() {
  test('忙碌时延后，重启仍去重，跨账号和次日独立判断', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final usage = _Usage();
    Future<bool> check(
      String user,
      int day,
      int used, {
      bool idle = true,
    }) async {
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          paidPaceUserProvider.overrideWithValue(user),
          accountUsageApiProvider.overrideWithValue(usage),
        ],
      );
      addTearDown(container.dispose);
      usage.used = used;
      var shown = false;
      await withClock(
        Clock.fixed(DateTime(2027, 1, day)),
        () => container.read(aiPaceProvider).check(() => shown = idle),
      );
      return shown;
    }

    expect(await check('a', 1, 0), isFalse);
    expect(await check('a', 1, 300, idle: false), isFalse);
    expect(await check('a', 1, 300), isTrue);
    expect(await check('a', 1, 320), isFalse);
    expect(await check('b', 1, 10), isFalse);
    expect(await check('b', 1, 310), isTrue);
    expect(await check('a', 2, 340), isFalse);
    expect(await check('a', 2, 640), isTrue);
  });
}
