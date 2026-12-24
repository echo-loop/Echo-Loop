/// WebVTT 字幕解析：清理 cue 文本，并识别行内时间标签表达的词级时间戳。
///
/// WebVTT 用 cue 内的 `<hh:mm:ss.mmm>` 标签标记其后文本的开始时间。标签可能逐词出现，
/// 也可能只标到短语，甚至只出现在部分 cue 中；只有整份字幕都精确到词时才采用。
library;

import 'package:subtitle/subtitle.dart' as subtitle;

import '../models/word_timestamp.dart';

/// 一条 WebVTT 字幕。
class WebVttCue {
  const WebVttCue({
    required this.startTime,
    required this.endTime,
    required this.text,
    required this.hasTimeTags,
    required this.words,
  });

  final Duration startTime;
  final Duration endTime;

  /// 去除标签、解码实体后的显示文本，保留 cue 内换行。
  final String text;

  /// 文本中是否出现行内时间标签。
  final bool hasTimeTags;

  /// 与 [text] 按空白切分的结果一一对应的词级时间戳；时间没有精确到词时为 null。
  final List<WordTimestamp>? words;
}

/// 解析 WebVTT 内容，按开始时间排序；没有文字的 cue（只有标签的清屏 cue）被忽略。
List<WebVttCue> parseWebVttCues(String content) {
  final rawCues = subtitle.SubtitleParser(
    subtitle.SubtitleObject(data: content, type: subtitle.SubtitleType.vtt),
  ).parsing(shouldNormalizeText: false);
  final cues = <WebVttCue>[
    for (final raw in rawCues) _parseCue(raw.data, raw.start, raw.end),
  ].where((cue) => cue.text.isNotEmpty).toList();
  // List.sort 不稳定，开始时间相同时保持文件中的顺序。
  final order = [for (var i = 0; i < cues.length; i++) i]
    ..sort((a, b) {
      final byStart = cues[a].startTime.compareTo(cues[b].startTime);
      return byStart != 0 ? byStart : a.compareTo(b);
    });
  return [for (final index in order) cues[index]];
}

/// 提取整份字幕的词级时间戳；不支持词级时间时返回 null。
///
/// 要求出现过行内时间标签，且每条 cue 都精确到词。部分 cue 缺少词级时间时整份按句子
/// 字幕处理，避免把缺失的部分用估算时间补齐。
List<WordTimestamp>? extractWebVttWordTimestamps(List<WebVttCue> cues) {
  if (!cues.any((cue) => cue.hasTimeTags)) return null;
  final result = <WordTimestamp>[];
  for (final cue in cues) {
    final words = cue.words;
    if (words == null) return null;
    result.addAll(words);
  }
  return result;
}

/// 时间标签或样式、语音、语言等普通标签；其余 `<` 视为正文。
final RegExp _tagPattern = RegExp(
  r'<(?:(?:(\d+):)?(\d{1,2}):(\d{2})[.,](\d{3})|/?[A-Za-z][^<>]*)>',
);
final RegExp _entityPattern = RegExp(
  r'&(amp|lt|gt|quot|apos|#39|nbsp|lrm|rlm);',
);
const _entityValues = {
  'amp': '&',
  'lt': '<',
  'gt': '>',
  'quot': '"',
  'apos': "'",
  '#39': "'",
  'nbsp': ' ',
  // 方向标记不可见，保留会影响查词与词匹配。
  'lrm': '',
  'rlm': '',
};

final RegExp _token = RegExp(r'\S+');
final RegExp _wordCharacter = RegExp(r'[\p{L}\p{N}\p{M}]', unicode: true);

/// 以空格分词的文字；中日文不靠空格分词，标签之间不能补空格。
final RegExp _endsWithSpacedLetter = RegExp(
  r'(?![\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}])[\p{L}\p{N}\p{M}]$',
  unicode: true,
);
final RegExp _startsWithSpacedLetter = RegExp(
  r'^(?![\p{Script=Han}\p{Script=Hiragana}\p{Script=Katakana}])[\p{L}\p{N}\p{M}]',
  unicode: true,
);

/// 相邻两个时间标签之间的文本区间，[textStart] 为它在 cue 文本中的起始位置。
class _Segment {
  _Segment({required this.start, required this.textStart});

