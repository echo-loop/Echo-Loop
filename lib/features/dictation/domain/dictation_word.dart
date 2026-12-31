/// 听写用的分词与单词归一化。
library;

/// 句子中的一个可听写单词。
class DictationWord {
  const DictationWord({
    required this.text,
    required this.normalized,
    required this.start,
    required this.end,
  });

  /// 原文中的写法，不含两侧标点。
  final String text;

  /// 用于比较的写法：忽略大小写、撇号样式、缩写点和千分位逗号。
  final String normalized;

  /// 在原文中的起止位置，左闭右开。
  final int start;
  final int end;
}

/// 依次匹配：字母缩写（U.S.）、带分隔符的数字（1,000 / 10:30）、普通单词（含撇号）。
///
/// 连字符视为分隔符，因此 well-known 与 well known 判为相同。
final RegExp _wordPattern = RegExp(
  r"(?:\p{L}\.)+\p{L}(?![\p{L}\p{M}\p{N}])\.?"
  r"|\p{N}+(?:[.,:]\p{N}+)+"
  r"|[\p{L}\p{M}\p{N}]+(?:['’‘ʼ＇`´][\p{L}\p{M}\p{N}]+)*",
  unicode: true,
);

final RegExp _apostrophes = RegExp('[’‘ʼ＇`´]');
final RegExp _abbreviation = RegExp(r'^(?:\p{L}\.)+\p{L}?$', unicode: true);
final RegExp _digit = RegExp(r'\p{N}', unicode: true);

/// 提取 [text] 中的单词，忽略标点与空白。
List<DictationWord> tokenizeDictationWords(String text) => [
  for (final match in _wordPattern.allMatches(text))
    DictationWord(
      text: match.group(0)!,
      normalized: _normalize(match.group(0)!),
      start: match.start,
      end: match.end,
    ),
];

/// 把用户在一个空里填写的内容归一化，供与答案比较。
String normalizeDictationAnswer(String answer) =>
    tokenizeDictationWords(answer).map((word) => word.normalized).join(' ');

String _normalize(String word) {
  final lower = word.toLowerCase().replaceAll(_apostrophes, "'");
  if (_abbreviation.hasMatch(lower)) return lower.replaceAll('.', '');
  if (_digit.hasMatch(lower)) return lower.replaceAll(',', '');
  return lower;
}
