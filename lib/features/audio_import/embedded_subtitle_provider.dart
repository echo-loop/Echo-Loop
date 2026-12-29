import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../models/audio_item.dart';
import '../../providers/audio_library_provider.dart';
import '../../services/app_logger.dart';
import '../../utils/transcript_picker.dart';
import 'embedded_subtitle_extractor.dart';

/// 内嵌字幕提取器；测试中可替换为假实现。
final embeddedSubtitleExtractorProvider = Provider<EmbeddedSubtitleExtractor>(
  (ref) => const EmbeddedSubtitleExtractor(),
);

/// 为刚导入的素材挂载内嵌字幕，返回挂载后的素材。
typedef EmbeddedSubtitleAttacher = Future<AudioItem> Function(AudioItem item);

/// 各导入入口共用的内嵌字幕挂载函数。
///
/// 外部字幕优先：已有字幕，或来源另外提供了字幕（播客、网盘，由用户主动下载）时
/// 不提取。内嵌字幕只是附加内容，提取失败只记日志，素材保持已导入。
final embeddedSubtitleAttacherProvider = Provider<EmbeddedSubtitleAttacher>((
  ref,
) {
  return (item) async {
    if (item.hasTranscript) {
      _log(item, '跳过 原因=已有字幕');
      return item;
    }
    if (item.podcastTranscriptUrl != null) {
      _log(item, '跳过 原因=来源另有字幕');
      return item;
    }
    final stopwatch = Stopwatch()..start();
    try {
      final mediaPath = await item.getFullAudioPath();
      if (mediaPath == null) {
        _log(item, '跳过 原因=素材文件未就绪');
        return item;
      }
      _log(item, '开始 文件=${p.basename(mediaPath)}');
      final srt = await ref
          .read(embeddedSubtitleExtractorProvider)
          .extractSrt(mediaPath);
      if (srt == null) {
        _log(item, '结束 结果=无可用字幕轨 耗时=${stopwatch.elapsedMilliseconds}ms');
        return item;
      }

      // 提取期间用户可能已删除素材或添加了字幕，不能覆盖。
      final latest = ref
          .read(audioLibraryProvider.notifier)
          .getItemById(item.id);
      if (latest == null) {
        _log(item, '放弃 原因=素材已删除');
        return item;
      }
      if (latest.hasTranscript) {
        _log(item, '放弃 原因=提取期间已添加字幕');
        return latest;
      }
      await importLocalSubtitleWithRef(ref, latest, text: srt, ext: 'srt');
      _log(item, '结束 结果=已入库 耗时=${stopwatch.elapsedMilliseconds}ms');
      return latest.copyWith(transcriptSource: TranscriptSource.local);
    } on Object catch (error, stackTrace) {
      _log(
        item,
        '失败 耗时=${stopwatch.elapsedMilliseconds}ms '
        '类型=${error.runtimeType} error=$error\n$stackTrace',
      );
      return item;
    }
  };
});

void _log(AudioItem item, String message) =>
    AppLogger.log('EmbeddedSubtitle', '条目=${item.id} $message');
