import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../l10n/app_localizations.dart';
import '../models/app_update_info.dart';
import '../providers/app_update_provider.dart';
import '../providers/developer_options_provider.dart';
import '../providers/package_info_provider.dart';
import '../services/app_update_launcher.dart';
import '../theme/app_theme.dart';
import '../widgets/app_update_dialog.dart';
import 'bug_report_screen.dart';

const _faqUrl = 'https://my.feishu.cn/docx/OPZRdXkRvoAW5Bx78LocBUdqn80';

/// Echo Loop 的帮助、版本和应用信息页面。
class AboutEchoLoopScreen extends ConsumerStatefulWidget {
  const AboutEchoLoopScreen({super.key});

  @override
  ConsumerState<AboutEchoLoopScreen> createState() =>
      _AboutEchoLoopScreenState();
}

class _AboutEchoLoopScreenState extends ConsumerState<AboutEchoLoopScreen> {
  int _devTapCount = 0;
  DateTime? _lastDevTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final updateState = ref.watch(appUpdateProvider);
    final isChecking = updateState is AppUpdateChecking;
    final packageInfo = ref.watch(packageInfoProvider);
    final buildNumber = packageInfo.buildNumber;
    final version = int.tryParse(buildNumber) == null
        ? packageInfo.version
        : '${packageInfo.version}+$buildNumber';

    return Scaffold(
      appBar: AppBar(title: Text(l10n.aboutEchoLoop)),
      body: ListView(
        padding: const EdgeInsets.all(AppSpacing.m),
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
            child: Column(
              children: [
                SvgPicture.asset(
                  'assets/icon/app-icon.svg',
                  width: 96,
                  height: 96,
                ),
                const SizedBox(height: AppSpacing.m),
                Text(
                  'Echo Loop',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ],
            ),
          ),
          _buildSection(context, l10n.helpAndSupport, [
            ListTile(
              leading: _svgIcon(context, 'assets/icon/help.svg'),
              title: const Text('FAQ'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => launchUrl(
                Uri.parse(_faqUrl),
                mode: LaunchMode.externalApplication,
              ),
            ),
            ListTile(
              leading: const Icon(Icons.bug_report_outlined),
              title: Text(l10n.bugReport),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const BugReportScreen(),
                ),
              ),
            ),
            ListTile(
              leading: _svgIcon(context, 'assets/icon/feedback.svg'),
              title: Text(l10n.writeFeedback),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => launchUrl(Uri.parse('mailto:support@echo-loop.top')),
            ),
            ListTile(
              leading: _svgIcon(context, 'assets/icon/refresh.svg'),
              title: Text(l10n.checkForUpdate),
              trailing: isChecking
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.chevron_right),
              onTap: isChecking ? null : () => _checkForUpdate(context, l10n),
            ),
          ]),
          const SizedBox(height: AppSpacing.m),
          _buildSection(context, l10n.appInformation, [
            ListTile(
              leading: _svgIcon(
                context,
                'assets/icon/documents.svg',
                preserveColors: true,
              ),
              title: Text(l10n.termsOfService),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  launchUrl(Uri.parse('https://www.echo-loop.top/terms')),
            ),
            ListTile(
              leading: _svgIcon(context, 'assets/icon/lock.svg'),
              title: Text(l10n.privacyPolicy),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  launchUrl(Uri.parse('https://www.echo-loop.top/privacy')),
            ),
            ListTile(
              leading: const SizedBox(
                width: 32,
                height: 32,
                child: Center(child: FaIcon(FontAwesomeIcons.github, size: 20)),
              ),
              title: Text(l10n.viewSourceCode),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => launchUrl(
                Uri.parse('https://github.com/echo-loop/Echo-Loop/'),
              ),
            ),
          ]),
          const SizedBox(height: AppSpacing.m),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => _handleVersionTap(context, l10n),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Center(
                child: Text(
                  kReleaseMode
                      ? 'Version $version'
                      : 'Version $version (Debug)',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSection(
    BuildContext context,
    String title,
    List<Widget> children,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.m,
            AppSpacing.s,
            AppSpacing.m,
            AppSpacing.s,
          ),
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Card(child: Column(children: _intersperseDividers(children))),
      ],
    );
  }

  List<Widget> _intersperseDividers(List<Widget> children) => [
    for (var i = 0; i < children.length; i++) ...[
      if (i > 0) const Divider(height: 1, indent: 72),
      children[i],
    ],
  ];

  Widget _svgIcon(
    BuildContext context,
    String asset, {
    bool preserveColors = false,
  }) {
    return SizedBox(
      width: 32,
      height: 32,
      child: Center(
        child: SvgPicture.asset(
          asset,
          width: 26,
          height: 26,
          colorFilter: preserveColors
              ? null
              : ColorFilter.mode(
                  Theme.of(context).colorScheme.onSurfaceVariant,
                  BlendMode.srcIn,
                ),
        ),
      ),
    );
  }

  void _handleVersionTap(BuildContext context, AppLocalizations l10n) {
    if (ref.read(showDeveloperOptionsProvider)) return;
    final now = DateTime.now();
    if (_lastDevTap != null &&
        now.difference(_lastDevTap!) > const Duration(seconds: 1)) {
      _devTapCount = 0;
    }
    _lastDevTap = now;
    _devTapCount++;
    if (_devTapCount >= 7) {
      _devTapCount = 0;
      ref.read(showDeveloperOptionsProvider.notifier).setEnabled(true);
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(l10n.developerOptionsEnabled)));
    }
  }

  Future<void> _checkForUpdate(
    BuildContext context,
    AppLocalizations l10n,
  ) async {
    final result = await ref.read(appUpdateProvider.notifier).manualCheck();
    if (!context.mounted) return;
    if (result.type == AppUpdateType.none || result.info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.info == null ? l10n.checkUpdateFailed : l10n.alreadyLatest,
          ),
        ),
      );
      return;
    }
    final downloadUrl = AppUpdate.getDownloadUrl(result.info!);
    final launcher = AppUpdateLauncher();
    showAppUpdateDialog(
      context: context,
      info: result.info!,
      isForceUpdate: result.type == AppUpdateType.forceUpdate,
      downloadUrl: downloadUrl,
      onUpdate: () =>
          launcher.launch(info: result.info!, primaryUrl: downloadUrl),
      onDismiss: () => ref.read(appUpdateProvider.notifier).dismiss(),
    );
  }
}
