// 管理字幕底部弹窗
//
// 提供本地上传、AI 转录和删除字幕三种操作。
// AI 转录在后台运行，弹窗关闭后任务继续。
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:universal_io/io.dart';
import 'package:echo_loop/widgets/common/svg_action_icon.dart';

import '../analytics/models/event_names.dart';
import '../features/auth/providers/auth_providers.dart';
import '../features/auth/sign_in_required_dialog.dart';
import '../features/subscription/models/ai_quota_rejection.dart';
import '../features/subscription/models/premium_feature.dart';
import '../features/cloud_drive/cloud_subtitles.dart';
import '../features/podcast/podcast_transcript_downloader.dart';
import '../features/subscription/widgets/ai_quota_exceeded_dialog.dart';
import '../features/remote_config/remote_config_providers.dart';
import '../features/usage/usage_event.dart';
import '../features/usage/usage_providers.dart';
import '../models/audio_item.dart';
import '../database/providers.dart';
import '../providers/audio_library_provider.dart';
import '../providers/favorite_sentence_lifecycle_provider.dart';
import '../providers/audio_sentences_provider.dart';
import '../providers/learning_progress_provider.dart';
import '../providers/learning_settings_provider.dart';
import '../providers/listening_practice/listening_practice_provider.dart';
import '../providers/settings_provider.dart';
import '../providers/transcription_task_provider.dart';
import 'dialogs/podcast_transcript_reminder_dialog.dart';
import '../l10n/app_localizations.dart';
import '../router/app_router.dart';
import '../services/app_logger.dart';
import '../services/subtitle_parser.dart';
import '../theme/app_theme.dart';
import '../utils/media_duration.dart';
import '../utils/file_size.dart';
import '../utils/transcript_picker.dart';

/// 字幕操作选项
enum _SubtitleAction { remoteDownload, localUpload, aiTranscription }

/// 内联错误提示的种类（决定图标和标题，文案外部传入）。
enum _UploadErrorKind {
  unsupportedFormat,
  formatInvalid,
  empty,
  download,
  generic,
}

/// 内联错误条的数据载体。
class _InlineError {
  final _UploadErrorKind kind;
  final String message;
  const _InlineError(this.kind, this.message);
}

class _AudioDiagnosticInfo {
  const _AudioDiagnosticInfo({
    required this.fileSizeText,
    required this.durationText,
  });

  final String fileSizeText;
  final String durationText;
}

/// 管理字幕底部弹窗
///
/// 遵循 EditTagMembershipSheet 布局模式：
/// SafeArea > Padding > Column(mainAxisSize.min)
class ManageSubtitlesSheet extends ConsumerStatefulWidget {
  /// 要管理字幕的音频项
  final AudioItem audioItem;

  /// 字幕内容选择器。
  ///
  /// 生产环境使用系统文件选择器；测试可注入失败或固定内容，避免依赖平台 channel。
  final Future<TranscriptDecodeResult?> Function()? transcriptContentPicker;

  const ManageSubtitlesSheet({
    super.key,
    required this.audioItem,
    this.transcriptContentPicker,
  });

  @override
  ConsumerState<ManageSubtitlesSheet> createState() =>
      _ManageSubtitlesSheetState();
}

class _ManageSubtitlesSheetState extends ConsumerState<ManageSubtitlesSheet> {
  /// 网盘优先导入同名字幕，其他来源保持原有默认选项。
  _SubtitleAction _selectedAction = _SubtitleAction.aiTranscription;
  String _selectedLanguage = 'en';

  /// 远程字幕下载进行中（防重复点击，并在按钮上显示加载态）。
  bool _isDownloadingSubtitle = false;

  /// AI 转录「自动合并短句」开关，初值取自设置（记住上次选择），默认关闭。
  bool _autoMergeShortSentences = false;

  /// 是否刚打开弹窗（用于首帧跳过残留终态的渲染）
  bool _initialClear = true;

  /// 本地上传失败时的内联错误（null 表示无错误）。
  /// 用 sheet 内联卡片而非 SnackBar，是为了规避 modal bottom sheet 内 SnackBar 被遮挡的问题。
  _InlineError? _error;
  Timer? _errorClearTimer;

  /// 防止本地门禁与后端 402 同时抵达时叠加额度提示。
  bool _isShowingAiQuotaDialog = false;

  @override
  void initState() {
    super.initState();
    if (widget.audioItem.hasCloudSubtitle) {
      _selectedAction = _SubtitleAction.remoteDownload;
    }
    // 取上次记住的「自动合并短句」选择作为默认值
    _autoMergeShortSentences = ref
        .read(appSettingsProvider)
        .aiTranscriptionAutoMergeEnabled;
    // 打开弹窗时异步清除之前的失败/空结果状态
    final taskState = ref.read(
      transcriptionTaskManagerProvider,
    )[widget.audioItem.id];
    if (taskState is TranscriptionFailed ||
        taskState is TranscriptionEmptyResult) {
      Future(() {
        if (!mounted) return;
        ref
            .read(transcriptionTaskManagerProvider.notifier)
            .clearState(widget.audioItem.id);
        _initialClear = false;
      });
    } else {
      _initialClear = false;
    }
  }

  @override
  void dispose() {
    _errorClearTimer?.cancel();
    super.dispose();
  }

