import 'package:echo_loop/config/client_distribution.dart';
import 'package:echo_loop/features/auth/third_party_sign_in_flow.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const native = ThirdPartySignInFlow.native;
  const browser = ThirdPartySignInFlow.browser;
  const unavailable = ThirdPartySignInFlow.unavailable;

  /// (平台, 渠道, 设备能力可用, 期望 Apple, 期望 Google)
  final cases =
      <
        (
          TargetPlatform,
          ClientDistribution?,
          bool,
          ThirdPartySignInFlow,
          ThirdPartySignInFlow,
        )
      >[
        (
          TargetPlatform.macOS,
          ClientDistribution.direct,
          true,
          browser,
          browser,
        ),
        (
          TargetPlatform.macOS,
          ClientDistribution.direct,
          false,
          browser,
          browser,
        ),
        (
          TargetPlatform.macOS,
          ClientDistribution.appStore,
          true,
          native,
          browser,
        ),
        (TargetPlatform.macOS, null, true, native, unavailable),
        (
          TargetPlatform.iOS,
          ClientDistribution.appStore,
          true,
          native,
          browser,
        ),
        (
          TargetPlatform.iOS,
          ClientDistribution.appStore,
          false,
          unavailable,
          browser,
        ),
        (TargetPlatform.iOS, null, true, native, unavailable),
        (
          TargetPlatform.android,
          ClientDistribution.direct,
          true,
          browser,
          native,
        ),
        (
          TargetPlatform.android,
          ClientDistribution.direct,
          false,
          browser,
          browser,
        ),
        (
          TargetPlatform.android,
          ClientDistribution.play,
          true,
          unavailable,
          native,
        ),
        (
          TargetPlatform.android,
          ClientDistribution.play,
          false,
          unavailable,
          unavailable,
        ),
        (TargetPlatform.android, null, true, unavailable, native),
        (
          TargetPlatform.windows,
          ClientDistribution.direct,
          false,
          browser,
          browser,
        ),
        (TargetPlatform.windows, null, false, unavailable, unavailable),
      ];

  for (final (platform, distribution, isCapable, apple, google) in cases) {
    final name =
        '${platform.name} + ${distribution?.name ?? '未注入渠道'}'
        '（原生能力${isCapable ? '可用' : '不可用'}）';
    test(name, () {
      final flows = thirdPartySignInFlowsFor(
        platform,
        distribution,
        isNativeAppleSignInAvailable: isCapable,
        isGooglePlayServicesAvailable: isCapable,
      );
      expect(flows.apple, apple);
      expect(flows.google, google);
    });
  }
}
