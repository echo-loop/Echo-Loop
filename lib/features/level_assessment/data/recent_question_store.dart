import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/app_logger.dart';
import '../domain/assessment_question.dart';

/// 记录本机最近出过的题目，重新测评时尽量不重复。
class RecentQuestionStore {
  const RecentQuestionStore(this._preferences);

  static const preferenceKey = 'level_assessment_recent_questions_v1';
  static const maxPerLevel = 20;

  final SharedPreferences _preferences;

  /// 从旧到新。
  List<String> read(QuestionLevel level) =>
      _readAll()[level.apiValue] ?? const [];

  Future<void> add(AssessmentQuestion question) async {
    final all = _readAll();
    final ids = [
      ...?all[question.level.apiValue]?.where((id) => id != question.id),
      question.id,
    ];
    all[question.level.apiValue] = ids.length > maxPerLevel
        ? ids.sublist(ids.length - maxPerLevel)
        : ids;
    await _preferences.setString(preferenceKey, jsonEncode(all));
  }

  Map<String, List<String>> _readAll() {
    final raw = _preferences.getString(preferenceKey);
    if (raw == null) return {};
    try {
      return {
        for (final MapEntry(:key, :value)
            in (jsonDecode(raw) as Map<String, Object?>).entries)
          key: (value as List).cast<String>().toList(),
      };
    } on Object catch (error) {
      // 只影响去重，读取失败时从空记录重新开始。
      AppLogger.log('LevelAssessment', '近期题目记录无法读取: $error');
      return {};
    }
  }
}
