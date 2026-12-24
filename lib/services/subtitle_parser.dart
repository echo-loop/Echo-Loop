import 'package:universal_io/io.dart';
import 'package:subtitle/subtitle.dart' as subtitle;
import '../models/sentence.dart';
import 'webvtt_parser.dart';

/// 字幕解析错误类型。
///
/// - [unsupportedFormat]：扩展名不在 srt/vtt 白名单（例如 .lrc、.ass、.txt）。
/// - [formatInvalid]：扩展名匹配但内容无法解析（损坏、二进制、不是 SRT/VTT 时间戳）。
/// - [empty]：解析成功但没有任何字幕条目（空文件、仅 WEBVTT 头、全 NOTE 块）。
enum SubtitleParseErrorKind { unsupportedFormat, formatInvalid, empty }

/// 字幕解析异常。
///
/// 仅由 [SubtitleParser.parseSubtitleStrict] 抛出。[detail] 对
/// [SubtitleParseErrorKind.unsupportedFormat] 表示实际扩展名（不含点），用于 UI 显示。
class SubtitleParseException implements Exception {
  final SubtitleParseErrorKind kind;
  final String? detail;
  const SubtitleParseException(this.kind, [this.detail]);

  @override
  String toString() =>
      'SubtitleParseException(kind: $kind${detail != null ? ', detail: $detail' : ''})';
}

class SubtitleParser {
  /// 解析字幕文件，失败时静默返回空列表。
  ///
  /// 用于加载用户已上传过的字幕（即已通过 [parseSubtitleStrict] 校验）。
  /// 容错性高，避免运行期因字幕异常导致 app 崩溃。
  static Future<List<Sentence>> parseSubtitle(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        return [];
      }

      final content = await file.readAsString();
      return parseSubtitleString(content, type: _getSubtitleType(filePath));
    } catch (e) {
      print('Error parsing subtitle: $e');
      return [];
    }
  }

  /// 解析字幕字符串内容，失败时静默返回空列表。
  ///
  /// 字幕内容入库后的主解析入口（DB 列存的是整段 SRT 文本）。
  /// [type] 默认按 SRT 解析。
  static Future<List<Sentence>> parseSubtitleString(
    String content, {
    subtitle.SubtitleType type = subtitle.SubtitleType.srt,
  }) async {
    try {
      if (content.isEmpty) return [];
      return _parseSentences(content, type);
    } catch (e) {
      print('Error parsing subtitle: $e');
      return [];
    }
  }

  /// 严格解析字幕文件，区分扩展名错误、内容错误、空文件三种失败。
  ///
  /// 用于上传入口校验。校验失败抛 [SubtitleParseException]，由调用方决定提示。
  static Future<List<Sentence>> parseSubtitleStrict(String filePath) async {
    // 1. 扩展名白名单
    final ext = _extensionOf(filePath);
    if (ext != 'srt' && ext != 'vtt') {
      throw SubtitleParseException(
        SubtitleParseErrorKind.unsupportedFormat,
        ext,
      );
    }

    // 2. 读文件
    final String content;
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        throw const SubtitleParseException(
          SubtitleParseErrorKind.formatInvalid,
          'file not found',
        );
      }
      content = await file.readAsString();
    } on SubtitleParseException {
      rethrow;
    } catch (e) {
      throw SubtitleParseException(
        SubtitleParseErrorKind.formatInvalid,
        e.toString(),
      );
    }

    // 3. 按内容严格解析
    return parseSubtitleStrictString(
      content,
      type: ext == 'vtt'
          ? subtitle.SubtitleType.vtt
          : subtitle.SubtitleType.srt,
    );
  }

  /// 严格解析字幕字符串，区分内容错误、空内容两种失败（不含扩展名校验）。
  ///
  /// 供「字幕内容已在内存中」的上传校验场景使用（如 web bytes、DB 内容）。
  /// 校验失败抛 [SubtitleParseException]。
  static Future<List<Sentence>> parseSubtitleStrictString(
    String content, {
    subtitle.SubtitleType type = subtitle.SubtitleType.srt,
  }) async {
    final List<Sentence> sentences;
    try {
      sentences = _parseSentences(content, type);
    } catch (e) {
      throw SubtitleParseException(
        SubtitleParseErrorKind.formatInvalid,
        e.toString(),
      );
    }

    if (sentences.isEmpty) {
      throw const SubtitleParseException(SubtitleParseErrorKind.empty);
    }

    return sentences;
  }

  /// 逐条解析字幕并按时间排序，不执行 controller 的去重合并。
  ///
  /// 学习流程将每条字幕映射为独立 Sentence，合并字幕会改变句子数量和索引。
  static List<Sentence> _parseSentences(
    String content,
    subtitle.SubtitleType type,
  ) {
    if (type == subtitle.SubtitleType.vtt) {
      return sentencesFromWebVttCues(parseWebVttCues(content));
    }
    final subtitles = subtitle.SubtitleParser(
      subtitle.SubtitleObject(data: content, type: type),
    ).parsing();
    subtitles.sort((a, b) => a.compareTo(b));
    return [
      for (final (index, cue) in subtitles.indexed)
        Sentence(
          index: index,
          text: cue.data.trim(),
          startTime: cue.start,
          endTime: cue.end,
        ),
    ];
  }

  /// 把 WebVTT cue 映射为句子，每条 cue 一句。
  static List<Sentence> sentencesFromWebVttCues(List<WebVttCue> cues) => [
    for (final (index, cue) in cues.indexed)
      Sentence(
        index: index,
        text: cue.text,
        startTime: cue.startTime,
        endTime: cue.endTime,
      ),
  ];

  /// 提取文件扩展名（小写、不含点）。
  static String _extensionOf(String filePath) {
    final lastDot = filePath.lastIndexOf('.');
    if (lastDot < 0 || lastDot == filePath.length - 1) return '';
    return filePath.substring(lastDot + 1).toLowerCase();
  }

  static subtitle.SubtitleType _getSubtitleType(String filePath) {
    switch (_extensionOf(filePath)) {
      case 'srt':
        return subtitle.SubtitleType.srt;
      case 'vtt':
        return subtitle.SubtitleType.vtt;
      default:
        return subtitle.SubtitleType.srt; // default to SRT
    }
  }

  static String formatDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    final seconds = duration.inSeconds.remainder(60);

    if (hours > 0) {
      return '$hours:${twoDigits(minutes)}:${twoDigits(seconds)}';
    }
    return '$minutes:${twoDigits(seconds)}';
  }
}
