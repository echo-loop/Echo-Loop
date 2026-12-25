import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:url_launcher/url_launcher.dart';

import '../features/auth/providers/auth_providers.dart';
import '../l10n/app_localizations.dart';
import '../providers/feedback_provider.dart';
import '../providers/package_info_provider.dart';
import '../services/app_logger.dart';
import '../services/feedback.dart';
import '../services/device_diagnostics_service.dart';
import '../widgets/app_toast.dart';

/// 对外公开的客服邮箱。
const _supportEmail = 'support@echo-loop.top';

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

  /// 打开系统邮件应用；设备没有可用的邮件应用时改为复制邮箱地址。
  Future<void> _openEmail() async {
    var opened = false;
    try {
      opened = await launchUrl(Uri(scheme: 'mailto', path: _supportEmail));
    } on PlatformException catch (error) {
      AppLogger.log('Feedback', '打开邮件应用异常 ${error.code}');
    }
    if (opened) return;
    AppLogger.log('Feedback', '无法打开邮件应用，改为复制邮箱地址');
    await _copyEmail();
  }

  Future<void> _copyEmail() async {
    await Clipboard.setData(const ClipboardData(text: _supportEmail));
    if (!mounted) return;
    showAppToast(
      overlayState: Overlay.of(context, rootOverlay: true),
      message: AppLocalizations.of(context)!.copied,
      icon: Icons.check,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    // 输入框与附件按钮共用浅描边，避免默认 outline 色过重。
    final softBorder = BorderSide(
      color: colors.outlineVariant.withValues(alpha: 0.6),
    );
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(16),
      borderSide: softBorder,
    );
    final secondaryTextStyle = theme.textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
    );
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
                hintStyle: TextStyle(
                  color: colors.onSurfaceVariant.withValues(alpha: 0.7),
                ),
                filled: true,
                fillColor: colors.surface,
                contentPadding: const EdgeInsets.all(16),
                enabledBorder: inputBorder,
                disabledBorder: inputBorder,
                focusedBorder: inputBorder.copyWith(
                  borderSide: BorderSide(color: colors.primary, width: 1.5),
                ),
              ),
            ),
            const SizedBox(height: 8),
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
                    style: OutlinedButton.styleFrom(
                      backgroundColor: colors.surface,
                      side: softBorder,
                    ),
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
            Text(l.feedbackPrivacy, style: secondaryTextStyle),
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
              if (report.phase == FeedbackPhase.failed) ...[
                Text(l.feedbackFailed, style: TextStyle(color: colors.error)),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: enabled && loggedIn && _text.text.trim().isNotEmpty
                    ? _submit
                    : null,
                child: Text(loggedIn ? l.feedbackSubmit : l.feedbackLogin),
              ),
            ],
            const SizedBox(height: 24),
            Text(
              l.feedbackEmailHint,
              textAlign: TextAlign.center,
              style: secondaryTextStyle,
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: TextButton.icon(
                    onPressed: _openEmail,
                    icon: const Icon(Icons.mail_outline),
                    label: const Text(_supportEmail),
                  ),
                ),
                IconButton(
                  onPressed: _copyEmail,
                  tooltip: l.copy,
                  icon: const Icon(Icons.copy_rounded, size: 18),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
