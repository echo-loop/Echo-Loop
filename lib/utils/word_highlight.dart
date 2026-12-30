/// 按播放位置把词级时间戳映射到字幕词序号。
library;

import 'dart:math';

import '../models/word_timestamp.dart';
import 'text_normalize.dart';

final RegExp _textWordPattern = RegExp(r'\S+');

/// 返回当前播放位置对应的字幕词序号；当前位置没有可信的对应词时返回 null。
///
/// 句子按中点归属到半开区间 `[sentenceStart, sentenceEnd)`。字幕与时间戳按顺序
/// 归一化匹配，标点和大小写差异会被忽略。缺失、多余或时间异常的词只影响自身，
/// 归属有歧义的词不高亮，避免把播放位置错误地标到另一个词上。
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

  // 零时长等无效时间戳先过滤掉：对应的字幕词按缺失处理。
  final sentenceWords = timestamps
      .where((word) {
        if (word.endTime <= word.startTime) return false;
        final midpointUs =
            (word.startTime.inMicroseconds + word.endTime.inMicroseconds) ~/ 2;
        return midpointUs >= sentenceStart.inMicroseconds &&
            midpointUs < sentenceEnd.inMicroseconds;
      })
      .toList(growable: false);

  // 开始时间倒序时无法判断是哪一个出错，相邻两个都不用于高亮。
  final misordered = <int>{
    for (var i = 1; i < sentenceWords.length; i++)
      if (sentenceWords[i].startTime < sentenceWords[i - 1].startTime) ...[
        i - 1,
        i,
      ],
  };

  // 从后往前查：前一个词的结束时间偏长时，以更晚开始的词为准。
  for (final match in _matchTextWords(sentenceWords, textWords).reversed) {
    for (var i = match.start; i < match.end; i++) {
      final word = sentenceWords[i];
      if (!misordered.contains(i) &&
          position >= word.startTime &&
          position < word.endTime) {
        return match.textIndex;
      }
    }
  }
  return null;
}

/// 字幕词与时间戳半开区间 `[start, end)` 的对应关系。
typedef _WordMatch = ({int textIndex, int start, int end});

/// 按顺序对齐字幕词与时间戳，只返回归属确定的匹配。
///
/// 转写或强制对齐常把缩写拆成 `let`、`'`、`s` 等多段，因此一个字幕词可以对应
/// 拼接结果相同的连续多段。取匹配词数最多的对齐方式；若某个位次存在多种选择
/// （如重复词只有一个时间戳），该位次不返回任何匹配。
List<_WordMatch> _matchTextWords(
  List<WordTimestamp> words,
  List<String> textWords,
) {
  final tokens = [for (final word in words) normalizeWord(word.word)];
  // 按字幕词序号升序排列的全部候选匹配。
  final candidates = <_WordMatch>[];
  for (var textIndex = 0; textIndex < textWords.length; textIndex++) {
    final textWord = textWords[textIndex];
    for (var start = 0; start < tokens.length; start++) {
      if (tokens[start].isEmpty) continue;
      var spelled = '';
      for (var end = start; end < tokens.length; end++) {
        // 拼接原文后再归一化：词中的撇号归一化时会保留，词尾的会去掉。
        spelled += words[end].word;
        final normalized = normalizeWord(spelled);
        if (!textWord.startsWith(normalized)) break;
        if (normalized == textWord) {
          candidates.add((textIndex: textIndex, start: start, end: end + 1));
          break;
        }
      }
    }
  }

  bool precedes(_WordMatch a, _WordMatch b) =>
      a.textIndex < b.textIndex && a.end <= b.start;

  // head / tail：以该候选结尾 / 开头的最长匹配链长度。
  final head = List<int>.filled(candidates.length, 1);
  final tail = List<int>.filled(candidates.length, 1);
  for (var i = 0; i < candidates.length; i++) {
    for (var j = 0; j < i; j++) {
      if (precedes(candidates[j], candidates[i])) {
        head[i] = max(head[i], head[j] + 1);
      }
    }
  }
  for (var i = candidates.length - 1; i >= 0; i--) {
    for (var j = i + 1; j < candidates.length; j++) {
      if (precedes(candidates[i], candidates[j])) {
        tail[i] = max(tail[i], tail[j] + 1);
      }
    }
  }
  final longest = head.fold(0, max);

  // 每条最长链在每个位次恰好取一个候选，因此位次内唯一的候选必然可信。
  final byRank = <int, List<_WordMatch>>{};
  for (var i = 0; i < candidates.length; i++) {
    if (head[i] + tail[i] - 1 == longest) {
      (byRank[head[i]] ??= []).add(candidates[i]);
    }
  }

  return [
    for (var rank = 1; rank <= longest; rank++)
      if (byRank[rank] case [final match])
        (
          textIndex: match.textIndex,
          // 句首的纯标点时间戳归入第一个词。
          start: tokens.take(match.start).every((token) => token.isEmpty)
              ? 0
              : match.start,
          // 词后紧跟的纯标点时间戳归入该词，避免标点处高亮中断。
          end: _skipPunctuation(tokens, match.end),
        ),
  ];
}

int _skipPunctuation(List<String> tokens, int index) {
  var end = index;
  while (end < tokens.length && tokens[end].isEmpty) {
    end++;
  }
  return end;
}
