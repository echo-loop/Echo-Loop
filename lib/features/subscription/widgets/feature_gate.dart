/// 订阅页导航入口。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../../router/app_router.dart';
import '../providers/subscription_availability.dart';

/// 打开订阅计划介绍 / 购买页（功能撞墙、升级入口统一走这里）。
///
/// 查看 Paywall 与价格**无需登录**（利于转化、两个入口一致）；登录判定统一收敛到
/// 购买 / 恢复动作（见 [PaywallScreen]，走全 App 通用的 `ensureSignedInForAction`）。
///
/// 当前平台未启用订阅时不导航，仅提示——兜底覆盖所有撞墙入口（转录/意群/词典），
/// 避免未启用平台的用户被引到无法购买的 Paywall。
Future<void> openPaywall(BuildContext context, WidgetRef ref) async {
  if (!ref.read(subscriptionAvailabilityProvider)) {
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(l10n.premiumUnavailableOnPlatform)));
    return;
  }
  await context.push(AppRoutes.paywall);
}
