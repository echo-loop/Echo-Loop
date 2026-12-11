/// 共享 AI 积分提醒弹窗。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../../router/app_router.dart';
import '../../../services/app_logger.dart';
import '../../../theme/app_theme.dart';
import '../models/ai_quota_rejection.dart';
import '../models/premium_feature.dart';
import '../providers/ai_quota_reminder_provider.dart';
import '../providers/subscription_availability.dart';
import '../providers/subscription_identity.dart';
import '../providers/subscription_controller.dart';
import '../state/entitlement_state.dart';
import '../utils/ai_quota_copy.dart';
import 'feature_gate.dart' show openPaywall;

/// 展示 AI 额度用尽说明，并仅在用户确认后进入订阅页。
///
/// 当 [respectReminderCooldown] 为 true 且当前用户仍处于提醒冷却期时，不显示弹窗。
/// 用户主动触发功能时应传 false，确保每次操作都有明确反馈。
/// 调用方负责防止同一时刻重复展示。
Future<void> showAiQuotaExceededDialog({
  required BuildContext context,
  required WidgetRef ref,
  PremiumFeature? feature,
  AiQuotaRejectionReason reason = AiQuotaRejectionReason.exhausted,
  AiQuotaRejection? rejection,
  bool respectReminderCooldown = false,
}) async {
  final userId = ref.read(subscriptionIdentityProvider).userId;
  final store = ref.read(aiQuotaReminderStoreProvider);
  if (respectReminderCooldown &&
      userId != null &&
      !store.shouldShowReminder(userId)) {
    AppLogger.log(
      'AiQuotaLimit',
      '额度提醒仍在冷却期，不弹窗 feature=${feature?.name ?? 'none'}',
    );
    return;
  }

  final l10n = AppLocalizations.of(context)!;
  final quotaRejection = rejection ?? AiQuotaRejection(reason: reason);
  AppLogger.log(
    'AiQuotaLimit',
    '展示额度提醒 feature=${feature?.name ?? 'none'} ${quotaRejection.logFields} respectCooldown=$respectReminderCooldown',
  );
  final quotaReason = quotaRejection.reason;
  final plan = quotaRejection.plan?.trim();
  final planStatus = plan != null && plan.isNotEmpty
      ? quotaRejection.isPaidPlan
            ? EntitlementStatus.premium
            : EntitlementStatus.free
      : ref.read(subscriptionControllerProvider).status;
  final planName = switch (planStatus) {
    EntitlementStatus.free => l10n.usagePlanFree,
    EntitlementStatus.premium => l10n.aiQuotaPlusPlan,
    EntitlementStatus.unknown => l10n.aiQuotaPlanUnknown,
  };
  final canUpgrade =
      planStatus == EntitlementStatus.free &&
      quotaReason != AiQuotaRejectionReason.featureDisabled &&
      ref.read(subscriptionAvailabilityProvider);
  final resetAt = quotaReason == AiQuotaRejectionReason.exhausted
      ? quotaRejection.resetAt
      : null;
  final message = switch (quotaReason) {
    AiQuotaRejectionReason.exhausted when canUpgrade =>
      l10n.aiQuotaFreePlanLimitMessage,
    AiQuotaRejectionReason.exhausted when resetAt != null =>
      l10n.aiQuotaWaitForResetMessage,
    AiQuotaRejectionReason.exhausted => l10n.aiQuotaPaidMessage,
    AiQuotaRejectionReason.unsupportedForFreePlan when !canUpgrade =>
      l10n.aiQuotaFeatureDisabledMessage,
    _ => aiQuotaMessageFor(l10n, quotaReason),
  };

  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) {
      final theme = Theme.of(dialogContext);
      void dismiss() => Navigator.of(dialogContext).pop();
      final dismissLabel = Text(l10n.aiQuotaExceededDismiss);
      return AlertDialog(
        scrollable: true,
        constraints: const BoxConstraints(maxWidth: 420),
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.l,
          vertical: AppSpacing.m,
        ),
        title: Row(
          children: [
            Expanded(
              child: Text(
                aiQuotaTitleFor(l10n, feature, quotaReason),
                style: theme.textTheme.titleLarge,
              ),
            ),
            if (userId != null) ...[
              const SizedBox(width: AppSpacing.s),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    style: TextButton.styleFrom(
                      alignment: AlignmentDirectional.centerEnd,
                      padding: const EdgeInsetsDirectional.only(
                        start: AppSpacing.s,
                      ),
                    ),
                    onPressed: () => Navigator.of(dialogContext).pop('usage'),
                    child: Text(l10n.aiQuotaViewUsage),
                  ),
                ),
              ),
            ],
          ],
        ),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpacing.m,
          children: [
            Text(message),
            DecoratedBox(
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppSpacing.m),
              ),
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.m),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: AppSpacing.m,
                  children: [
                    _QuotaDetail(
                      label: l10n.aiQuotaCurrentPlan,
                      value: planName,
                    ),
                    if (resetAt != null)
                      _QuotaDetail(
                        label: l10n.aiQuotaNextReset,
                        value: formatAiQuotaReset(l10n, resetAt),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          if (canUpgrade)
            TextButton(onPressed: dismiss, child: dismissLabel)
          else
            FilledButton(onPressed: dismiss, child: dismissLabel),
          if (canUpgrade)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop('subscribe'),
              child: Text(l10n.aiQuotaExceededSubscribe),
            ),
        ],
      );
    },
  );
  if (!context.mounted) return;
  if (userId != null) {
    await store.markReminderShown(userId);
  }
  if (!context.mounted) return;
  switch (result) {
    case 'subscribe':
      await openPaywall(context, ref);
    case 'usage':
      await context.push(AppRoutes.accountUsage);
  }
}

/// 弹窗中的套餐或重置时间信息。
class _QuotaDetail extends StatelessWidget {
  const _QuotaDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpacing.xs,
      children: [
        Text(
          label,
          style: theme.textTheme.labelMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        Text(value, style: theme.textTheme.titleSmall),
      ],
    );
  }
}
