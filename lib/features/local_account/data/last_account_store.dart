import 'package:shared_preferences/shared_preferences.dart';

import '../../../services/app_logger.dart';
import '../domain/last_signed_in_account.dart';

/// 上次登录账号在 SharedPreferences 中的键。只保存账号标识、邮箱与登录方式，不保存凭证。
const lastSignedInAccountPreferenceKey = 'last_signed_in_account';

/// 上次登录账号的本机存储。
class LastAccountStore {
  const LastAccountStore(this._preferences);

  final SharedPreferences _preferences;

  /// 读取上次登录的账号；内容损坏时记录日志并按没有记录处理，不阻断登录。
  LastSignedInAccount? read() {
    final value = _preferences.getString(lastSignedInAccountPreferenceKey);
    if (value == null) return null;
    try {
      return LastSignedInAccount.decode(value);
    } on FormatException catch (error) {
      AppLogger.log(
        'LocalAccount',
        '上次登录账号无法解析，按无记录处理 event=last_account_invalid detail=${error.message}',
      );
      return null;
    }
  }

  Future<void> clear() => _preferences.remove(lastSignedInAccountPreferenceKey);

  Future<void> write(LastSignedInAccount account) => _preferences.setString(
    lastSignedInAccountPreferenceKey,
    account.encode(),
  );
}
