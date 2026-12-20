import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/services/ai_quota_reminder_store.dart';

void main() {
  late SharedPreferences prefs;
  late AiQuotaReminderStore store;

  const userId = 'user-1';
  final now = DateTime.utc(2026, 7, 13, 6);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    store = AiQuotaReminderStore(prefs);
  });

  test('付费停用自动提示按本地日期去重，独立于免费版冷却', () async {
    final evening = DateTime(2026, 12, 20, 23, 59);
    await store.markReminderShown(userId, now: evening);
    expect(
      store.shouldShowReminder(userId, now: evening, paidPause: true),
      isTrue,
    );
    await store.markReminderShown(userId, now: evening, paidPause: true);
    expect(
      store.shouldShowReminder(userId, now: evening, paidPause: true),
      isFalse,
    );
    expect(
      store.shouldShowReminder(
        userId,
        now: DateTime(2026, 12, 21),
        paidPause: true,
      ),
      isTrue,
    );
  });

  test('付费额度 429 与普通限流可区分', () {
    expect(
      AiQuotaRejection.isQuotaResponse(429, {'code': 'rate_limited'}),
      isFalse,
    );
    expect(
      AiQuotaRejection.isQuotaResponse(429, {'code': 'quota_exceeded'}),
      isTrue,
    );
  });

  test('quota 提醒两周内不重复展示，超过两周后允许展示', () async {
    await store.markReminderShown(userId, now: now);

    expect(
      store.shouldShowReminder(
        userId,
        now: now.add(const Duration(days: 13, hours: 23)),
      ),
      isFalse,
    );
    expect(
      store.shouldShowReminder(userId, now: now.add(const Duration(days: 14))),
      isTrue,
    );
  });

  test('额度提醒按用户节流', () async {
    await store.markReminderShown(userId, now: now);
    expect(store.shouldShowReminder(userId, now: now), isFalse);
    expect(store.shouldShowReminder('other-user', now: now), isTrue);
  });
}
