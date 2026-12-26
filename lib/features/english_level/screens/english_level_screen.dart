import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../../router/app_router.dart' show AppRoutes;
import '../../../theme/app_theme.dart';
import '../../remote_config/remote_config.dart';
import '../../remote_config/remote_config_providers.dart';
import '../domain/english_level.dart';
import '../providers/english_level_provider.dart';
import '../widgets/choice_tile.dart';
import '../widgets/english_level_text.dart';

/// 查看当前水平、开始测评或自行选择。
class EnglishLevelScreen extends ConsumerWidget {
  const EnglishLevelScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final level = ref.watch(englishLevelProvider);
    final canAssess = ref.watch(
      remoteFeatureEnabledProvider(RemoteFeature.levelAssessment),
    );
    final theme = Theme.of(context);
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
                _CurrentLevelCard(level: level),
                if (canAssess) ...[
                  const SizedBox(height: AppSpacing.m),
                  FilledButton(
                    onPressed: () => context.push(AppRoutes.levelAssessment),
                    child: Text(
                      level?.assessedAt == null
                          ? l10n.levelAssessmentStart
                          : l10n.levelAssessmentRestart,
                    ),
                  ),
                ],
                const SizedBox(height: AppSpacing.l),
                Semantics(
                  header: true,
                  child: Text(
                    l10n.englishLevelManualTitle,
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  l10n.englishLevelManualHint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: AppSpacing.m),
                for (final option in EnglishLevel.values)
                  ChoiceTile(
                    caption: option.label,
                    label: englishLevelDescription(l10n, option),
                    isSelected:
                        level != null &&
                        level.isSingleLevel &&
                        level.low == option,
                    onTap: () => _select(context, ref, option),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _select(BuildContext context, WidgetRef ref, EnglishLevel option) {
    final previous = ref.read(englishLevelProvider);
    if (previous != null && previous.isSingleLevel && previous.low == option) {
      return;
    }
    final controller = ref.read(englishLevelProvider.notifier);
    controller.setManually(option);
    final l10n = AppLocalizations.of(context)!;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(l10n.englishLevelUpdated(option.label)),
          persist: false,
          action: previous == null
              ? null
              : SnackBarAction(
                  label: l10n.undo,
                  onPressed: () => controller.restore(previous),
                ),
        ),
      );
  }
}

class _CurrentLevelCard extends StatelessWidget {
  const _CurrentLevelCard({required this.level});

  final UserEnglishLevel? level;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final secondary = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final level = this.level;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.englishLevelCurrent, style: secondary),
            const SizedBox(height: AppSpacing.xs),
            Text(
              level == null
                  ? l10n.englishLevelNotSet
                  : englishLevelRangeLabel(l10n, level.low, level.high),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: AppSpacing.s),
            if (level == null)
              Text(l10n.englishLevelNotSetHint, style: secondary)
            else ...[
              Text(switch (level.source) {
                EnglishLevelSource.assessment =>
                  l10n.englishLevelSourceAssessment,
                EnglishLevelSource.manual => l10n.englishLevelSourceManual,
                EnglishLevelSource.selfAssessment =>
                  l10n.englishLevelSourceSelfAssessment,
              }, style: secondary),
              Text(englishLevelAssessedText(context, level), style: secondary),
            ],
          ],
        ),
      ),
    );
  }
}
