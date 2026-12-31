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
    void startTest() => unawaited(context.push(AppRoutes.levelAssessment));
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
                  _NotSetCard(
                    onStartTest: canAssess ? startTest : null,
                    onSetManually: pickLevel,
                  )
                else
                  LevelSummary(
                    title: l10n.englishLevelCurrent,
                    low: level.low,
                    high: level.high,
                    note: englishLevelSourceText(context, level),
                    footer: _LevelActions(
                      startLabel: l10n.levelAssessmentRestart,
                      onStartTest: canAssess ? startTest : null,
                      onSetManually: pickLevel,
                    ),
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
  const _NotSetCard({required this.onStartTest, required this.onSetManually});

  /// 为 null 时测评不可用，只能手动设置。
  final VoidCallback? onStartTest;
  final VoidCallback onSetManually;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.m,
          AppSpacing.xl,
          AppSpacing.m,
          AppSpacing.m,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: CircleAvatar(
                radius: 36,
                backgroundColor: colors.primaryContainer.withValues(alpha: 0.5),
                foregroundColor: colors.onPrimaryContainer,
                child: const Icon(Icons.headphones_outlined, size: 32),
              ),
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
              onStartTest == null
                  ? l10n.englishLevelManualHint
                  : l10n.englishLevelNotSetHint,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: AppSpacing.l),
            _LevelActions(
              startLabel: l10n.levelAssessmentStart,
              onStartTest: onStartTest,
              onSetManually: onSetManually,
            ),
          ],
        ),
      ),
    );
  }
}

/// 水平卡片底部的操作：以测评为主要操作，手动设置为次要操作。
class _LevelActions extends StatelessWidget {
  const _LevelActions({
    required this.startLabel,
    required this.onStartTest,
    required this.onSetManually,
  });

  final String startLabel;

  /// 为 null 时测评不可用，只能手动设置。
  final VoidCallback? onStartTest;
  final VoidCallback onSetManually;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final colors = Theme.of(context).colorScheme;
    final onStartTest = this.onStartTest;
    final buttonStyle = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(50),
    );
    if (onStartTest == null) {
      return FilledButton(
        style: buttonStyle,
        onPressed: onSetManually,
        child: Text(l10n.englishLevelSetManually),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          style: buttonStyle,
          onPressed: onStartTest,
          child: Text.rich(
            TextSpan(
              text: startLabel,
              children: [
                TextSpan(
                  text: ' · ${l10n.levelAssessmentDurationShort}',
                  style: TextStyle(
                    fontWeight: FontWeight.w400,
                    color: colors.onPrimary.withValues(alpha: 0.8),
                  ),
                ),
              ],
            ),
            textAlign: TextAlign.center,
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        TextButton(
          onPressed: onSetManually,
          child: Text(l10n.englishLevelSetManually),
        ),
      ],
    );
  }
}
