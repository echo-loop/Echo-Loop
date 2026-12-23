/// 取消续费问卷的本地展示记录。
library;

import 'package:shared_preferences/shared_preferences.dart';

/// 按账号记录最近一次展示问卷的订阅周期，同一周期只展示一次。
///
/// 以到期时间标识周期。记录只在本机，换设备或重装后可能再展示一次。
class CancellationSurveyStore {
  CancellationSurveyStore(this._prefs);

  final SharedPreferences _prefs;

  String _key(String userId) => 'cancellation_survey_v1_$userId';

  /// 该账号在 [expiresAt] 对应的订阅周期内是否已展示过。
  bool wasShown(String userId, DateTime expiresAt) =>
      _prefs.getString(_key(userId)) == _periodId(expiresAt);

  /// 记录已展示；返回是否写入成功。
  Future<bool> markShown(String userId, DateTime expiresAt) =>
      _prefs.setString(_key(userId), _periodId(expiresAt));

  String _periodId(DateTime expiresAt) => expiresAt.toUtc().toIso8601String();
}