  final Duration start;
  final int textStart;
}

WebVttCue _parseCue(String payload, Duration start, Duration end) {
  final segments = [_Segment(start: start, textStart: 0)];
  final buffer = StringBuffer();
  var previousText = '';
  var isAfterTimeTag = false;

  void appendText(String raw) {
    if (raw.isEmpty) return;
    final decoded = raw.replaceAllMapped(
      _entityPattern,
      (match) => _entityValues[match[1]]!,
    );
    if (decoded.isEmpty) return;
    // 时间标签是词边界：`Hello<t>world` 显示为两个词。
    if (isAfterTimeTag &&
        _endsWithSpacedLetter.hasMatch(previousText) &&
        _startsWithSpacedLetter.hasMatch(decoded)) {
      buffer.write(' ');
    }
    buffer.write(decoded);
    previousText = decoded;
    isAfterTimeTag = false;
  }

  var position = 0;
  for (final match in _tagPattern.allMatches(payload)) {
    appendText(payload.substring(position, match.start));
    position = match.end;
    if (match[2] == null) continue;
    segments.add(
      _Segment(
        start: Duration(
          hours: int.parse(match[1] ?? '0'),
          minutes: int.parse(match[2]!),
          seconds: int.parse(match[3]!),
          milliseconds: int.parse(match[4]!),
        ),
        textStart: buffer.length,
      ),
    );
    isAfterTimeTag = true;
  }
  appendText(payload.substring(position));

  final rawText = buffer.toString();
  return WebVttCue(
    startTime: start,
    endTime: end,
    text: rawText
        .replaceAll(RegExp(r'[^\S\n]+'), ' ')
        .replaceAll(RegExp(r' ?\n[ \n]*'), '\n')
        .trim(),
    hasTimeTags: segments.length > 1,
    words: _timeWords(rawText, segments, end),
  );
}

/// 把 [text] 中按空白切分的词对应到时间区间；任一区间含多个词或时间非法时返回 null。
List<WordTimestamp>? _timeWords(
  String text,
  List<_Segment> segments,
  Duration cueEnd,
) {
  if (cueEnd <= segments.first.start) return null;
  for (var i = 0; i < segments.length; i++) {
    final next = i + 1 < segments.length ? segments[i + 1].start : cueEnd;
    if (segments[i].start > next) return null;
  }
  Duration endOf(int segment) =>
      segment + 1 < segments.length ? segments[segment + 1].start : cueEnd;

  // 逐词向后推进区间游标，整体耗时与文本长度成线性。
  var cursor = 0;
  int segmentAt(int offset) {
    while (cursor + 1 < segments.length &&
        segments[cursor + 1].textStart <= offset) {
      cursor++;
    }
    return cursor;
  }

  final tokens = <({String text, int first, int last, bool isWord})>[];
  // 区间 → 该区间内的词在 tokens 中的下标。
  final wordBySegment = <int, int>{};
  for (final match in _token.allMatches(text)) {
    final token = match[0]!;
    final first = segmentAt(match.start);
    final letters = _wordCharacter.allMatches(token).toList();
    for (final letter in letters) {
      final segment = segmentAt(match.start + letter.start);
      final owner = wordBySegment.putIfAbsent(segment, () => tokens.length);
      if (owner != tokens.length) return null;
    }
    tokens.add((
      text: token,
      first: first,
      last: segmentAt(match.end - 1),
      isWord: letters.isNotEmpty,
    ));
  }

  final words = <WordTimestamp>[];
  for (var i = 0; i < tokens.length; i++) {
    final token = tokens[i];
    var start = segments[token.first].start;
    var end = endOf(token.last);
    // 与词处于同一区间的独立标点不占时间，避免与词的时间重叠。
    if (!token.isWord && token.first == token.last) {
      final owner = wordBySegment[token.first];
      if (owner != null && i < owner) {
        end = start;
      } else if (owner != null ||
          (i > 0 && tokens[i - 1].last == token.first)) {
        start = end;
      }
    }
    words.add(WordTimestamp(word: token.text, startTime: start, endTime: end));
  }
  return words;
}
