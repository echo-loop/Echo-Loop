import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../features/auth/providers/auth_providers.dart';
import '../l10n/app_localizations.dart';
import '../providers/feedback_provider.dart';
import '../providers/package_info_provider.dart';
import '../services/app_logger.dart';
import '../services/feedback.dart';
import '../services/device_diagnostics_service.dart';

class FeedbackScreen extends ConsumerStatefulWidget {
  const FeedbackScreen({super.key});
  @override
  ConsumerState<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends ConsumerState<FeedbackScreen> {
  late final TextEditingController _text;
  late final List<FeedbackAttachment> _files;
  bool _picking = false;
  @override
  void initState() {
    super.initState();
    final report = ref.read(feedbackProvider.notifier);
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
      AppLogger.log('Feedback', '添加附件失败 ${error.runtimeType}');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(AppLocalizations.of(context)!.feedbackInvalid),
          ),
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
        .read(feedbackProvider.notifier)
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
        SnackBar(
          content: Text(ok ? strings.feedbackSuccess : strings.feedbackFailed),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final loggedIn = ref.watch(isAuthenticatedProvider);
    final report = ref.watch(feedbackProvider);
    ref.listen(feedbackProvider, (previous, next) {
      if (next.phase == FeedbackPhase.idle) {
        _text.clear();
        setState(_files.clear);
      }
    });
    final status = switch (report.phase) {
      FeedbackPhase.packing || FeedbackPhase.confirming => l.feedbackSubmitting,
      FeedbackPhase.uploading =>
        '${l.feedbackSubmitting} ${(report.progress * 100).floor()}%',
      _ => null,
    };
    final enabled = status == null && !_picking;
    return Scaffold(
      appBar: AppBar(title: Text(l.feedback)),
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
                hintText: l.feedbackHint,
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
                    label: Text(l.feedbackAdd),
                  ),
                ),
                if (Platform.isIOS || Platform.isAndroid)
                  IconButton(
                    onPressed: enabled ? () => _pick(FileType.media) : null,
                    tooltip: l.feedbackAdd,
                    icon: const Icon(Icons.photo_library_outlined),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              l.feedbackPrivacy,
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 24),
            if (status != null) ...[
              Text(status),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: report.phase == FeedbackPhase.uploading
                    ? report.progress
                    : null,
              ),
            ] else ...[
              if (report.phase == FeedbackPhase.failed)
                Text(
                  l.feedbackFailed,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              FilledButton(
                onPressed: enabled && loggedIn && _text.text.trim().isNotEmpty
                    ? _submit
                    : null,
                child: Text(loggedIn ? l.feedbackSubmit : l.feedbackLogin),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
