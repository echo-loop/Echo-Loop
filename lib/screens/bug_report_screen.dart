import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../features/auth/providers/auth_providers.dart';
import '../l10n/app_localizations.dart';
import '../providers/bug_report_provider.dart';
import '../providers/package_info_provider.dart';
import '../services/app_logger.dart';
import '../services/bug_report.dart';
import '../services/device_diagnostics_service.dart';

class BugReportScreen extends ConsumerStatefulWidget {
  const BugReportScreen({super.key});
  @override
  ConsumerState<BugReportScreen> createState() => _BugReportScreenState();
}

class _BugReportScreenState extends ConsumerState<BugReportScreen> {
  late final TextEditingController _text;
  late final List<ReportAttachment> _files;
  bool _picking = false;
  @override
  void initState() {
    super.initState();
    final report = ref.read(bugReportProvider.notifier);
    _text = TextEditingController(text: report.description);
    _files = [...report.files];
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick(FileType type) async {
    setState(() => _picking = true);
    try {
      final result = await FilePicker.platform.pickFiles(
        allowMultiple: true,
        type: type,
      );
      if (result == null || !mounted) return;
      final byPath = {for (final file in _files) file.path: file};
      for (final file in result.files) {
        final path = file.path;
        if (path == null || path.isEmpty) throw const FormatException();
        byPath[path] = (
          name: file.name.trim().isEmpty ? p.basename(path) : file.name,
          path: path,
        );
      }
      if (byPath.length > 10) throw const FormatException();
      var bytes = 0;
      for (final file in byPath.values) {
        bytes += await File(file.path).length();
        if (bytes > 100 * 1024 * 1024) throw const FormatException();
      }
      if (mounted) {
        setState(() {
          _files
            ..clear()
            ..addAll(byPath.values);
        });
      }
    } catch (error) {
      AppLogger.log('BugReport', '添加附件失败 ${error.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.bugInvalid)),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _submit() async {
    final messenger = ScaffoldMessenger.of(context);
    final strings = AppLocalizations.of(context)!;
    final info = ref.read(packageInfoProvider);
    FocusScope.of(context).unfocus();
    final ok = await ref
        .read(bugReportProvider.notifier)
        .submit(
          _text.text.trim(),
          _files,
          const DeviceDiagnosticsService().buildReportHeader(
            context,
            title:
                'Echo Loop ${info.version}+${info.buildNumber} · ${Platform.operatingSystem}',
          ),
        );
    if (messenger.mounted) {
      messenger.showSnackBar(
        SnackBar(content: Text(ok ? strings.bugSuccess : strings.bugFailed)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final loggedIn = ref.watch(isAuthenticatedProvider);
    final report = ref.watch(bugReportProvider);
    ref.listen(bugReportProvider, (previous, next) {
      if (next.phase == ReportPhase.idle) {
        _text.clear();
        setState(_files.clear);
      }
    });
    final status = switch (report.phase) {
      ReportPhase.packing || ReportPhase.confirming => l.bugSubmitting,
      ReportPhase.uploading =>
        '${l.bugSubmitting} ${(report.progress * 100).floor()}%',
      _ => null,
    };
    final enabled = status == null && !_picking;
    return Scaffold(
      appBar: AppBar(title: Text(l.bugReport)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            TextField(
              controller: _text,
              enabled: enabled,
              minLines: 5,
              maxLines: 10,
              maxLength: 3000,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: l.bugHint,
                border: const OutlineInputBorder(),
              ),
            ),
            for (final file in _files)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.insert_drive_file_outlined),
                title: Text(file.name, overflow: TextOverflow.ellipsis),
                trailing: IconButton(
                  tooltip: MaterialLocalizations.of(context)
                      .deleteButtonTooltip,
                  icon: const Icon(Icons.close),
                  onPressed: enabled
                      ? () => setState(() => _files.remove(file))
                      : null,
                ),
              ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: enabled ? () => _pick(FileType.any) : null,
                    icon: const Icon(Icons.attach_file),
                    label: Text(l.bugAdd),
                  ),
                ),
                if (Platform.isIOS || Platform.isAndroid)
                  IconButton(
                    onPressed: enabled ? () => _pick(FileType.media) : null,
                    tooltip: l.bugAdd,
                    icon: const Icon(Icons.photo_library_outlined),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(l.bugPrivacy, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 24),
            if (status != null) ...[
              Text(status),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: report.phase == ReportPhase.uploading
                    ? report.progress
                    : null,
              ),
            ] else ...[
              if (report.phase == ReportPhase.failed)
                Text(
                  l.bugFailed,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton(
                onPressed: enabled && loggedIn && _text.text.trim().isNotEmpty
                    ? _submit
                    : null,
                child: Text(loggedIn ? l.bugSubmit : l.bugLogin),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
