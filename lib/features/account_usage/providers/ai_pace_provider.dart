import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../../subscription/providers/subscription_controller.dart';
import '../../subscription/providers/subscription_identity.dart';
import '../../../services/app_logger.dart';
import '../domain/ai_pace.dart';
import 'account_usage_provider.dart';

final paidPaceUserProvider = Provider<String?>((ref) {
  if (!ref.watch(
    subscriptionControllerProvider.select((state) => state.isActive),
  )) {
    return null;
  }
  return ref.watch(
    subscriptionIdentityProvider.select((identity) => identity.userId),
  );
});

final aiPaceProvider = Provider<AiPaceMonitor>(
  (ref) => AiPaceMonitor(ref, ref.watch(paidPaceUserProvider)),
);

class AiPaceMonitor {
  AiPaceMonitor(this.ref, this.userId);
  final Ref ref;
  final String? userId;
  bool _checking = false;
  String get _day => clock.now().toLocal().toIso8601String().split('T').first;
  String get _key => 'ai_pace_v1_$userId';

  Future<void> check(bool Function() showIfIdle) async {
    if (userId == null || _checking) return;
    _checking = true;
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      final day = _day;
      if (prefs.getString('${_key}_shown') == day) return;
      final baseline = <String, int>{};
      final raw = prefs.getString(_key);
      if (raw != null) {
        try {
          final saved = jsonDecode(raw);
          if (saved
              case {'day': String date, 'values': Map<String, Object?> values}
              when date == day) {
            for (final entry in values.entries) {
              if (entry.value case int value when value >= 0) {
                baseline[entry.key] = value;
              }
            }
          }
        } on FormatException {
          AppLogger.log('AiPace', '当日用量记录损坏，重新采样');
        }
      }
      final usage = await ref.read(accountUsageApiProvider).getUsage();
      if (!ref.mounted ||
          day != _day ||
          ref.read(paidPaceUserProvider) != userId) {
        return;
      }
      final fast = needsPaceReminder(usage, clock.now(), baseline);
      if (fast && showIfIdle()) {
        if (!await prefs.setString('${_key}_shown', day)) {
          AppLogger.log('AiPace', '提醒日期保存失败');
        }
      } else {
        final updated = jsonEncode({'day': day, 'values': baseline});
        if (updated != raw && !await prefs.setString(_key, updated)) {
          AppLogger.log('AiPace', '当日用量保存失败');
        }
      }
    } on DioException catch (error) {
      AppLogger.log('AiPace', '用量查询失败，跳过提醒 ${error.type.name}');
    } on FormatException {
      AppLogger.log('AiPace', '用量格式异常，跳过提醒');
    } finally {
      _checking = false;
    }
  }
}
