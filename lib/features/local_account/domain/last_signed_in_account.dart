import 'dart:convert';

import '../../auth/auth_display_provider.dart';

/// 上次登录的账号，也是本机数据的归属账号。
///
/// 退出登录只清除凭证，数据仍属于该账号；再次登录同一账号时继续使用本机数据，
/// 登录其它账号前必须清空本机数据，避免两个账号的数据混在一起或被同步到错误的账号。
class LastSignedInAccount {
  const LastSignedInAccount({
    required this.userId,
    this.email,
    this.method = AuthDisplayProvider.unknown,
    this.avatarUrl,
  });

  final String userId;
  final String? email;

  /// 上次登录使用的方式，快捷登录据此直接发起同一种登录。
  final AuthDisplayProvider method;

  /// 上次登录期间获取到的头像地址，退出后用于快捷登录展示；未设置或未获取时为 null。
  final String? avatarUrl;

  LastSignedInAccount withAvatarUrl(String? avatarUrl) => LastSignedInAccount(
    userId: userId,
    email: email,
    method: method,
    avatarUrl: avatarUrl,
  );

  String encode() => jsonEncode({
    'userId': userId,
    'email': email,
    'method': method.name,
    'avatarUrl': avatarUrl,
  });

  factory LastSignedInAccount.decode(String value) {
    final json = jsonDecode(value);
    if (json is! Map<String, Object?>) {
      throw const FormatException('上次登录账号格式无效');
    }
    final userId = json['userId'];
    final email = json['email'];
    final method = json['method'];
    final avatarUrl = json['avatarUrl'];
    if (userId is! String ||
        userId.isEmpty ||
        email is! String? ||
        avatarUrl is! String?) {
      throw const FormatException('上次登录账号字段无效');
    }
    return LastSignedInAccount(
      userId: userId,
      email: email,
      method:
          AuthDisplayProvider.values
              .where((value) => value.name == method)
              .firstOrNull ??
          AuthDisplayProvider.unknown,
      avatarUrl: avatarUrl,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is LastSignedInAccount &&
      other.userId == userId &&
      other.email == email &&
      other.method == method &&
      other.avatarUrl == avatarUrl;

  @override
  int get hashCode => Object.hash(userId, email, method, avatarUrl);
}

/// 登录页展示的脱敏邮箱：保留用户名前两位与完整域名，例如 `th***@gmail.com`。
String maskAccountEmail(String email) {
  final trimmed = email.trim();
  final at = trimmed.lastIndexOf('@');
  if (at <= 0) {
    return trimmed.length <= 2
        ? '$trimmed***'
        : '${trimmed.substring(0, 2)}***';
  }
  final local = trimmed.substring(0, at);
  final visible = local.length <= 2
      ? local.substring(0, 1)
      : local.substring(0, 2);
  return '$visible***${trimmed.substring(at)}';
}
