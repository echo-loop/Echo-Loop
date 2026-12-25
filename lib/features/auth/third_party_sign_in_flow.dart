/// Apple / Google 登录在各平台与分发渠道下的授权方式。
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sign_in_with_apple/sign_in_with_apple.dart';

import '../../config/client_distribution.dart';
import '../../services/app_logger.dart';
import '../../services/google_play_services_availability.dart';

/// 原生 Google 登录要求的 Play services 最低版本。
///
/// 原生登录经 Credential Manager 调用 Play services，只检测“已安装”会把旧版设备
/// （如华为出境易环境）误判为可用，点击登录时才报错。
/// 与 androidx.credentials:credentials-play-services-auth 1.6.0 的
/// CredentialProviderPlayServicesImpl.MIN_GMS_APK_VERSION 保持一致；
/// 升级 google_sign_in 时需核对该值。
const _minPlayServicesVersionForNativeSignIn = 230815045;

/// 第三方登录的授权方式。
enum ThirdPartySignInFlow {
  /// 系统或厂商 SDK 面板直接返回 ID Token。
  native,

  /// 系统浏览器完成网页 OAuth，再回调 App。
  browser,

  /// 当前构建不提供该登录方式。
  unavailable,
}

/// 当前构建中 Apple 与 Google 各自的授权方式。
class ThirdPartySignInFlows {
  const ThirdPartySignInFlows({required this.apple, required this.google});

  final ThirdPartySignInFlow apple;
  final ThirdPartySignInFlow google;
}

/// 按平台、分发渠道与设备能力决定授权方式，是登录入口展示与登录执行的唯一规则来源。
///
/// - Windows 直装包没有系统登录能力，两种登录都走浏览器。
/// - macOS 直装包使用 Developer ID 签名，拿不到 Sign in with Apple 权限，
///   两种登录都走浏览器。
/// - App Store 包保留 Apple 系统登录，Google 走浏览器。
/// - Android 直装包的 Apple 走浏览器；Google 有满足原生登录版本要求的
///   Play services 时用原生登录，否则走浏览器。Play 包只提供 Google 原生登录。
/// - 未注入渠道的构建不开放浏览器登录，只保留原生登录。
/// - 原生登录所需的系统能力不可用时，该方式不提供，避免展示必然失败的入口。
ThirdPartySignInFlows thirdPartySignInFlowsFor(
  TargetPlatform platform,
  ClientDistribution? distribution, {
  required bool isNativeAppleSignInAvailable,
  required bool isGooglePlayServicesAvailable,
}) {
  const native = ThirdPartySignInFlow.native;
  const browser = ThirdPartySignInFlow.browser;
  const unavailable = ThirdPartySignInFlow.unavailable;
  final nativeApple = isNativeAppleSignInAvailable ? native : unavailable;
  final nativeGoogle = isGooglePlayServicesAvailable ? native : unavailable;
  return switch ((platform, distribution)) {
    (
      TargetPlatform.macOS || TargetPlatform.windows,
      ClientDistribution.direct,
    ) =>
      const ThirdPartySignInFlows(apple: browser, google: browser),
    // Mac App Store 包走原生 Apple 登录，签名须带 Sign in with Apple 权限；
    // 直装包的 Release.entitlements 不含该权限，上架打包需单独的 entitlements。
    (TargetPlatform.iOS || TargetPlatform.macOS, ClientDistribution.appStore) =>
      ThirdPartySignInFlows(apple: nativeApple, google: browser),
    (TargetPlatform.iOS || TargetPlatform.macOS, _) => ThirdPartySignInFlows(
      apple: nativeApple,
      google: unavailable,
    ),
    (TargetPlatform.android, ClientDistribution.direct) =>
      ThirdPartySignInFlows(
        apple: browser,
        google: isGooglePlayServicesAvailable ? native : browser,
      ),
    (TargetPlatform.android, _) => ThirdPartySignInFlows(
      apple: unavailable,
      google: nativeGoogle,
    ),
    _ => const ThirdPartySignInFlows(apple: unavailable, google: unavailable),
  };
}

/// 当前构建与设备的第三方登录授权方式，进程内只检测一次设备能力。
///
/// 测试可替换以覆盖其它平台、渠道与设备能力。
final thirdPartySignInFlowsProvider = FutureProvider<ThirdPartySignInFlows>((
  ref,
) async {
  if (kIsWeb) {
    return const ThirdPartySignInFlows(
      apple: ThirdPartySignInFlow.unavailable,
      google: ThirdPartySignInFlow.unavailable,
    );
  }
  final platform = defaultTargetPlatform;
  final isApplePlatform =
      platform == TargetPlatform.iOS || platform == TargetPlatform.macOS;
  final flows = thirdPartySignInFlowsFor(
    platform,
    clientDistribution,
    isNativeAppleSignInAvailable:
        isApplePlatform && await _isNativeAppleSignInAvailable(),
    isGooglePlayServicesAvailable:
        platform == TargetPlatform.android &&
        await isGooglePlayServicesAvailable(
          minVersion: _minPlayServicesVersionForNativeSignIn,
        ),
  );
  AppLogger.log(
    'AuthFlow',
    'resolved platform=${platform.name} '
        'distribution=${clientDistribution?.name ?? "none"} '
        'apple=${flows.apple.name} google=${flows.google.name}',
  );
  return flows;
});

Future<bool> _isNativeAppleSignInAvailable() async {
  try {
    return await SignInWithApple.isAvailable();
  } on PlatformException catch (error) {
    AppLogger.log(
      'AuthFlow',
      'native Apple availability check failed code=${error.code}',
    );
    return false;
  }
}
