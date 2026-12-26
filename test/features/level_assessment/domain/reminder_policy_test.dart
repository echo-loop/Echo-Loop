import 'package:echo_loop/features/level_assessment/domain/reminder_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 25);

  test('从未提醒过时可以提醒，之后间隔三天，最多三次', () {
    bool isDue(int count, Duration elapsed) => ReminderPolicy.isDue(
      ReminderRecord(shownCount: count, lastShownAt: now.subtract(elapsed)),
      now,
    );
    expect(ReminderPolicy.isDue(const ReminderRecord(), now), isTrue);
    expect(isDue(1, const Duration(days: 2, hours: 23)), isFalse);
    expect(isDue(1, const Duration(days: 3)), isTrue);
    expect(isDue(2, const Duration(days: 3)), isTrue);
    expect(isDue(3, const Duration(days: 30)), isFalse);
  });

  test('上次提醒时间远在未来时，不会长期停止提醒', () {
    final record = ReminderRecord(
      shownCount: 1,
      lastShownAt: now.add(const Duration(days: 365)),
    );
    expect(ReminderPolicy.isDue(record, now), isTrue);
  });
}
