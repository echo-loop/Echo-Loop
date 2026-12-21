import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/app_localizations.dart';
import '../models/app_update_info.dart';
import '../providers/app_update_provider.dart';
import '../services/app_update_launcher.dart';
import '../widgets/app_update_dialog.dart';

Future<void> checkForAppUpdate(BuildContext context, WidgetRef ref) async {
  if (ref.read(appUpdateProvider) is AppUpdateChecking) return;
  final l10n = AppLocalizations.of(context)!;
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