  /// 显示内联错误条，12 秒后自动消失。重复触发会重置倒计时。
  ///
  /// 文件系统异常通常包含路径、errno 和平台返回信息，保留更长时间方便用户截图
  /// 或打开日志页导出。
  void _showInlineError(_InlineError err) {
    _errorClearTimer?.cancel();
    setState(() => _error = err);
    _errorClearTimer = Timer(const Duration(seconds: 12), () {
      if (!mounted) return;
      setState(() => _error = null);
    });
  }

  void _dismissInlineError() {
    _errorClearTimer?.cancel();
    setState(() => _error = null);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);

    // 监听音频项变化以刷新 UI
    final audioItem =
        ref.watch(
          audioLibraryProvider.select(
            (s) => s.audioItems
                .where((i) => i.id == widget.audioItem.id)
                .firstOrNull,
          ),
        ) ??
        widget.audioItem;

    // 监听转录任务状态
    var taskState =
        ref.watch(
          transcriptionTaskManagerProvider.select((map) => map[audioItem.id]),
        ) ??
        const TranscriptionIdle();

    // 首帧跳过残留的终态，避免闪现旧状态 UI
    if (_initialClear &&
        (taskState is TranscriptionFailed ||
            taskState is TranscriptionEmptyResult)) {
      taskState = const TranscriptionIdle();
    }

    // 是否有进行中的任务
    final isTaskActive =
        taskState is TranscriptionHashing ||
        taskState is TranscriptionCompressing ||
        taskState is TranscriptionUploading ||
        taskState is TranscriptionProcessing;

    // 转录完成后自动关闭弹窗
    ref.listen(
      transcriptionTaskManagerProvider.select((map) => map[audioItem.id]),
      (prev, next) {
        if (next is TranscriptionCompleted) {
          // 短暂显示完成状态后关闭
          Future.delayed(const Duration(milliseconds: 800), () {
            if (!mounted || !context.mounted) return;
            ref
                .read(transcriptionTaskManagerProvider.notifier)
                .clearState(audioItem.id);
            Navigator.pop(context);
          });
        } else if (next is TranscriptionQuotaExceeded) {
          // 本月免费额度用尽：清状态后由用户决定是否进入订阅页。
          ref
              .read(transcriptionTaskManagerProvider.notifier)
              .clearState(audioItem.id);
          if (mounted && context.mounted) {
            unawaited(
              _showAiTranscriptionQuotaDialog(
                reason: next.reason,
                rejection: next.rejection,
              ),
            );
          }
        }
      },
    );

