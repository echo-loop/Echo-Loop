/// 整句听写判分：把用户输入与原句按单词对齐。
library;

import 'dart:math' as math;

import 'dictation_word.dart';

/// 整句听写的判分结果。
class DictationGrade {
  const DictationGrade({
    required this.referenceWords,
    required this.inputWords,
    required this.matchedReferenceIndexes,
    required this.matchedInputIndexes,
  });

  /// 原句单词。
  final List<DictationWord> referenceWords;

  /// 用户输入的单词。
  final List<DictationWord> inputWords;

  /// 听写正确的原句单词下标。
  final Set<int> matchedReferenceIndexes;

  /// 用户输入中正确的单词下标；其余为写错或多写。
  final Set<int> matchedInputIndexes;

  int get correctCount => matchedReferenceIndexes.length;

  int get totalCount => referenceWords.length;

  /// 原句全部写对，且没有多写。
  bool get isPerfect =>
      correctCount == totalCount &&
      matchedInputIndexes.length == inputWords.length;
}

/// 按最长公共子序列对齐两侧单词：保留语序，漏写一个词不会让后面全部判错。
DictationGrade gradeDictation({
  required String reference,
  required String input,
}) {
  final referenceWords = tokenizeDictationWords(reference);
  final inputWords = tokenizeDictationWords(input);
  final rows = referenceWords.length;
  final columns = inputWords.length;
  bool isSame(int i, int j) =>
      referenceWords[i].normalized == inputWords[j].normalized;

  // lengths[i][j] 为两侧分别从 i、j 开始的后缀的最长公共子序列长度。
  final lengths = List.generate(rows + 1, (_) => List.filled(columns + 1, 0));
  for (var i = rows - 1; i >= 0; i--) {
    for (var j = columns - 1; j >= 0; j--) {
      lengths[i][j] = isSame(i, j)
          ? lengths[i + 1][j + 1] + 1
          : math.max(lengths[i + 1][j], lengths[i][j + 1]);
    }
  }

  final matchedReference = <int>{};
  final matchedInput = <int>{};
  var i = 0;
  var j = 0;
  while (i < rows && j < columns) {
    if (isSame(i, j)) {
      matchedReference.add(i++);
      matchedInput.add(j++);
    } else if (lengths[i + 1][j] >= lengths[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  return DictationGrade(
    referenceWords: referenceWords,
    inputWords: inputWords,
    matchedReferenceIndexes: matchedReference,
    matchedInputIndexes: matchedInput,
  );
}
