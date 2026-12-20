/// 共享积分提醒弹窗的本地冷却时间。
library;

import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/app_logger.dart';

/// quota 提醒的最小展示间隔。
const aiQuotaReminderCooldown = Duration(days: 14);

/// 保存各用户额度提醒的最近展示时间。
class AiQuotaReminderStore {
  AiQuotaReminderStore(this._prefs);

  final SharedPreferences _prefs;

  static const String _legacyKey = 'ai_quota_limit_v1';
  static const String _reminderKey = 'ai_quota_reminder_v1';

  /// quota 提醒弹窗是否已过冷却期。
  bool shouldShowReminder(
    String userId, {
    DateTime? now,
    bool paidPause = false,
  }) {
    final lastShownAt = _lastReminderAt(paidPause ? 'pause:$userId' : userId);
    if (lastShownAt == null) return true;
    final current = (now ?? clock.now()).toUtc();
    if (paidPause) {
      final last = lastShownAt.toLocal();
      final today = current.toLocal();
      return last.year != today.year ||
          last.month != today.month ||
          last.day != today.day;
    }
    return current.difference(lastShownAt) >= aiQuotaReminderCooldown;
  }

  /// 记录用户已处理 quota 提醒；该时间会跨应用重启保留。
  Future<void> markReminderShown(
    String userId, {
    DateTime? now,
    bool paidPause = false,
  }) async {
    final reminders = _readReminders();
    reminders[paidPause ? 'pause:$userId' : userId] = {
      'lastReminderAt': (now ?? clock.now()).toUtc().toIso8601String(),
    };
    await _prefs.setString(_reminderKey, jsonEncode(reminders));
    // 迁移旧版混合额度与提醒记录的 key，丢弃其中跨启动的额度拒绝。
    await _prefs.remove(_legacyKey);
  }

  DateTime? _lastReminderAt(String userId) {
    final rawUser = _readReminders()[userId];
    if (rawUser is! Map) return null;
    return _parseDate(rawUser['lastReminderAt']);
  }

  /// 兼容读取旧 key 中的提醒时间，但忽略旧版持久化额度拒绝。
  Map<String, dynamic> _readReminders() {
    final raw = _prefs.getString(_reminderKey) ?? _prefs.getString(_legacyKey);
    if (raw == null || raw.isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return <String, dynamic>{
        for (final entry in decoded.entries)
          if (entry.value is Map &&
              (entry.value as Map)['lastReminderAt'] is String)
            entry.key.toString(): {
              'lastReminderAt': (entry.value as Map)['lastReminderAt'],
            },
      };
    } on FormatException catch (error) {
      AppLogger.log('AiQuotaLimit', '提醒记录解析失败，回退空: $error');
      return {};
    }
  }

  DateTime? _parseDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }
}
