/// 挖空题：决定一句话中挖掉哪些单词。
library;

import 'dart:math' as math;

import '../../../utils/stopwords.dart';
import 'dictation_word.dart';
import 'sentence_practice_mode.dart';

/// 一句话的挖空结果。
class ClozeExercise {
  const ClozeExercise({required this.text, required this.blanks});

  /// 按比例挖空，优先选实词，不足时用虚词补足。
  ///
  /// 相同句子与比例总是得到相同的题目，因此重建界面或重做时题目不变。
  factory ClozeExercise.generate({
    required String text,
    required int blankRatioPercent,
  }) {
    final words = tokenizeDictationWords(text);
    if (words.isEmpty) return ClozeExercise(text: text, blanks: const []);

    final blankCount = (words.length * blankRatioPercent / 100).round().clamp(
      1,
      math.min<int>(kMaxBlanksPerSentence, words.length),
    );
    final contentWords = <DictationWord>[];
    final functionWords = <DictationWord>[];
    for (final word in words) {
      final isContentWord = word.text.length > 2 && !isStopword(word.text);
      (isContentWord ? contentWords : functionWords).add(word);
    }
    final random = math.Random(stableTextSeed(text));
    contentWords.shuffle(random);
    functionWords.shuffle(random);
    final blanks = [...contentWords, ...functionWords].take(blankCount).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    return ClozeExercise(text: text, blanks: List.unmodifiable(blanks));
  }

  /// 完整原句。
  final String text;

  /// 被挖掉的单词，按出现顺序排列。
  final List<DictationWord> blanks;
}

/// 由文本得到固定的随机种子（FNV-1a）。String.hashCode 不保证跨版本稳定，故不使用。
int stableTextSeed(String text) {
  var hash = 0x811c9dc5;
  for (final unit in text.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
  }
  return hash;
}
