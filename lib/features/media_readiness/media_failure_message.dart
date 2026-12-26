import '../../l10n/app_localizations.dart';
import '../cloud_drive/cloud_failure.dart';
import '../audio_import/audio_import_models.dart';
import '../community_collections/download/community_download_notifier.dart';

/// 下载中的说明，已知进度时带百分比。占位页与播放提示共用，保证两处一致。
String mediaDownloadingText(AppLocalizations l10n, double? progress) {
  if (progress == null) return l10n.audioDownloadInProgress;
  final percent = (progress * 100).clamp(0, 100).round();
  return '${l10n.audioDownloadInProgress} $percent%';
}

/// 把下载错误映射为面向用户的补充说明；无法归类时返回 null（只显示通用失败文案）。
String? mediaFailureDetail(AppLocalizations l10n, Object error) {
  if (error is CloudFailure) {
    return switch (error) {
      CloudFailure.accountChanged => l10n.cloudAccountChanged,
      CloudFailure.network => l10n.cloudNetwork,
      CloudFailure.rateLimited => l10n.cloudRateLimited,
      CloudFailure.missingFolder => l10n.audioFileNotFound,
      _ => null,
    };
  }
  if (error is CommunityFileUnavailable) return l10n.communityFileUnavailable;
  if (error is! AudioImportException) return null;
  return switch (error.code) {
    AudioImportFailureCode.invalidUrl ||
    AudioImportFailureCode.unsupportedScheme ||
    AudioImportFailureCode.unsupportedFormat ||
    AudioImportFailureCode.notAudio => l10n.audioUrlUnsupported,
    AudioImportFailureCode.network => l10n.downloadErrorNetwork,
    AudioImportFailureCode.storage => l10n.downloadErrorStorage,
    AudioImportFailureCode.duplicate => error.message,
    AudioImportFailureCode.canceled => l10n.cancel,
    AudioImportFailureCode.unknown =>
      error.message.isEmpty ? null : error.message,
  };
}
