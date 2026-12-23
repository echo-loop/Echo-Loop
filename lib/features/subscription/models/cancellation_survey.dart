/// 关闭自动续费后的原因问卷：原因选项、回答与展示条件。
library;

import '../state/entitlement_state.dart';
import 'entitlement.dart';
import 'subscription_plan.dart';

/// 用户关闭自动续费的原因；[analyticsName] 是上报值，发布后不可改名。
enum CancellationReason {
  avoidAutoRenew('avoid_auto_renew'),
  tooExpensive('too_expensive'),
  lowUsage('low_usage'),
  missingFeature('missing_feature'),
  badExperience('bad_experience'),
  other('other');

  const CancellationReason(this.analyticsName);

  final String analyticsName;
}

/// 用户提交的问卷回答；[comment] 已去除首尾空白，未填写时为空串。
typedef CancellationSurveyAnswer = ({
  CancellationReason reason,
  String comment,
});

/// 首次订阅到取消至少间隔这么久才询问。刚买完就取消多是为了避免自动扣费，
/// 没有实际使用反馈。
const cancellationSurveyMinSubscribedDuration = Duration(days: 7);

/// 取消后多久内算「刚取消」；超过后不再询问。
const cancellationSurveyMaxCancellationAge = Duration(days: 3);

/// 返回需要询问原因的权益；不满足条件时为 null。
///
/// 只询问在线确认过、仍在有效期内、订阅满一段时间后刚关闭自动续费的订阅。
/// 一次性购买和永久会员同样不续费，但用户并没有取消，不能询问；购买类型、
/// 订阅时间或取消时间未知时也不询问，避免误判。
Entitlement? entitlementNeedingCancellationSurvey(
  EntitlementState state,
  DateTime now,
) {
  final entitlement = state.entitlement;
  if (!state.isActive || state.isStale || entitlement == null) return null;
  if (entitlement.purchaseType != PurchaseType.subscription ||
      entitlement.willRenew ||
      entitlement.expiresAt == null ||
      !entitlement.isActive(now)) {
    return null;
  }
  final subscribedAt = entitlement.subscribedAt;
  final canceledAt = entitlement.canceledAt;
  if (subscribedAt == null || canceledAt == null) return null;
  final isLongEnoughSubscribed =
      canceledAt.difference(subscribedAt) >=
      cancellationSurveyMinSubscribedDuration;
  final isRecentlyCanceled =
      now.difference(canceledAt) <= cancellationSurveyMaxCancellationAge;
  return isLongEnoughSubscribed && isRecentlyCanceled ? entitlement : null;
}
