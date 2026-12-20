/// AI 免费额度提示的功能名和标题映射。
library;

import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';
import '../models/ai_quota_rejection.dart';
import '../models/premium_feature.dart';

/// 返回与 [feature] 对应的本地化 AI 功能名称。
String aiQuotaFeatureName(AppLocalizations l10n, PremiumFeature feature) =>
    switch (feature) {
      PremiumFeature.aiTranslation => l10n.aiQuotaFeatureTranslation,
      PremiumFeature.aiAnalysis => l10n.aiQuotaFeatureAnalysis,
      PremiumFeature.aiSenseGroup => l10n.aiQuotaFeatureSenseGroup,
      PremiumFeature.aiWordAnalysis => l10n.aiQuotaFeatureWordAnalysis,
      PremiumFeature.aiTranscription => l10n.aiQuotaFeatureTranscription,
      PremiumFeature.aiChat => l10n.aiQuotaFeatureChat,
      PremiumFeature.aiRetellReview => l10n.aiQuotaFeatureRetellReview,
      PremiumFeature.aiListenRepeat => l10n.aiQuotaFeatureListenRepeat,
    };

/// 根据后端配额拒绝原因返回对应标题。
String aiQuotaTitleFor(
  AppLocalizations l10n,
  PremiumFeature? feature,
  AiQuotaRejectionReason reason,
) {
  if (reason == AiQuotaRejectionReason.exhausted) {
    return l10n.aiQuotaExceededGenericTitle;
  }
  if (reason == AiQuotaRejectionReason.featureDisabled) {
    return l10n.aiQuotaFeatureDisabledTitle;
  }
  return feature == null
      ? l10n.aiQuotaUnsupportedGenericTitle
      : l10n.aiQuotaUnsupportedTitle(aiQuotaFeatureName(l10n, feature));
}

/// 根据后端配额拒绝原因返回对应说明。
String aiQuotaMessageFor(
  AppLocalizations l10n,
  AiQuotaRejectionReason reason,
) => switch (reason) {
  AiQuotaRejectionReason.exhausted => l10n.aiQuotaExceededMessage,
  AiQuotaRejectionReason.unsupportedForFreePlan =>
    l10n.aiQuotaUnsupportedMessage,
  AiQuotaRejectionReason.featureDisabled => l10n.aiQuotaFeatureDisabledMessage,
};

/// 使用本地时间展示额度恢复时刻，支持一天内重置的周期。
String aiQuotaPaidMessageFor(AppLocalizations l10n, DateTime? resetAt) =>
    resetAt == null
    ? l10n.aiQuotaPauseMessage
    : l10n.aiQuotaPaidResetMessage(formatAiQuotaReset(l10n, resetAt));

/// 使用设备本地时区格式化后端提供的重置时刻。
String formatAiQuotaReset(AppLocalizations l10n, DateTime resetAt) =>
    DateFormat.MMMd(l10n.localeName).add_jm().format(resetAt.toLocal());
