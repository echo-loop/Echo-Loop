import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/baidu_netdisk/providers/baidu_connection.dart';
import '../features/baidu_netdisk/providers/baidu_netdisk_import_tasks_provider.dart';
import '../features/baidu_netdisk/providers/baidu_netdisk_providers.dart';
import '../features/cloud_drive/cloud_failure.dart';
import '../l10n/app_localizations.dart';
import '../models/collection.dart' show CloudFolder;
import '../services/app_logger.dart';
import 'import_audio_sheet.dart';

class CloudAccountButton extends ConsumerStatefulWidget {
  const CloudAccountButton({
    super.key,
    required this.folder,
    required this.onConnected,
  });
  final CloudFolder folder;
  final Future<void> Function() onConnected;

  @override
  ConsumerState<CloudAccountButton> createState() => _CloudAccountButtonState();
}

class _CloudAccountButtonState extends ConsumerState<CloudAccountButton> {
  late final AppLifecycleListener _listener;
  bool busy = false;
  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(
      onResume: () {
        if (!busy) ref.invalidate(baiduConnectionProvider);
      },
    );
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.folder.accountId;
    if (widget.folder.provider != 'baidu' || id.isEmpty) {
      return const SizedBox.shrink();
    }
    final status = ref.watch(baiduConnectionProvider(id));
    final l = AppLocalizations.of(context)!;
    final connected = status.value?.profile != null;
    final label = connected ? l.cloudConnected : l.cloudDisconnected;
    return IconButton(
      key: const ValueKey('cloud-account'),
      tooltip: status.isLoading
          ? l.baiduNetdiskAccountTooltip
          : '${l.baiduNetdisk} · $label',
      onPressed: busy || status.isLoading
          ? null
          : () => _open(id, status.requireValue),
      icon: Stack(
        children: [
          BaiduAvatar(
            profile:
                status.value?.profile ??
                ref.watch(baiduBoundProfileProvider(id)).value,
            loading: false,
            diameter: 28,
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              key: ValueKey(
                status.isLoading
                    ? 'cloud-checking'
                    : connected
                    ? 'cloud-connected'
                    : 'cloud-disconnected',
              ),
              width: 11,
              height: 11,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: status.isLoading
                    ? Theme.of(context).colorScheme.outline
                    : connected
                    ? Colors.green
                    : Colors.red,
                border: Border.all(
                  width: 1.5,
                  color: Theme.of(context).colorScheme.surface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _open(String id, BaiduConnection status) async {
    setState(() => busy = true);
    final l = AppLocalizations.of(context)!;
    try {
      final failure = status.failure;
      if (failure == CloudFailure.authorization ||
          failure == CloudFailure.accountChanged) {
        final ok = await reconnectCloudDrive(context, expectedAccount: id);
        if (mounted && ok == true) await widget.onConnected();
        return;
      }
      final profile =
          status.profile ?? ref.read(baiduBoundProfileProvider(id)).value;
      final activeCount = failure == null
          ? ref
                .read(baiduNetdiskImportTasksProvider)
                .values
                .where((task) => task.isActive)
                .length
          : 0;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,

          title: Text(l.baiduNetdisk),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BaiduAccountDetails(profile: profile),
              const SizedBox(height: 16),
              Text(
                failure == null
                    ? l.cloudDisconnectHint
                    : cloudFailureMessage(l, failure),
              ),
              if (activeCount > 0)
                Text(l.baiduDisconnectActiveMessage(activeCount)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(l.cancel),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              style: failure == null
                  ? TextButton.styleFrom(
                      foregroundColor: Theme.of(context).colorScheme.error,
                    )
                  : null,
              child: Text(failure == null ? l.baiduNetdiskDisconnect : l.retry),
            ),
          ],
        ),
      );
      if (!mounted || confirmed != true) return;
      if (failure != null) {
        ref.invalidate(baiduConnectionProvider(id));
        return;
      }
      try {
        if (activeCount > 0) {
          ref.read(baiduNetdiskImportTasksProvider.notifier).cancelAll();
        }
        await ref.read(baiduCredentialRepositoryProvider).disconnect();
        AppLogger.log('CloudDrive', '已断开百度网盘连接');
      } catch (error) {
        AppLogger.log('CloudDrive', '断开连接失败 类型=${error.runtimeType}');
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(l.cloudDisconnectFailed)));
        }
      } finally {
        if (mounted) ref.invalidate(baiduConnectionProvider);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }
}