    final content = SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(0, AppSpacing.m, 0, AppSpacing.s),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 拖动手柄
              Center(
                child: Container(
                  width: 32,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: AppSpacing.m),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.outlineVariant,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              // 标题行 + 编辑/删除按钮
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.manageSubtitles,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    // 编辑与删除仅在已有字幕且没有进行中的转录任务时显示。
                    if (audioItem.hasTranscript && !isTaskActive) ...[
                      TextButton.icon(
                        onPressed: () =>
                            _openSubtitleEditor(context, audioItem),
                        icon: const SvgActionIcon(
                          assetName: 'assets/icon/edit.svg',
                          size: 20,
                        ),
                        label: Text(l10n.editSubtitles),
                        style: TextButton.styleFrom(
                          foregroundColor: theme.colorScheme.onSurfaceVariant,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                      Tooltip(
                        message: l10n.deleteSubtitle,
                        child: IconButton(
                          onPressed: () =>
                              _handleDeleteSubtitle(context, audioItem),
                          icon: const SvgActionIcon(
                            assetName: 'assets/icon/trash-bin.svg',
                            size: 20,
                          ),
                          color: theme.colorScheme.onSurfaceVariant,
                          visualDensity: VisualDensity.compact,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.m),
              // 内联错误提示（淡入 + 上滑，sheet 高度平滑变化；5 秒自动消失）
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  switchInCurve: Curves.easeOutCubic,
                  switchOutCurve: Curves.easeInCubic,
                  transitionBuilder: (child, anim) => FadeTransition(
                    opacity: anim,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, -0.08),
                        end: Offset.zero,
                      ).animate(anim),
                      child: child,
                    ),
                  ),
                  child: _error == null
                      ? const SizedBox(
                          key: ValueKey('no-err'),
                          width: double.infinity,
                        )
                      : Padding(
                          key: ValueKey(_error!.message),
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.m,
                            0,
                            AppSpacing.m,
                            AppSpacing.s,
                          ),
                          child: _buildInlineErrorCard(theme, l10n, _error!),
                        ),
                ),
              ),
              // 进度模式 或 选择模式
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: isTaskActive || taskState is TranscriptionCompleted
                    ? _buildProgressView(l10n, theme, taskState)
                    : taskState is TranscriptionFailed
                    ? _buildErrorView(l10n, theme, taskState, audioItem)
                    : taskState is TranscriptionEmptyResult
                    ? _buildEmptyResultView(l10n, theme)
                    : _buildRadioOptions(l10n, theme, audioItem),
              ),
              const SizedBox(height: AppSpacing.m),
              // 操作按钮（进度模式下隐藏）
              if (!isTaskActive && taskState is! TranscriptionCompleted)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
                  child: SizedBox(
                    width: double.infinity,
                    child: _buildActionButton(l10n, audioItem, taskState),
                  ),
                ),
              const SizedBox(height: AppSpacing.s),
            ],
          ),
        ),
      ),
    );
    return content;
  }

  /// 关闭管理弹窗后打开字幕编辑器，与音频菜单的编辑入口保持一致。
  void _openSubtitleEditor(BuildContext context, AudioItem audioItem) {
    final router = GoRouter.of(context);
    Navigator.pop(context);
    router.push(AppRoutes.subtitleEditor(audioItem.id), extra: audioItem);
  }

  /// 构建进度视图（带圆角背景卡片 + 圆形图标容器）
  Widget _buildProgressView(
    AppLocalizations l10n,
    ThemeData theme,
    TranscriptionTaskState taskState,
  ) {
    final Widget icon;
    final String text;
    final Color iconColor;

    if (taskState is TranscriptionCompleted) {
      icon = const SvgActionIcon(
        assetName: 'assets/icon/check-circle-3.svg',
        size: 28,
      );
      text = l10n.transcriptionComplete;
      iconColor = Colors.green;
    } else if (taskState is TranscriptionHashing) {
      icon = const Icon(Icons.fingerprint, size: 28);
      text = l10n.transcriptionUploading; // 对用户统一显示"上传中"
      iconColor = theme.colorScheme.primary;
    } else if (taskState is TranscriptionCompressing) {
      icon = const Icon(Icons.compress, size: 28);
      text = l10n.transcriptionCompressing;
      iconColor = theme.colorScheme.primary;
    } else if (taskState is TranscriptionUploading) {
      icon = const Icon(Icons.cloud_upload, size: 28);
      text = l10n.transcriptionUploading;
      iconColor = theme.colorScheme.primary;
    } else {
      icon = const Icon(Icons.auto_awesome, size: 28);
      text = l10n.transcriptionProcessing;
      iconColor = theme.colorScheme.primary;
    }

    final isCompleted = taskState is TranscriptionCompleted;

    return Padding(
      key: const ValueKey('progress'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
        decoration: BoxDecoration(
          color: isCompleted
              ? Colors.green.withValues(alpha: 0.08)
              : theme.colorScheme.primaryContainer.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: iconColor.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: IconTheme(
                data: IconThemeData(size: 28, color: iconColor),
                child: icon,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              text,
              style: theme.textTheme.titleSmall?.copyWith(
                color: iconColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (!isCompleted) ...[
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: AppSpacing.l),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: taskState is TranscriptionUploading
                        ? taskState.progress
                        : null,
                    minHeight: 4,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 构建错误视图（带圆角背景卡片 + 圆形图标容器）
  Widget _buildErrorView(
    AppLocalizations l10n,
    ThemeData theme,
    TranscriptionFailed taskState,
    AudioItem audioItem,
  ) {
    return Padding(
      key: const ValueKey('error'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
        decoration: BoxDecoration(
          color: theme.colorScheme.errorContainer.withValues(alpha: 0.3),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: theme.colorScheme.error.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline,
                size: 28,
                color: theme.colorScheme.error,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.transcriptionFailed,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
              child: Text(
                _localizedErrorMessage(l10n, taskState.message),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 将错误码转换为本地化的用户友好提示
  String _localizedErrorMessage(AppLocalizations l10n, String code) {
    return switch (code) {
      'connection' => l10n.transcriptionErrorConnection,
      'timeout' => l10n.transcriptionErrorTimeout,
      'server' => l10n.transcriptionErrorServer,
      'compression' => l10n.transcriptionErrorCompression,
      'fileTooLarge' => l10n.transcriptionErrorFileTooLarge(25),
      'compressedFileTooLarge' => l10n.transcriptionErrorCompressedFileTooLarge,
      'audioNotFound' => l10n.transcriptionErrorAudioNotFound,
      'audioExpired' => l10n.transcriptionErrorAudioExpired,
      'requestInvalid' => l10n.transcriptionErrorRequestInvalid,
      'apiDeprecated' => l10n.transcriptionErrorApiDeprecated,
      _ => l10n.transcriptionErrorUnknown,
    };
  }

  /// 构建空转录结果视图（音频无人声）
  /// 上传失败的内联错误条。
  ///
  /// 使用紧凑单行样式，避免占用底部弹窗过多垂直空间。
  Widget _buildInlineErrorCard(
    ThemeData theme,
    AppLocalizations l10n,
    _InlineError err,
  ) {
    final colorScheme = theme.colorScheme;
    final accent = colorScheme.error; // 红色错误风格，提高可见性

    final (IconData icon, String title) = switch (err.kind) {
      _UploadErrorKind.unsupportedFormat => (
        Icons.extension_off_outlined,
        l10n.subtitleErrorUnsupportedTitle,
      ),
      _UploadErrorKind.formatInvalid => (
        Icons.description_outlined,
        l10n.subtitleErrorInvalidTitle,
      ),
      _UploadErrorKind.empty => (
        Icons.inbox_outlined,
        l10n.subtitleErrorEmptyTitle,
      ),
      _UploadErrorKind.download => (
        Icons.cloud_off_outlined,
        l10n.downloadSubtitleFailed,
      ),
      _UploadErrorKind.generic => (
        Icons.error_outline,
        l10n.subtitleErrorGenericTitle,
      ),
    };

    return Semantics(
      liveRegion: true,
      container: true,
      label: err.message.isEmpty ? title : '$title. ${err.message}',
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
        decoration: BoxDecoration(
          color: colorScheme.errorContainer.withValues(alpha: 0.32),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: colorScheme.error.withValues(alpha: 0.55),
            width: 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(icon, size: 17, color: accent),
            ),
            const SizedBox(width: AppSpacing.s),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: title,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    if (err.message.isNotEmpty)
                      TextSpan(text: ' · ${err.message}'),
                  ],
                ),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.error,
                  height: 1.25,
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: IconButton(
                onPressed: _dismissInlineError,
                icon: const Icon(Icons.close, size: 18),
                color: colorScheme.error,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 28,
                  height: 28,
                ),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyResultView(AppLocalizations l10n, ThemeData theme) {
    return Padding(
      key: const ValueKey('empty-result'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.l),
        decoration: BoxDecoration(
          color: Colors.orange.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: 0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.hearing_disabled,
                size: 28,
                color: Colors.orange,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              l10n.transcriptionEmptyResult,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
              child: Text(
                l10n.transcriptionEmptyResultHint,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildRadioOptions(
    AppLocalizations l10n,
    ThemeData theme,
    AudioItem audioItem,
  ) {
    return Padding(
      key: const ValueKey('options'),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 网盘或播客已提供字幕：排在最前，直接下载入库。
          if (_hasRemoteTranscript(audioItem)) ...[
            _buildOptionTile(
              theme: theme,
              icon: Icons.closed_caption_outlined,
              title: audioItem.hasCloudSubtitle
                  ? l10n.importCloudSubtitle
                  : l10n.downloadPodcastSubtitle,
              subtitle: audioItem.hasCloudSubtitle
                  ? audioItem.podcastTranscriptFormat!.toUpperCase()
                  : l10n.downloadPodcastSubtitleSubtitle,
              selected: _selectedAction == _SubtitleAction.remoteDownload,
              onTap: () => setState(
                () => _selectedAction = _SubtitleAction.remoteDownload,
              ),
            ),
            const SizedBox(height: AppSpacing.s),
          ],
          // 排序：AI 转录（推荐默认）→ 本地上传（进阶手动）。
          _buildOptionTile(
            theme: theme,
            icon: Icons.auto_awesome_outlined,
            title: l10n.aiTranscription,
            subtitle: l10n.aiTranscriptionSubtitle,
            selected: _selectedAction == _SubtitleAction.aiTranscription,
            onTap: () => setState(
              () => _selectedAction = _SubtitleAction.aiTranscription,
            ),
          ),
          // AI 转录语言选择（动画展开/收起）
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: _selectedAction == _SubtitleAction.aiTranscription
                ? _buildLanguageSelector(l10n, theme, audioItem)
                : const SizedBox(width: double.infinity, height: 0),
          ),
          const SizedBox(height: AppSpacing.s),

          // 本地上传（手动导入已有字幕文件）
          _buildOptionTile(
            theme: theme,
            icon: Icons.folder_open_outlined,
            title: l10n.localUpload,
            selected: _selectedAction == _SubtitleAction.localUpload,
            onTap: () =>
                setState(() => _selectedAction = _SubtitleAction.localUpload),
          ),
        ],
      ),
    );
  }

  /// 构建语言选择区域（浅色背景圆角容器）
  Widget _buildLanguageSelector(
    AppLocalizations l10n,
    ThemeData theme,
    AudioItem audioItem,
  ) {
    final colorScheme = theme.colorScheme;
    final currentLabel = _selectedLanguage == 'auto'
        ? l10n.languageAutoDetect
        : l10n.languageEnglish;
    return Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s, left: 4, right: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 单行：标签在左（带语言图标），可点击的语言胶囊靠右
          Row(
            children: [
              Icon(
                Icons.translate_rounded,
                size: 18,
                color: colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: AppSpacing.s),
              Expanded(
                child: Text(
                  l10n.selectLanguage,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurface,
                    fontWeight: FontWeight.w500,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: AppSpacing.s),
              // 语言胶囊：填充主色调，呼应选中的 AI 转录卡片
              PopupMenuButton<String>(
                initialValue: _selectedLanguage,
                tooltip: '',
                position: PopupMenuPosition.under,
                offset: const Offset(0, 4),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                onSelected: (value) =>
                    setState(() => _selectedLanguage = value),
                padding: EdgeInsets.zero,
                itemBuilder: (context) => [
                  _buildLanguageMenuItem('en', l10n.languageEnglish, theme),
                  _buildLanguageMenuItem(
                    'auto',
                    l10n.languageAutoDetect,
                    theme,
                  ),
                ],
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        currentLabel,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: colorScheme.onSurface,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.unfold_more_rounded,
                        size: 18,
                        color: colorScheme.primary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpacing.s),
          _buildAutoMergeToggle(l10n, theme),
        ],
      ),
    );
  }

  /// 「自动合并短句」开关行，透传给后端作为转录合并选项。
  Widget _buildAutoMergeToggle(AppLocalizations l10n, ThemeData theme) {
    final colorScheme = theme.colorScheme;
    return Row(
      children: [
        Icon(
          Icons.compress_rounded,
          size: 18,
          color: colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: AppSpacing.s),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                l10n.autoMergeShortSentences,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: AppSpacing.s),
              // 提示占剩余宽度，过长时截断，保证标题始终完整显示
              Flexible(
                child: Text(
                  l10n.autoMergeShortSentencesHint,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colorScheme.onSurfaceVariant.withValues(alpha: 0.75),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.s),
        Switch.adaptive(
          value: _autoMergeShortSentences,
          onChanged: (value) {
            setState(() => _autoMergeShortSentences = value);
            ref
                .read(appSettingsProvider.notifier)
                .setAiTranscriptionAutoMergeEnabled(value);
          },
        ),
      ],
    );
  }

  /// 构建语言下拉菜单项（选中项前置勾选标记）
  PopupMenuItem<String> _buildLanguageMenuItem(
    String value,
    String label,
    ThemeData theme,
  ) {
    final selected = _selectedLanguage == value;
    return PopupMenuItem<String>(
      value: value,
      child: Row(
        children: [
          SizedBox(
            width: 24,
            child: selected
                ? Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: theme.colorScheme.primary,
                  )
                : null,
          ),
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }

  /// 构建选项卡片（带图标 + 选中态边框高亮）
  Widget _buildOptionTile({
    required ThemeData theme,
    required IconData icon,
    required String title,
    String? subtitle,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final colorScheme = theme.colorScheme;
    return Material(
      color: selected
          ? colorScheme.primaryContainer.withValues(alpha: 0.3)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: selected
                  ? colorScheme.primary
                  : colorScheme.outlineVariant,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              // 图标容器
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: selected
                      ? colorScheme.primary.withValues(alpha: 0.12)
                      : colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  size: 18,
                  color: selected
                      ? colorScheme.primary
                      : colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              // 文字内容
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.normal,
                        color: selected
                            ? colorScheme.onSurface
                            : colorScheme.onSurfaceVariant,
                      ),
                    ),
                    if (subtitle != null)
                      Text(
                        subtitle,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.6,
                          ),
                          fontWeight: FontWeight.normal,
                        ),
                      ),
                  ],
                ),
              ),
              // Radio 指示器
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
                size: 22,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 是否提供了可下载的字幕（地址与格式同时存在）。
  bool _hasRemoteTranscript(AudioItem audioItem) {
    return audioItem.podcastTranscriptUrl != null &&
        audioItem.podcastTranscriptFormat != null;
  }

  /// AI 转录按钮是否禁用
  ///
  /// 当 transcriptSource==ai 且选中的语言==transcriptLanguage 时禁用
  bool _isAiDisabled(AudioItem audioItem) {
    return audioItem.transcriptSource == TranscriptSource.ai &&
        audioItem.transcriptLanguage == _selectedLanguage;
  }

  /// 操作按钮是否可用
  bool _getActionEnabled(AudioItem audioItem) {
    if (_selectedAction == _SubtitleAction.remoteDownload) {
      return _hasRemoteTranscript(audioItem);
    }
    if (_selectedAction == _SubtitleAction.localUpload) return true;
    // 同语言已完成 AI 转录时禁用。
    return !_isAiDisabled(audioItem);
  }

  Widget _buildActionButton(
    AppLocalizations l10n,
    AudioItem audioItem,
    TranscriptionTaskState taskState,
  ) {
    final enabled =
        taskState is TranscriptionFailed ||
        taskState is TranscriptionEmptyResult ||
        _getActionEnabled(audioItem);
    final label =
        taskState is TranscriptionFailed ||
            taskState is TranscriptionEmptyResult
        ? l10n.retryTranscription
        : _selectedAction == _SubtitleAction.remoteDownload
        ? l10n.downloadSubtitle
        : _selectedAction == _SubtitleAction.localUpload
        ? l10n.uploadTranscript
        : _selectedAction == _SubtitleAction.aiTranscription &&
              _isAiDisabled(audioItem)
        ? l10n.alreadyTranscribedWithOption
        : l10n.startTranscription;

    final downloading = _isDownloadingSubtitle;
    final button = FilledButton(
      onPressed: enabled && !downloading
          ? () => _handleAction(context, audioItem)
          : null,
      child: downloading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Text(label),
    );

    return button;
  }

  /// 处理操作按钮点击
  Future<void> _handleAction(BuildContext context, AudioItem audioItem) async {
    switch (_selectedAction) {
      case _SubtitleAction.remoteDownload:
        await _handleRemoteDownload(context, audioItem);
      case _SubtitleAction.localUpload:
        await _handleLocalUpload(context, audioItem);
      case _SubtitleAction.aiTranscription:
        await _handleAiTranscription(context, audioItem);
    }
  }

  /// 下载网盘或播客提供的字幕，并以本地字幕主干入库。
  ///
  /// 已有字幕时先弹覆盖确认。任何失败（网络、非 2xx、空字幕、解析错误）都以内联错误
  /// 提示，且不写入数据库，原有字幕保持不变。
  Future<void> _handleRemoteDownload(
    BuildContext context,
    AudioItem audioItem,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final url = audioItem.podcastTranscriptUrl;
    final format = audioItem.podcastTranscriptFormat;
    if (url == null || format == null || _isDownloadingSubtitle) return;

    if (audioItem.hasTranscript) {
      final confirmed = await _confirmOverwriteSubtitle(context);
      if (!confirmed || !mounted) return;
    }

    // 播客字幕质量参差不齐：首次下载前提醒一次，之后不再打扰。
    if (!audioItem.hasCloudSubtitle &&
        !ref.read(learningSettingsProvider).podcastTranscriptReminderShown) {
      if (!context.mounted) return;
      await showPodcastTranscriptReminderDialog(context);
      if (!mounted) return;
      await ref
          .read(learningSettingsProvider.notifier)
          .markPodcastTranscriptReminderShown();
      if (!mounted) return;
    }

    setState(() {
      _isDownloadingSubtitle = true;
      _error = null;
    });
    try {
      AppLogger.log('SubtitleDownload', '开始下载字幕 条目=${audioItem.id} 格式=$format');
      final text = audioItem.hasCloudSubtitle
          ? await ref
                .read(cloudSubtitlesProvider)
                .download(Uri.parse(url), format)
          : await ref
                .read(podcastTranscriptDownloaderProvider)
                .download(url, format: format);
      if (!mounted) return;
      // 解析后无句子视为空字幕，不入库。
      final sentences = await parseSupportedSubtitle(text, ext: format);
      if (!mounted) return;
      if (sentences.isEmpty) {
        throw const SubtitleParseException(SubtitleParseErrorKind.empty);
      }
      final latest = ref
          .read(audioLibraryProvider.notifier)
          .getItemById(audioItem.id);
      if (audioItem.hasCloudSubtitle &&
          (latest == null ||
              latest.podcastTranscriptUrl != url ||
              (!audioItem.hasTranscript && latest.hasTranscript))) {
        throw StateError('字幕状态已变更');
      }
      await importLocalSubtitle(
        ref,
        latest ?? audioItem,
        text: text,
        ext: format,
      );
      if (!mounted) return;
      ref.invalidate(audioSentencesProvider(audioItem.id));
      AppLogger.log(
        'SubtitleDownload',
        '字幕入库完成 条目=${audioItem.id} 句数=${sentences.length}',
      );
      if (context.mounted) Navigator.pop(context);
    } on SubtitleParseException catch (e) {
      AppLogger.log(
        'SubtitleDownload',
        '字幕解析失败 条目=${audioItem.id} 类型=${e.kind}',
      );
      if (!mounted) return;
      _showInlineError(_inlineErrorFromParseException(l10n, e));
    } catch (e, st) {
      if (audioItem.hasCloudSubtitle) {
        AppLogger.log(
          'CloudDrive',
          '字幕导入失败 条目=${audioItem.id} 类型=${e.runtimeType}',
        );
        if (mounted) {
          _showInlineError(const _InlineError(_UploadErrorKind.download, ''));
        }
        return;
      }
      AppLogger.log(
        'SubtitleDownload',
        'failed audioId=${audioItem.id} errorType=${e.runtimeType} error=$e',
      );
      AppLogger.log('SubtitleDownload', st.toString());
      if (!mounted) return;
      _showInlineError(
        _InlineError(
          _UploadErrorKind.generic,
          '${l10n.downloadSubtitleFailed}: $e',
        ),
      );
    } finally {
      if (mounted) setState(() => _isDownloadingSubtitle = false);
    }
  }

  /// 把字幕解析异常映射为内联错误（种类决定图标，文案由 l10n 生成）。
  _InlineError _inlineErrorFromParseException(
    AppLocalizations l10n,
    SubtitleParseException e,
  ) {
    final kind = switch (e.kind) {
      SubtitleParseErrorKind.unsupportedFormat =>
        _UploadErrorKind.unsupportedFormat,
      SubtitleParseErrorKind.formatInvalid => _UploadErrorKind.formatInvalid,
      SubtitleParseErrorKind.empty => _UploadErrorKind.empty,
    };
    return _InlineError(kind, subtitleParseErrorMessage(l10n, e));
  }

  /// 已有字幕时的覆盖确认，返回用户是否确认覆盖。
  Future<bool> _confirmOverwriteSubtitle(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.overwriteExistingSubtitle),
        content: Text(l10n.overwriteExistingSubtitleMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.overwrite),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  /// 处理本地上传
  Future<void> _handleLocalUpload(
    BuildContext context,
    AudioItem audioItem,
  ) async {
    final l10n = AppLocalizations.of(context)!;

    // 已有字幕时弹出覆盖确认
    if (audioItem.hasTranscript) {
      if (!mounted) return;
      final confirmed = await showDialog<bool>(
        context: this.context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.overwriteExistingSubtitle),
          content: Text(l10n.overwriteExistingSubtitleMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.overwrite),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (confirmed != true) return;
    }

    try {
      AppLogger.log(
        'SubtitleUpload',
        'start local upload audioId=${audioItem.id} name=${audioItem.name}',
      );
      final contentPicker =
          widget.transcriptContentPicker ?? pickTranscriptContentWithMetadata;
      final transcript = await contentPicker();
      if (transcript == null) {
        AppLogger.log(
          'SubtitleUpload',
          'canceled local upload audioId=${audioItem.id}',
        );
        return;
      }
      AppLogger.log(
        'SubtitleUpload',
        'picked transcript audioId=${audioItem.id} '
            'charset=${transcript.charset} ext=${transcript.ext} '
            'chars=${transcript.text.length}',
      );

      // 按音频时长把字幕（srt/vtt/lrc）规范化为 SRT 并原子入库
      // （含统计与近似词级时间戳、来源标记）。
      await importLocalSubtitle(
        ref,
        audioItem,
        text: transcript.text,
        ext: transcript.ext,
      );
      AppLogger.log(
        'SubtitleUpload',
        'saved & updated transcript audioId=${audioItem.id}',
      );

      if (!context.mounted) return;

      ref
          .read(usageTrackerProvider)
          .record(
            UsageEvent.subtitleUploaded,
            analyticsParams: {
              EventParams.audioId: audioItem.id,
              EventParams.audioName: audioItem.name,
            },
          );
      AppLogger.log(
        'SubtitleUpload',
        'completed local upload audioId=${audioItem.id}',
      );
      if (context.mounted) Navigator.pop(context);
    } on SubtitleParseException catch (e) {
      AppLogger.log('SubtitleUpload', '字幕解析失败 条目=${audioItem.id} 类型=${e.kind}');
      if (!mounted) return;
      _showInlineError(_inlineErrorFromParseException(l10n, e));
    } catch (e, st) {
      AppLogger.log(
        'SubtitleUpload',
        'failed local upload audioId=${audioItem.id} '
            'errorType=${e.runtimeType} error=$e',
      );
      AppLogger.log('SubtitleUpload', st.toString());
      if (!mounted) return;
      _showInlineError(
        _InlineError(
          _UploadErrorKind.generic,
          '${l10n.pickTranscriptFileFailed}: $e',
        ),
      );
    }
  }

  /// 处理 AI 转录
  Future<void> _handleAiTranscription(
    BuildContext context,
    AudioItem audioItem,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final accessToken = (await ref.read(supabaseSessionProvider.future))
        ?.accessToken;
    if (!mounted || !context.mounted) return;
    if (accessToken == null || accessToken.isEmpty) {
      await _showTranscriptionSignInDialog(context);
      return;
    }
    final limits = ref.read(remoteTranscriptionLimitsProvider);

    // 检查时长限制
    if (audioItem.totalDuration > limits.maxDurationSeconds) {
      _showInlineError(
        _InlineError(
          _UploadErrorKind.generic,
          l10n.transcriptionErrorTooLong(limits.maxDurationMinutesForDisplay),
        ),
      );
      return;
    }

    // 读取文件只确认路径可用；体积判断由任务层处理，超过 25MiB 时会先压缩。
    final fullPath = await audioItem.getFullAudioPath();
    if (fullPath == null) {
      if (!mounted) return;
      _showInlineError(
        _InlineError(_UploadErrorKind.generic, l10n.audioFileNotFound),
      );
      return;
    }
    // 内容异常（损坏 / 静音）确认：用确认而非硬拦截，给用户保留继续转录入口。
    if (audioItem.contentStatus case final status?
        when status != AudioContentStatus.ok) {
      if (!context.mounted) return;
      final proceed = await _showContentStatusConfirmDialog(
        context,
        audioItem,
        status,
      );
      if (!proceed) return;
    }

    // 已有字幕时弹出覆盖确认
    if (audioItem.hasTranscript) {
      if (!context.mounted) return;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.overwriteExistingSubtitle),
          content: Text(l10n.overwriteExistingSubtitleMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.overwrite),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    // 启动后台转录任务
    ref
        .read(transcriptionTaskManagerProvider.notifier)
        .startTranscription(
          audioItem,
          _selectedLanguage,
          accessToken: accessToken,
          autoMergeShortSentences: _autoMergeShortSentences,
        );
    ref
        .read(usageTrackerProvider)
        .record(
          UsageEvent.aiTranscriptionStarted,
          analyticsParams: {
            EventParams.audioId: audioItem.id,
            EventParams.audioName: audioItem.name,
          },
        );
  }

  /// AI 转录额度用尽提示；同一时间只允许一个弹窗存在。
  Future<void> _showAiTranscriptionQuotaDialog({
    AiQuotaRejectionReason reason = AiQuotaRejectionReason.exhausted,
    AiQuotaRejection? rejection,
  }) async {
    if (_isShowingAiQuotaDialog || !mounted) return;
    _isShowingAiQuotaDialog = true;
    try {
      await showAiQuotaExceededDialog(
        context: context,
        ref: ref,
        feature: PremiumFeature.aiTranscription,
        reason: reason,
        rejection: rejection,
      );
    } finally {
      _isShowingAiQuotaDialog = false;
    }
  }

  Future<bool> _showContentStatusConfirmDialog(
    BuildContext context,
    AudioItem audioItem,
    AudioContentStatus status,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final info = await _loadAudioDiagnosticInfo(audioItem);
    if (!context.mounted) return false;
    final title = switch (status) {
      AudioContentStatus.damaged => l10n.transcriptionDamagedConfirmTitle,
      AudioContentStatus.silent => l10n.transcriptionSilentConfirmTitle,
      AudioContentStatus.ok => l10n.transcriptionSilentConfirmTitle,
    };
    final message = switch (status) {
      AudioContentStatus.damaged => l10n.transcriptionDamagedConfirmMessage,
      AudioContentStatus.silent => l10n.transcriptionSilentConfirmMessage,
      AudioContentStatus.ok => l10n.transcriptionSilentConfirmMessage,
    };

    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message),
            const SizedBox(height: 12),
            Text(l10n.transcriptionAudioFileSize(info.fileSizeText)),
            Text(l10n.transcriptionAudioDuration(info.durationText)),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.transcriptionSilentConfirmProceed),
          ),
        ],
      ),
    );
    return proceed == true;
  }

  Future<_AudioDiagnosticInfo> _loadAudioDiagnosticInfo(
    AudioItem audioItem,
  ) async {
    final l10n = AppLocalizations.of(context)!;
    final fullPath = await audioItem.getFullAudioPath();
    final fileSizeText = fullPath == null
        ? l10n.transcriptionAudioUnknown
        : await _formatExistingFileSize(fullPath, l10n);
    final durationSeconds = audioItem.totalDuration > 0
        ? audioItem.totalDuration
        : audioItem.audioPath == null
        ? 0
        : await getMediaDurationSeconds(audioItem.audioPath!);
    final durationText = durationSeconds > 0
        ? SubtitleParser.formatDuration(Duration(seconds: durationSeconds))
        : l10n.transcriptionAudioUnknown;
    return _AudioDiagnosticInfo(
      fileSizeText: fileSizeText,
      durationText: durationText,
    );
  }

  Future<String> _formatExistingFileSize(
    String fullPath,
    AppLocalizations l10n,
  ) async {
    try {
      final file = File(fullPath);
      if (!await file.exists()) return l10n.transcriptionAudioUnknown;
      return formatBytes(await file.length());
    } catch (_) {
      return l10n.transcriptionAudioUnknown;
    }
  }

  /// 展示 AI 转录登录引导弹窗。
  ///
  /// AI 转录会上传音频并访问云端转录服务，因此只允许登录用户发起；
  /// 本地上传字幕和已有本地字幕不受影响。
  Future<void> _showTranscriptionSignInDialog(BuildContext context) async {
    final l10n = AppLocalizations.of(context);
    await ensureSignedInForAction(
      context: context,
      ref: ref,
      title:
          l10n?.transcriptionSignInRequiredTitle ??
          'Sign in to use AI transcription',
      message: l10n?.transcriptionSignInRequiredMessage ?? 'AI transcription uses the cloud transcription service. Sign in to transcribe audio with AI.',
    );
  }

  /// 处理删除字幕
  Future<void> _handleDeleteSubtitle(
    BuildContext context,
    AudioItem audioItem,
  ) async {
    final l10n = AppLocalizations.of(context)!;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: Icon(
          Icons.warning_amber_rounded,
          color: Theme.of(ctx).colorScheme.error,
        ),
        title: Text(l10n.deleteSubtitleConfirm),
        content: Text(l10n.deleteSubtitleWarning),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: Text(l10n.delete),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) return;

    // 1. 删除本地字幕文件
    if (audioItem.transcriptPath != null) {
      try {
        final fullPath = await audioItem.getFullTranscriptPath();
        if (fullPath != null) {
          final file = File(fullPath);
          if (await file.exists()) {
            await file.delete();
          }
        }
      } catch (_) {
        // 文件不存在不报错
      }
    }

    // 注意：不删除后端转录记录。
    // userAudios 表按 SHA256 去重，多个用户共享同一条记录，
    // 删除后端 transcript 会影响所有共用同一音频的用户。
    // 用户重新转录时，后端 upsert 会覆盖旧记录，无需手动删除。

    // 3. 清除字幕内容列与词级时间戳
    final audioDao = ref.read(audioItemDaoProvider);
    await audioDao.updateTranscriptSrt(audioItem.id, null);
    await audioDao.updateWordTimestamps(audioItem.id, null);
    // 字幕已变更（清空）→ 失效共享字幕投影，令其按新真相源（空）重解析。
    // autoDispose 通常已在离开本页时释放该 provider，此处为显式兜底保证同步。
    ref.invalidate(audioSentencesProvider(audioItem.id));

    // 4. 更新本地数据库：清除字幕相关字段
    ref
        .read(audioLibraryProvider.notifier)
        .updateAudioItem(
          audioItem.copyWith(
            transcriptPath: null,
            transcriptSource: null,
            transcriptLanguage: null,
            sentenceCount: 0,
            wordCount: 0,
          ),
        );

    // 5. 删除该音频的所有收藏句子
    await ref
        .read(favoriteSentenceLifecycleProvider)
        .removeAllForAudio(audioItem.id);

    // 6. 重置该音频的学习进度
    // 学习进度基于句子索引/段落索引，字幕删除后这些索引失去参照；
    // 若不重置，重新导入字幕时旧断点会指向错位的句子。
    await ref
        .read(learningProgressProvider.notifier)
        .resetProgress(audioItem.id);

    // 7. 清除 listeningPracticeProvider 中缓存的句子数据
    // 字幕内容入库后 transcriptPath 恒为 null，loadAudio 去重守卫（比较 id +
    // transcriptPath）无法察觉变化，必须强制重载才能让 keepAlive 的 LP 丢弃旧句子。
    final practiceState = ref.read(listeningPracticeProvider);
    if (practiceState.currentAudioItem?.id == audioItem.id) {
      ref
          .read(listeningPracticeProvider.notifier)
          .loadAudio(
            audioItem.copyWith(
              transcriptPath: null,
              transcriptSource: null,
              transcriptLanguage: null,
              sentenceCount: 0,
              wordCount: 0,
            ),
            forceTranscriptReload: true,
          );
    }
  }
}

/// 模型档位下载状态 badge：已就绪（primaryContainer）/ 需下载（surfaceVariant）。
