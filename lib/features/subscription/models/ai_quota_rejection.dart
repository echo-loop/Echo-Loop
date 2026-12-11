/// AI 配额拒绝的统一业务语义。
library;

/// 后端拒绝本次 AI 请求的原因。
enum AiQuotaRejectionReason {
  /// 免费额度存在，但本周期已经用尽。
  exhausted,

  /// 后端通过 `quota.limit == 0` 表示免费版不开放该功能。
  unsupportedForFreePlan,

  /// 后端通过 `feature_disabled` 表示功能对所有套餐关闭。
  featureDisabled,
}

/// 后端 402 / 429 配额响应中与客户端提示相关的信息。
class AiQuotaRejection {
  const AiQuotaRejection({
    this.reason = AiQuotaRejectionReason.exhausted,
    this.resetAt,
    this.plan,
  });

  final AiQuotaRejectionReason reason;
  final DateTime? resetAt;
  final String? plan;

  /// 只识别带有计费错误码的 429，普通限流仍走通用错误处理。
  static bool isQuotaResponse(int? status, Object? data) =>
      status == 402 ||
      (status == 429 &&
          data is Map<String, Object?> &&
          const {
            'quota_exceeded',
            'paid_required',
            'feature_disabled',
          }.contains(data['code']));

  /// 日志字段；不含用户标识，便于按原因、套餐和重置时间排查。
  String get logFields =>
      'reason=${reason.name} plan=${plan ?? 'none'} resetAt=${resetAt?.toIso8601String() ?? 'none'}';

  /// 后端套餐已知且不是免费套餐时，不展示升级入口。
  bool get isPaidPlan =>
      plan != null && plan!.trim().isNotEmpty && !_isFreePlanName(plan!);

  /// 解析 402 `quota_exceeded` 响应。
  ///
  /// 套餐由 `quota.plan` 决定；保留 `paid_required` 与 `limit == 0` 兼容旧响应。
  factory AiQuotaRejection.fromResponseData(Object? data) {
    if (data is! Map) return const AiQuotaRejection();
    final code = data['code'];
    final quota = data['quota'];
    final rawPlan = quota is Map ? quota['plan'] : null;
    final plan = rawPlan is String && rawPlan.trim().isNotEmpty
        ? rawPlan.trim()
        : null;
    final rawLimit = quota is Map ? quota['limit'] : null;
    final rawResetAt = quota is Map ? quota['resetAt'] : null;
    final resetAt = rawResetAt is String && rawResetAt.isNotEmpty
        ? DateTime.tryParse(rawResetAt)?.toUtc()
        : null;
    if (code == 'paid_required') {
      return AiQuotaRejection(
        reason: AiQuotaRejectionReason.unsupportedForFreePlan,
        resetAt: resetAt,
        plan: plan ?? 'free',
      );
    }
    if (code == 'feature_disabled' ||
        (code == 'quota_exceeded' &&
            rawLimit is num &&
            rawLimit == 0 &&
            plan != null &&
            !_isFreePlanName(plan))) {
      return AiQuotaRejection(
        reason: AiQuotaRejectionReason.featureDisabled,
        resetAt: resetAt,
        plan: plan,
      );
    }
    final reason = code == 'quota_exceeded' && rawLimit is num && rawLimit == 0
        ? AiQuotaRejectionReason.unsupportedForFreePlan
        : AiQuotaRejectionReason.exhausted;
    return AiQuotaRejection(reason: reason, resetAt: resetAt, plan: plan);
  }

  static bool _isFreePlanName(String plan) =>
      switch (plan.trim().toLowerCase()) {
        'free' || 'free_plan' || 'free-plan' => true,
        _ => false,
      };
}
