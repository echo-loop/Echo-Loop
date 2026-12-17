import 'dart:convert';

import '../../models/collection.dart' show CloudFolder;
import '../user_sync/domain/sync_json.dart' show maxNaturalKeyBytes;

/// 网盘目录订阅的同步自然键：`服务商:账号:目录路径`。
///
/// 同一账号下的同一目录即同一订阅；路径原样保留大小写与空白，由网盘接口给出。
/// 无法构成合法键（字段含非法字符或超长）的订阅只保存在本机。
final class CloudDriveSyncKey {
  const CloudDriveSyncKey._();

  static final _provider = RegExp(r'^[a-z][a-z0-9_]{0,31}$');
  static final _account = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static final _control = RegExp(r'[\x00-\x1f\x7f]');

  /// 目录对应的键；不可同步时返回 null。
  static String? of(CloudFolder folder) {
    final key = '${folder.provider}:${folder.accountId}:${folder.path}';
    return parse(key) == null ? null : key;
  }

  /// 解析键得到目录；格式无效返回 null。
  static CloudFolder? parse(String key) {
    final providerEnd = key.indexOf(':');
    final accountEnd = providerEnd < 0 ? -1 : key.indexOf(':', providerEnd + 1);
    if (accountEnd < 0 ||
        utf8.encode(key).length > maxNaturalKeyBytes ||
        _control.hasMatch(key)) {
      return null;
    }
    final provider = key.substring(0, providerEnd);
    final accountId = key.substring(providerEnd + 1, accountEnd);
    final path = key.substring(accountEnd + 1);
    if (!_provider.hasMatch(provider) ||
        !_account.hasMatch(accountId) ||
        !path.startsWith('/')) {
      return null;
    }
    return (provider: provider, accountId: accountId, path: path);
  }

  /// 其它设备同步来的目录在本机的默认名称：目录名，根目录使用网盘名称。
  static String defaultName(CloudFolder folder) {
    final name = folder.path
        .split('/')
        .lastWhere((segment) => segment.isNotEmpty, orElse: () => '');
    if (name.isNotEmpty) return name;
    return switch (folder.provider) {
      'baidu' => '百度网盘',
      final provider => provider,
    };
  }
}
