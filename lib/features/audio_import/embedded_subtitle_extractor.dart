import 'package:ffmpeg_kit_flutter_new_min/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new_min/return_code.dart';
import 'package:ffmpeg_kit_flutter_new_min/stream_information.dart';
import 'package:path/path.dart' as p;
import 'package:universal_io/io.dart';
import 'package:uuid/uuid.dart';

import '../../services/app_logger.dart';
import '../../utils/app_data_dir.dart';

/// 可转为 SRT 的文本字幕编码；PGS、DVD 等图形字幕需要 OCR，不支持。
const _textSubtitleCodecs = {
  'mov_text',
  'subrip',
  'srt',
  'webvtt',
  'ass',
  'ssa',
  'text',
};

/// 选出要提取的内嵌字幕轨，返回其在媒体文件中的流序号；没有可用轨道时返回 null。
///
/// 只考虑文本字幕，跳过仅含少量外语对白的强制字幕。有多条时优先英语，
/// 语言未标注或没有英语时取第一条。
int? selectEmbeddedSubtitleStream(List<StreamInformation> streams) {
  final candidates = [
    for (final stream in streams)
      if (stream.getType() == 'subtitle' &&
          _textSubtitleCodecs.contains(stream.getCodec()) &&
          !_isForced(stream))
        stream,
  ];
  if (candidates.isEmpty) return null;
  final selected = candidates.firstWhere(
    _isEnglish,
    orElse: () => candidates.first,
  );
  return selected.getIndex();
}

bool _isForced(StreamInformation stream) {
  final disposition = stream.getProperty('disposition');
  return disposition is Map && disposition['forced'] == 1;
}

bool _isEnglish(StreamInformation stream) {
  final language = stream.getTags()?['language'];
  return language is String && language.toLowerCase().startsWith('en');
}

String _describeStream(StreamInformation stream) =>
    '${stream.getIndex()}:${stream.getCodec()}'
    '/${stream.getTags()?['language'] ?? 'und'}'
    '${_isForced(stream) ? '/forced' : ''}';

/// 从音视频文件中提取内嵌的文本字幕轨。
class EmbeddedSubtitleExtractor {
  const EmbeddedSubtitleExtractor();

  static const _logTag = 'EmbeddedSubtitle';

  /// 返回 [mediaPath]（绝对路径）内嵌字幕的 SRT 文本；没有可用字幕轨时返回 null。
  ///
  /// 读取媒体信息或 FFmpeg 转换失败时抛 [StateError]。
  Future<String?> extractSrt(String mediaPath) async {
    final fileName = p.basename(mediaPath);
    final probe = await FFprobeKit.getMediaInformation(mediaPath);
    final information = probe.getMediaInformation();
    if (information == null) {
      throw StateError('读取媒体信息失败 logs=${await probe.getOutput() ?? ''}');
    }
    final streams = information.getStreams();
    final streamIndex = selectEmbeddedSubtitleStream(streams);
    final subtitleStreams = [
      for (final stream in streams)
        if (stream.getType() == 'subtitle') _describeStream(stream),
    ];
    AppLogger.log(
      _logTag,
      '探测完成 文件=$fileName 字幕轨=${subtitleStreams.length} '
      '选中=${streamIndex ?? '无'} 详情=$subtitleStreams',
    );
    if (streamIndex == null) return null;

    final dataDir = await getAppDataDirectory();
    final tmpDir = Directory(p.join(dataDir.path, 'tmp', 'embedded_subtitle'));
    await tmpDir.create(recursive: true);
    final output = File(p.join(tmpDir.path, '${const Uuid().v4()}.srt'));
    try {
      final session = await FFmpegKit.executeWithArguments([
        '-nostdin',
        '-y',
        '-loglevel',
        'error',
        '-i',
        mediaPath,
        '-map',
        '0:$streamIndex',
        // text 编码器只输出纯文本；srt 编码器会把字体、位置等样式写成标签。
        '-c:s',
        'text',
        '-f',
        'srt',
        output.path,
      ]);
      final returnCode = await session.getReturnCode();
      if (!ReturnCode.isSuccess(returnCode)) {
        throw StateError(
          '提取字幕轨失败 轨道=$streamIndex returnCode=$returnCode '
          'logs=${await session.getOutput() ?? ''}',
        );
      }
      final srt = await output.readAsString();
      AppLogger.log(
        _logTag,
        '提取完成 文件=$fileName 轨道=$streamIndex 字符数=${srt.length}',
      );
      return srt;
    } finally {
      if (await output.exists()) await output.delete();
    }
  }
}
