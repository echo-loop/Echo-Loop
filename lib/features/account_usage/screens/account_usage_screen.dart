import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../domain/account_usage.dart';
import '../providers/account_usage_provider.dart';

class AccountUsageScreen extends ConsumerWidget {
  const AccountUsageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final usageAsync = ref.watch(accountUsageProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.usageTitle)),
      body: SafeArea(
        child: usageAsync.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, _) => _UsageLoadError(
            onRetry: () => ref.invalidate(accountUsageProvider),
          ),
          data: (usage) => usage == null
              ? const SizedBox.shrink()
              : _UsageContent(usage: usage),
        ),
      ),
    );
  }
}

class _UsageLoadError extends StatelessWidget {
  const _UsageLoadError({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    return Center(
      child: TextButton(onPressed: onRetry, child: Text(l10n.usageLoadFailed)),
    );
  }
}

class _UsageContent extends StatelessWidget {
  const _UsageContent({required this.usage});

  final AccountUsage usage;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final plan = switch (usage.plan) {
      'free' => l10n.usagePlanFree,
      'plus' => l10n.premiumTitle,
      _ => usage.plan,
    };

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.m,
            AppSpacing.m,
            AppSpacing.m,
            AppSpacing.l,
          ),
          children: [
            Card(
              elevation: 0,
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.m),
                child: Text(
                  plan,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
            if (usage.plan == 'plus') ...[
              const SizedBox(height: AppSpacing.m),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.m),
                  child: Text(
                    l10n.usagePlusDescription,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ] else if (usage.periods.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.m),
              Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (index, period) in usage.periods.indexed) ...[
                      if (index > 0)
                        const Divider(
                          height: 1,
                          indent: AppSpacing.m,
                          endIndent: AppSpacing.m,
                        ),
                      _CreditPeriodSection(period: period),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CreditPeriodSection extends StatelessWidget {
  const _CreditPeriodSection({required this.period});

  final CreditPeriodUsage period;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final resetAt = period.resetAt.toLocal();
    final resetLabel = DateFormat.MMMd(locale).add_jm().format(resetAt);
    final title = switch (period.type) {
      'daily' => l10n.usageCurrentDay,
      'weekly' => l10n.usageCurrentWeek,
      'monthly' => l10n.usageCurrentMonth,
      _ => period.type,
    };
    final progress = period.progress;
    final numberFormat = NumberFormat.decimalPattern(locale);
    final creditsUsedLabel = period.limit == null
        ? l10n.usageCreditsUsed(numberFormat.format(period.used))
        : l10n.usageCreditsUsedOfTotal(
            numberFormat.format(period.used),
            numberFormat.format(period.limit!),
          );

    final secondaryText = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );

    return Padding(
      padding: const EdgeInsets.all(AppSpacing.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpacing.s,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.s,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title, style: theme.textTheme.titleMedium),
                    ),
                    Text(creditsUsedLabel, style: secondaryText),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.m),
              Text(
                progress == null
                    ? l10n.usageUnlimited
                    : NumberFormat.percentPattern(locale).format(progress),
                style: secondaryText,
              ),
            ],
          ),
          if (progress != null)
            LinearProgressIndicator(
              value: progress,
              minHeight: 6,
              borderRadius: BorderRadius.circular(AppSpacing.xs),
              color: theme.colorScheme.primary,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          Text(l10n.usageResetsOn(resetLabel), style: secondaryText),
        ],
      ),
    );
  }
}
