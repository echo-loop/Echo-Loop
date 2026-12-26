import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../analytics/models/event_names.dart';
import '../../../l10n/app_localizations.dart';
import '../../../providers/time_provider.dart';
import '../../../router/app_router.dart' show AppRoutes;
import '../../../services/app_logger.dart';
import '../../english_level/providers/english_level_provider.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../domain/reminder_policy.dart';
import '../providers/assessment_providers.dart';

/// 功能开启、尚无水平且未超过提醒次数时才需要提醒。
bool isAssessmentReminderDue(WidgetRef ref) =>
    ref.read(remoteFeatureEnabledProvider(RemoteFeature.levelAssessment)) &&
    ref.read(englishLevelProvider) == null &&
    ReminderPolicy.isDue(
      ref.read(assessmentReminderStoreProvider).read(),
      ref.read(nowProvider)(),
    );

/// 在首页提醒尚无水平的用户测评，返回是否弹出过。
///
/// [canPresent] 由首页提供，在每次等待后重新确认仍适合弹窗。
Future<bool> maybeShowAssessmentReminder(
  BuildContext context,
  WidgetRef ref, {
  required bool Function() canPresent,
}) async {
  if (!isAssessmentReminderDue(ref)) return false;
  // 新设备登录后账号可能早已有水平，无法确认时这次不提醒。
  final isLevelKnown = await ref
      .read(englishLevelProvider.notifier)
      .ensureLoaded();
  if (!context.mounted ||
      !isLevelKnown ||
      !isAssessmentReminderDue(ref) ||
      !canPresent()) {
    return false;
  }
  final now = ref.read(nowProvider)();
  final store = ref.read(assessmentReminderStoreProvider);
  final analytics = ref.read(analyticsServiceProvider);
  final shown = store.read().shownCount + 1;
  // 展示即计数，弹窗期间应用被关闭也不会反复打扰。
  unawaited(store.recordShown(now));
  AppLogger.log('LevelAssessment', '显示测评提醒 第 $shown 次');
  final shouldStart = await showDialog<bool>(
    context: context,
    builder: (_) => const _AssessmentReminderDialog(),
  );
  unawaited(
    analytics.track(Events.levelAssessmentReminderResult, {
      EventParams.result: (shouldStart ?? false) ? 'start' : 'later',
      EventParams.shownCount: shown,
    }),
  );
  if ((shouldStart ?? false) && context.mounted) {
    unawaited(context.push(AppRoutes.levelAssessment));
  }
  return true;
}

class _AssessmentReminderDialog extends StatelessWidget {
  const _AssessmentReminderDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return AlertDialog(
      icon: const Icon(Icons.headphones_rounded, size: 32),
      title: Text(l10n.levelAssessmentReminderTitle),
      content: Text(l10n.levelAssessmentReminderMessage),
      scrollable: true,
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.later),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.levelAssessmentStart),
        ),
      ],
    );
  }
}
