/// 网页 OAuth 授权所用的系统浏览器会话。
library;

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:url_launcher/url_launcher.dart';

/// 用户关闭授权页面或在授权页面选择取消。
class OAuthCanceledException implements Exception {
  const OAuthCanceledException();

  @override
  String toString() => 'OAuthCanceledException';
}

/// 打开授权页面并等待回调的抽象，测试可替换为不弹系统窗口的实现。
abstract interface class OAuthBrowser {
  /// 系统是否无法告知授权页已关闭；为 true 时登录页需提供取消入口。
  bool get needsManualCancel;

  /// 打开 [authorizationUri]，返回浏览器跳回 [redirectUri] 时的完整地址。
  ///
  /// 用户主动关闭页面或调用 [cancel] 时抛出 [OAuthCanceledException]。
  Future<Uri> authorize(Uri authorizationUri, {required Uri redirectUri});

  /// 放弃正在等待的授权；没有等待中的授权时不做任何事。
  void cancel();
}

/// Apple 平台使用 ASWebAuthenticationSession，Android 使用 Auth Tab / Custom Tab。
///
/// 回调由系统直接交还本次会话，不经过应用级 Deep Link，因此能识别用户取消。
class SystemOAuthBrowser implements OAuthBrowser {
  const SystemOAuthBrowser();

  static const _canceledCode = 'CANCELED';

  @override
  bool get needsManualCancel => false;

  @override
  Future<Uri> authorize(
    Uri authorizationUri, {
    required Uri redirectUri,
  }) async {
    try {
      final callback = await FlutterWebAuth2.authenticate(
        url: authorizationUri.toString(),
        callbackUrlScheme: redirectUri.scheme,
      );
      return Uri.parse(callback);
    } on PlatformException catch (error, stackTrace) {
      if (error.code == _canceledCode) {
        Error.throwWithStackTrace(const OAuthCanceledException(), stackTrace);
      }
      rethrow;
    }
  }

  @override
  void cancel() {}
}

typedef OAuthUrlLauncher = Future<bool> Function(Uri uri);

/// Windows 使用默认浏览器授权，再经应用级 Deep Link 跳回。
///
/// Windows 没有系统授权会话，而 Google 禁止在内嵌 WebView 中登录。
/// 回调依赖安装包注册的 URL 协议，并由 runner 转交给已运行的窗口。
class DeepLinkOAuthBrowser implements OAuthBrowser {
  DeepLinkOAuthBrowser({
    this._uriStream,
    this._launcher = _launchInDefaultBrowser,
  });

  final Stream<Uri>? _uriStream;
  final OAuthUrlLauncher _launcher;
  Completer<Uri>? _pending;

  static Future<bool> _launchInDefaultBrowser(Uri uri) {
    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  bool get needsManualCancel => true;

  @override
  Future<Uri> authorize(
    Uri authorizationUri, {
    required Uri redirectUri,
  }) async {
    // 用户可能离开登录页后重新发起，同一时间只等待最近一次授权。
    cancel();
    final pending = Completer<Uri>();
    // 浏览器尚未打开时也可能被取消，此时还没有人等待该 Future。
    pending.future.ignore();
    _pending = pending;
    final subscription = (_uriStream ?? AppLinks().uriLinkStream).listen(
      (uri) {
        // 支付回跳使用同一 scheme，需同时核对 host。
        if (uri.scheme != redirectUri.scheme || uri.host != redirectUri.host) {
          return;
        }
        if (!pending.isCompleted) pending.complete(uri);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!pending.isCompleted) pending.completeError(error, stackTrace);
      },
    );
    try {
      if (!await _launcher(authorizationUri)) {
        throw PlatformException(
          code: 'BROWSER_UNAVAILABLE',
          message: 'Unable to open the default browser.',
        );
      }
      return await pending.future;
    } finally {
      if (identical(_pending, pending)) _pending = null;
      unawaited(subscription.cancel());
    }
  }

  @override
  void cancel() {
    final pending = _pending;
    _pending = null;
    if (pending != null && !pending.isCompleted) {
      pending.completeError(const OAuthCanceledException());
    }
  }
}

final oauthBrowserProvider = Provider<OAuthBrowser>((ref) {
  return defaultTargetPlatform == TargetPlatform.windows
      ? DeepLinkOAuthBrowser()
      : const SystemOAuthBrowser();
});
