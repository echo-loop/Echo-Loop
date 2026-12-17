import 'dart:convert';

import 'package:supabase_flutter/supabase_flutter.dart';

enum AuthDisplayProvider { apple, google, email, unknown }

/// 从当前 Supabase Session 判断本次登录实际使用的认证方式。
///
/// JWT 的 `amr` 记录当前会话的认证方法：邮箱验证码为 `otp`，第三方登录为
/// `oauth`。关联身份只用于进一步区分 Apple / Google，避免用户关联过 Google
/// 后改用邮箱 OTP 登录时仍被展示为 Google 登录。
AuthDisplayProvider authDisplayProviderForSession(Session session) {
  final authenticationMethods = _authenticationMethods(session.accessToken);
  if (authenticationMethods.contains('otp')) {
    return AuthDisplayProvider.email;
  }
  if (authenticationMethods.contains('oauth')) {
    return authDisplayProviderForUser(session.user);
  }
  return authDisplayProviderForUser(session.user);
}

Set<String> _authenticationMethods(String accessToken) {
  final segments = accessToken.split('.');
  if (segments.length != 3) return const {};

  try {
    final payload = jsonDecode(
      utf8.decode(base64Url.decode(base64Url.normalize(segments[1]))),
    );
    if (payload is! Map<String, Object?>) return const {};

    final amr = payload['amr'];
    if (amr is! Iterable<Object?>) return const {};

    return {
      for (final entry in amr)
        if (entry is Map && entry['method'] is String)
          (entry['method'] as String).toLowerCase(),
    };
  } on FormatException {
    return const {};
  }
}

/// 从 Supabase User 的 provider 元数据判断登录方式。
///
/// UI 不根据邮箱域名推断 Apple/Google，避免把 Apple private relay 地址或
/// 其他托管邮箱误识别为第三方登录。Supabase 会在 app metadata 和 identities
/// 中记录真实 provider，这里只消费这份认证事实。
AuthDisplayProvider authDisplayProviderForUser(User user) {
  final providers = <String>{};
  final primaryProvider = user.appMetadata['provider'];
  if (primaryProvider is String) {
    providers.add(primaryProvider.toLowerCase());
  }

  final metadataProviders = user.appMetadata['providers'];
  if (metadataProviders is Iterable<Object?>) {
    for (final provider in metadataProviders) {
      if (provider is String) {
        providers.add(provider.toLowerCase());
      }
    }
  }

  for (final identity in user.identities ?? const <UserIdentity>[]) {
    providers.add(identity.provider.toLowerCase());
  }

  if (providers.contains('apple')) return AuthDisplayProvider.apple;
  if (providers.contains('google')) return AuthDisplayProvider.google;
  if (providers.contains('email')) return AuthDisplayProvider.email;
  return AuthDisplayProvider.unknown;
}
