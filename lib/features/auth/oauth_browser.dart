/// 网页 OAuth 授权所用的系统浏览器会话。
library;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';

/// 用户关闭授权页面或在授权页面选择取消。
class OAuthCanceledException implements Exception {
  const OAuthCanceledException();

  @override
  String toString() => 'OAuthCanceledException';
}

/// 打开授权页面并等待回调的抽象，测试可替换为不弹系统窗口的实现。
abstract interface class OAuthBrowser {
  /// 打开 [authorizationUri]，返回浏览器跳回 [callbackScheme] 时的完整地址。
  ///
  /// 用户主动关闭页面时抛出 [OAuthCanceledException]。
  Future<Uri> authorize(Uri authorizationUri, {required String callbackScheme});
}

/// Apple 平台使用 ASWebAuthenticationSession，Android 使用 Auth Tab / Custom Tab。
///
/// 回调由系统直接交还本次会话，不经过应用级 Deep Link，因此能识别用户取消。
class SystemOAuthBrowser implements OAuthBrowser {
  const SystemOAuthBrowser();

  static const _canceledCode = 'CANCELED';

  @override
  Future<Uri> authorize(
    Uri authorizationUri, {
    required String callbackScheme,
  }) async {
    try {
      final callback = await FlutterWebAuth2.authenticate(
        url: authorizationUri.toString(),
        callbackUrlScheme: callbackScheme,
      );
      return Uri.parse(callback);
    } on PlatformException catch (error, stackTrace) {
      if (error.code == _canceledCode) {
        Error.throwWithStackTrace(const OAuthCanceledException(), stackTrace);
      }
      rethrow;
    }
  }
}

final oauthBrowserProvider = Provider<OAuthBrowser>((ref) {
  return const SystemOAuthBrowser();
});
