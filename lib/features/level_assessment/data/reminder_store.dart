import 'package:shared_preferences/shared_preferences.dart';

import '../domain/reminder_policy.dart';

/// 提醒记录只属于本设备，不随账号同步。
class ReminderStore {
  const ReminderStore(this._preferences);

  static const _countKey = 'level_assessment_reminder_count';
  static const _lastShownKey = 'level_assessment_reminder_last_shown';

  final SharedPreferences _preferences;

  ReminderRecord read() {
    final lastShown = _preferences.getInt(_lastShownKey);
    return ReminderRecord(
      shownCount: _preferences.getInt(_countKey) ?? 0,
      lastShownAt: lastShown == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastShown),
    );
  }

  Future<void> recordShown(DateTime now) async {
    await _preferences.setInt(_countKey, read().shownCount + 1);
    await _preferences.setInt(_lastShownKey, now.millisecondsSinceEpoch);
  }

  Future<void> clear() async {
    await _preferences.remove(_countKey);
    await _preferences.remove(_lastShownKey);
  }
}
