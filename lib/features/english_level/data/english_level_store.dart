import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/app_logger.dart';
import '../domain/english_level.dart';

/// 本机保存的水平。[isPending] 表示尚未上传成功。
typedef StoredEnglishLevel = ({UserEnglishLevel level, bool isPending});

/// 水平属于本机数据，归属账号与学习数据一致，清空本机数据时一并删除。
class EnglishLevelStore {
  const EnglishLevelStore(this._preferences);

  static const preferenceKey = 'english_level_v1';

  final SharedPreferences _preferences;

  StoredEnglishLevel? read() {
    final raw = _preferences.getString(preferenceKey);
    if (raw == null) return null;
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      return (
        level: UserEnglishLevel.fromJson(json['level']),
        isPending: json['isPending'] == true,
      );
    } on Object catch (error) {
      // 内容损坏时按未设置处理，登录后会重新取回服务端保存的水平。
      AppLogger.log('EnglishLevel', '本机水平无法读取，按未设置处理: $error');
      return null;
    }
  }

  Future<void> write(StoredEnglishLevel value) async {
    final saved = await _preferences.setString(
      preferenceKey,
      jsonEncode({'level': value.level.toJson(), 'isPending': value.isPending}),
    );
    if (!saved) AppLogger.log('EnglishLevel', '水平未能保存到本机');
  }

  Future<void> clear() => _preferences.remove(preferenceKey);
}
