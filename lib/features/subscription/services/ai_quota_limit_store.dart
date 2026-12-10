/// AI 后端额度的进程内拒绝状态与提醒弹窗节流。
///
/// 后端仍是额度裁决的唯一真相。后端拒绝后，本地仅在当前应用进程内缓存拒绝，
/// 避免重复请求；冷启动会自然清空。提醒弹窗时间单独持久化。
library;

import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/app_logger.dart';
import '../models/ai_quota_rejection.dart';
import '../models/premium_feature.dart';

/// quota 提醒的最小展示间隔。
const aiQuotaReminderCooldown = Duration(days: 14);

/// AI quota 本地状态。
class AiQuotaLimitStore {
  AiQuotaLimitStore(this._prefs);

  final SharedPreferences _prefs;

  static const String _legacyKey = 'ai_quota_limit_v1';
  static const String _reminderKey = 'ai_quota_reminder_v1';

  /// 当前进程内后端拒绝，按用户和功能隔离。
  final Map<String, Map<PremiumFeature, AiQuotaRejection>> _sessionRejections =
      {};

  /// 当前仍有效的 reset 时间；拒绝仍阻断但 reset 已过时，返回 null。
  DateTime? activeResetAt(
    String userId,
    PremiumFeature feature, {
    DateTime? now,
  }) {
    final resetAt = activeRejection(userId, feature, now: now)?.resetAt;
    if (resetAt == null) return null;
    final current = now ?? clock.now();
    return resetAt.isAfter(current.toUtc()) ? resetAt : null;
  }

  /// 当前进程内仍有效的后端拒绝。
  ///
  /// 重置时间经过后仍保留拒绝状态至冷启动，但不再向 UI 提供过期日期。
  AiQuotaRejection? activeRejection(
    String userId,
    PremiumFeature feature, {
    DateTime? now,
  }) {
    final rejection = _sessionRejections[userId]?[feature];
    if (rejection == null) return null;
    final resetAt = rejection.resetAt;
    final current = now ?? clock.now();
    if (resetAt != null && !resetAt.isAfter(current.toUtc())) {
      return AiQuotaRejection(reason: rejection.reason, plan: rejection.plan);
    }
    return rejection;
  }

  /// 当前进程内是否已收到该用户和功能的后端拒绝。
  bool isBlocked(String userId, PremiumFeature feature, {DateTime? now}) {
    return activeRejection(userId, feature, now: now) != null;
  }

  /// 记录后端拒绝；resetAt 可为空，记录只存活到应用冷启动。
  Future<void> recordRejection(
    String userId,
    PremiumFeature feature,
    AiQuotaRejection rejection,
  ) async {
    _sessionRejections.putIfAbsent(userId, () => {})[feature] = rejection;
  }

  /// 兼容携带 resetAt 的后端 quota 响应。
  Future<void> recordResetAt(
    String userId,
    PremiumFeature feature,
    DateTime resetAt, {
    AiQuotaRejectionReason reason = AiQuotaRejectionReason.exhausted,
    String? plan,
  }) {
    return recordRejection(
      userId,
      feature,
      AiQuotaRejection(reason: reason, resetAt: resetAt, plan: plan),
    );
  }

  /// 清除某功能的当前进程拒绝。
  Future<void> clearReset(String userId, PremiumFeature feature) async {
    final userRejections = _sessionRejections[userId];
    userRejections?.remove(feature);
    if (userRejections?.isEmpty == true) _sessionRejections.remove(userId);
  }

  /// 清除当前用户的所有进程内拒绝。
  Future<void> clearAllResets(String userId) async {
    _sessionRejections.remove(userId);
  }

  /// 会员生效时清除免费套餐与未标套餐的拒绝，保留付费套餐拒绝。
  Future<void> clearFreePlanResets(String userId) async {
    final userRejections = _sessionRejections[userId];
    if (userRejections == null) return;
    userRejections.removeWhere((_, rejection) => !rejection.isPaidPlan);
    if (userRejections.isEmpty) _sessionRejections.remove(userId);
  }

  /// quota 提醒弹窗是否已过冷却期。
  bool shouldShowReminder(
    String userId,
    PremiumFeature feature, {
    DateTime? now,
  }) {
    final lastShownAt = _lastReminderAt(userId);
    if (lastShownAt == null) return true;
    final current = (now ?? clock.now()).toUtc();
    return current.difference(lastShownAt) >= aiQuotaReminderCooldown;
  }

  /// 记录用户已处理 quota 提醒；该时间会跨应用重启保留。
  Future<void> markReminderShown(
    String userId,
    PremiumFeature feature, {
    DateTime? now,
  }) async {
    final reminders = _readReminders();
    reminders[userId] = {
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
    } catch (error) {
      AppLogger.log('AiQuotaLimit', '提醒记录解析失败，回退空: $error');
      return {};
    }
  }

  DateTime? _parseDate(Object? value) {
    if (value is! String || value.isEmpty) return null;
    return DateTime.tryParse(value)?.toUtc();
  }
}
