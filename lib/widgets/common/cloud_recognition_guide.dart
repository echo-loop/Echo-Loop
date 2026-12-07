/// 云端识别失败后的引导：额度用尽提示订阅，未登录提示登录。
///
/// 跟读与复述的云端评分共用。录音已保存，失败只影响本次评分，因此只弹出引导，不改动录音状态。
library;

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/auth/sign_in_required_dialog.dart';
import '../../features/subscription/models/premium_feature.dart';
import '../../features/subscription/widgets/ai_quota_exceeded_dialog.dart';
import '../../l10n/app_localizations.dart';
import '../../models/speech_practice_models.dart';

/// 在录音页 build 中调用：录音 attempt 变化时处理云端识别失败。
///
/// 录音结束后的评分由流程自动触发：首次额度用尽时提醒一次，额度重置前本地拦截后续
/// 请求并按提醒冷却期抑制弹窗。未登录仍需引导登录。调用方传入前后两次的 attempt。
void guideCloudRecognitionFailure(
  BuildContext context,
  WidgetRef ref,
  SpeechPracticeAttempt? previousAttempt,
  SpeechPracticeAttempt? nextAttempt, {
  PremiumFeature feature = PremiumFeature.aiListenRepeat,
}) {
  if (identical(previousAttempt, nextAttempt)) return;
  if (!context.mounted) return;
  switch (nextAttempt?.status) {
    case SpeechPracticeAttemptStatus.quotaExceeded:
      unawaited(
        showAiQuotaExceededDialog(
          context: context,
          ref: ref,
          feature: feature,
          rejection: nextAttempt?.quotaRejection,
          respectReminderCooldown: true,
        ),
      );
    case SpeechPracticeAttemptStatus.authRequired:
      final l10n = AppLocalizations.of(context)!;
      unawaited(
        ensureSignedInForAction(
          context: context,
          ref: ref,
          title: l10n.listenAndRepeatSignInRequiredTitle,
          message: l10n.listenAndRepeatSignInRequiredMessage,
        ),
      );
    default:
  }
}
