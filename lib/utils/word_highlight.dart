/// 按播放位置把词级时间戳映射到字幕词序号。
library;

import '../models/word_timestamp.dart';
import 'text_normalize.dart';

final RegExp _textWordPattern = RegExp(r'\S+');

/// 返回当前播放位置对应的字幕词序号；没有可信的一一匹配时返回 null。
///
/// 句子按中点归属到半开区间 `[sentenceStart, sentenceEnd)`。字幕与时间戳
/// 按顺序逐词归一化匹配，标点和大小写差异会被忽略；时间戳可能把缩写拆成多段，
/// 按拼接结果与字幕词对齐。出现词语缺失或顺序差异时整句不高亮，避免把播放位置
/// 错误地标到另一个词上。
int? resolveActiveWordIndex({
  required String text,
  required List<WordTimestamp> timestamps,
  required Duration sentenceStart,
  required Duration sentenceEnd,
  required Duration position,
}) {
  if (text.trim().isEmpty || sentenceEnd <= sentenceStart) return null;

  final textWords = _textWordPattern
      .allMatches(text)
      .map((match) => normalizeWord(match.group(0) ?? ''))
      .where((word) => word.isNotEmpty)
      .toList(growable: false);
  if (textWords.isEmpty) return null;

  final sentenceWords = timestamps
      .where((word) {
        if (word.endTime <= word.startTime) return false;
        final midpointUs =
            (word.startTime.inMicroseconds + word.endTime.inMicroseconds) ~/ 2;
        return midpointUs >= sentenceStart.inMicroseconds &&
            midpointUs < sentenceEnd.inMicroseconds;
      })
      .toList(growable: false);
  // 时间戳必须按开始时间升序；乱序时无法可靠对应字幕词，整句不高亮。
  for (var i = 1; i < sentenceWords.length; i++) {
    if (sentenceWords[i].startTime < sentenceWords[i - 1].startTime) {
      return null;
    }
  }

  final groups = _groupTimestampsByTextWord(sentenceWords, textWords);
  if (groups == null) return null;

  for (var i = 0; i < groups.length; i++) {
    for (final word in groups[i]) {
      if (position >= word.startTime && position < word.endTime) {
        return i;
      }
    }
  }
  return null;
}

/// 把句内时间戳按字幕词分组，分组下标即字幕词序号；无法按序完整对应时返回 null。
///
/// 转写或强制对齐常把缩写拆成 `let`、`'`、`s` 等多段，而字幕按空白切分得到
/// `let's` 一个词，因此按归一化后的拼接结果逐词匹配，而不是一一对应。
/// 词后紧跟的纯标点时间戳（引号、破折号等）归入该词，避免提前高亮下一个词。
List<List<WordTimestamp>>? _groupTimestampsByTextWord(
  List<WordTimestamp> words,
  List<String> textWords,
) {
  final groups = <List<WordTimestamp>>[];
  var cursor = 0;
  for (final textWord in textWords) {
    final group = <WordTimestamp>[];
    var spelled = '';
    while (normalizeWord(spelled) != textWord) {
      if (cursor >= words.length) return null;
      final word = words[cursor++];
      spelled += word.word;
      if (!textWord.startsWith(normalizeWord(spelled))) return null;
      group.add(word);
    }
    while (cursor < words.length && normalizeWord(words[cursor].word).isEmpty) {
      group.add(words[cursor++]);
    }
    groups.add(group);
  }
  while (cursor < words.length) {
    if (normalizeWord(words[cursor].word).isNotEmpty) return null;
    groups.last.add(words[cursor++]);
  }
  return groups;
}
