import 'package:echo_loop/features/account_usage/domain/account_usage.dart';
import 'package:echo_loop/features/account_usage/domain/ai_pace.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 2, 21);
  final reset = DateTime.utc(2026, 3);
  AccountUsage usage(
    int used, {
    String plan = 'plus',
    int? limit = 2800,
    DateTime? end,
  }) => AccountUsage.fromJson({
    'plan': plan,
    'periods': [
      {
        'type': 'monthly',
        'used': used,
        'limit': limit,
        'resetAt': (end ?? reset).toIso8601String(),
      },
    ],
  });
  test('二月按实际天数，首次记录、回退和换周期不触发', () {
    final baseline = <String, int>{};
    bool check(AccountUsage sample) => needsPaceReminder(sample, now, baseline);
    expect(check(usage(900)), isFalse);
    expect(check(usage(1199)), isFalse);
    expect(check(usage(1200)), isTrue);
    expect(check(usage(10)), isFalse);
    expect(check(usage(900, end: DateTime.utc(2026, 4))), isFalse);
  });
  test('免费、无限、过期或已停用时不提前提醒', () {
    final baseline = <String, int>{};
    needsPaceReminder(usage(0), now, baseline);
    for (final sample in [
      usage(350, plan: 'free'),
      usage(350, limit: null),
      usage(350, end: now),
      usage(2800),
    ]) {
      expect(needsPaceReminder(sample, now, baseline), isFalse);
    }
  });
}
