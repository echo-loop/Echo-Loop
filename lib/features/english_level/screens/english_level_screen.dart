import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../../router/app_router.dart' show AppRoutes;
import '../../../theme/app_theme.dart';
import '../../../widgets/app_toast.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../providers/english_level_provider.dart';
import '../widgets/english_level_text.dart';
import '../widgets/level_picker_dialog.dart';
import '../widgets/level_summary.dart';

/// 查看当前水平，可开始测评，或在弹窗中自行设置。
class EnglishLevelScreen extends ConsumerWidget {
  const EnglishLevelScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final level = ref.watch(englishLevelProvider);
    final canAssess = ref.watch(
      remoteFeatureEnabledProvider(RemoteFeature.levelAssessment),
    );
    void pickLevel() => unawaited(_pickLevel(context, ref));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.englishLevelTitle)),
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.all(AppSpacing.m),
              children: [
                if (level == null)
                  _NotSetCard(canAssess: canAssess)
                else
                  LevelSummary(
                    title: l10n.englishLevelCurrent,
                    low: level.low,
                    high: level.high,
                    note: englishLevelSourceText(context, level),
                  ),
                const SizedBox(height: AppSpacing.m),
                if (canAssess) ...[
                  FilledButton(
                    onPressed: () => context.push(AppRoutes.levelAssessment),
                    child: Text(
                      level?.assessedAt == null
                          ? l10n.levelAssessmentStart
                          : l10n.levelAssessmentRestart,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.s),
                  OutlinedButton(
                    onPressed: pickLevel,
                    child: Text(l10n.englishLevelSetManually),
                  ),
                ] else
                  FilledButton(
                    onPressed: pickLevel,
                    child: Text(l10n.englishLevelSetManually),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickLevel(BuildContext context, WidgetRef ref) async {
    final current = ref.read(englishLevelProvider);
    final initial = current != null && current.isSingleLevel
        ? current.low
        : null;
    final picked = await showLevelPicker(context, initial: initial);
    // 没有改动时保留原来的来源，不把测评结果变成自行设置。
    if (picked == null || picked == initial || !context.mounted) return;
    ref.read(englishLevelProvider.notifier).setManually(picked);
    showAppToast(
      overlayState: Overlay.of(context, rootOverlay: true),
      message: AppLocalizations.of(context)!.englishLevelUpdated(picked.label),
    );
  }
}

/// 尚未设置水平时，说明可以怎么设置。
class _NotSetCard extends StatelessWidget {
  const _NotSetCard({required this.canAssess});

  final bool canAssess;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.m,
          vertical: AppSpacing.xl,
        ),
        child: Column(
          children: [
            Icon(
              Icons.headphones_rounded,
              size: 48,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: AppSpacing.m),
            Text(
              l10n.englishLevelNotSetTitle,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.s),
            Text(
              canAssess
                  ? l10n.englishLevelNotSetHint
                  : l10n.englishLevelManualHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
