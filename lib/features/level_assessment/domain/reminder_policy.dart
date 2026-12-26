/// 首页测评提醒的展示记录。
class ReminderRecord {
  const ReminderRecord({this.shownCount = 0, this.lastShownAt});

  final int shownCount;
  final DateTime? lastShownAt;
}

/// 提醒频率：选择“稍后”三天后再提醒，总共不超过三次。
abstract final class ReminderPolicy {
  static const maxShown = 3;
  static const interval = Duration(days: 3);

  static bool isDue(ReminderRecord record, DateTime now) {
    if (record.shownCount >= maxShown) return false;
    final lastShownAt = record.lastShownAt;
    if (lastShownAt == null) return true;
    // 时钟被调回过去时按绝对间隔计算，避免长期不再提醒。
    return now.difference(lastShownAt).abs() >= interval;
  }
}
