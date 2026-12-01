import '../models/audio_item.dart';
import '../models/sentence.dart';
import '../models/sentence_playback_ranges.dart';
import '../services/app_logger.dart';
import 'settings_provider.dart';

/// 按设置与素材类型取句子播放范围，不记录日志，供逐句播放的热路径调用。
///
/// 播放间隔对该素材类型关闭时返回 SentencePlaybackRanges.disabled。
SentencePlaybackRanges playbackRangesFor({
  required AppSettingsState settings,
  required MediaType mediaType,
  required List<Sentence> sentences,
}) {
  if (!settings.playsGapFor(mediaType)) {
    return const SentencePlaybackRanges.disabled();
  }
  return SentencePlaybackRanges.build(sentences: sentences);
}

/// 按设置为某类素材构建句子播放范围，并在入口记录一次 ranges-built 日志。
///
/// 播放间隔关闭（总开关或该素材类型关闭）时返回 SentencePlaybackRanges.disabled，
/// 调用方的播放行为与未接入前完全一致。
///
/// [sentences] 必须是完整字幕列表；[source] 标识调用入口，用于定位问题。
SentencePlaybackRanges resolveSentencePlaybackRanges({
  required AppSettingsState settings,
  required MediaType mediaType,
  required String itemId,
  required List<Sentence> sentences,
  required String source,
}) {
  final String reason;
  if (!settings.playGapEnabled) {
    reason = 'master-off';
  } else if (!settings.playsGapFor(mediaType)) {
    reason = 'type-off';
  } else {
    reason = 'on';
  }
  if (reason != 'on') {
    AppLogger.log(
      'PlayGap',
      'event=ranges-built source=$source itemId=$itemId mediaType=${mediaType.name} '
          'enabled=false reason=$reason sentenceCount=${sentences.length}',
    );
    return const SentencePlaybackRanges.disabled();
  }
  final ranges = SentencePlaybackRanges.build(sentences: sentences);
  AppLogger.log(
    'PlayGap',
    'event=ranges-built source=$source itemId=$itemId mediaType=${mediaType.name} '
        'enabled=true reason=on sentenceCount=${sentences.length} '
        'clampedCount=${ranges.clampedCount}',
  );
  return ranges;
}
