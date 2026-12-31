/// 听写检查结果：逐词批改与可点词查询的答案。
///
/// 三种听写共用一套含义：写对的词为绿色，写错的词为红色加删除线，没写对的答案加粗。
library;

import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/practice/selectable_sentence_text.dart';
import '../domain/dictation_attempt.dart';
import '../domain/dictation_grader.dart';

class DictationResultView extends StatelessWidget {
  const DictationResultView({
    super.key,
    required this.attempt,
    required this.style,
    required this.baseStyle,
    required this.lookupOrigin,
    required this.onBeforeLookup,
  });

  final DictationAttempt attempt;

  /// 已应用字号偏好的样式。
  final TextStyle style;

  /// 未应用字号偏好的样式；[SelectableSentenceText] 会自行应用，不能重复缩放。
  final TextStyle baseStyle;
  final DictionaryLookupOrigin lookupOrigin;
  final VoidCallback? onBeforeLookup;

  static const TextStyle _correctStyle = TextStyle(
    color: AppTheme.successColor,
  );
  static const TextStyle _missedStyle = TextStyle(fontWeight: FontWeight.w700);

  static TextStyle _wrongStyle(BuildContext context) {
    final errorColor = Theme.of(context).colorScheme.error;
    return TextStyle(
      color: errorColor,
      decoration: TextDecoration.lineThrough,
      decorationStyle: TextDecorationStyle.solid,
      decorationColor: errorColor,
      decorationThickness: 1,
    );
  }

  @override
  Widget build(BuildContext context) => switch (attempt) {
    final FullDictationAttempt attempt => _buildFullDictation(context, attempt),
    final ClozeAttempt attempt => _buildCloze(context, attempt),
  };

  Widget _buildFullDictation(
    BuildContext context,
    FullDictationAttempt attempt,
  ) {
    final l10n = AppLocalizations.of(context)!;
    final grade = attempt.grade;
    final answerCard = _ResultCard(
      // 没有作答时页面标题已写明是正确答案。
      label: attempt.isUnanswered ? null : l10n.dictationCorrectAnswer,
      child: _buildSentence(attempt.reference, [
        // 没有作答时只展示答案，不逐词标注。
        if (!attempt.isUnanswered)
          for (final (index, word) in grade.referenceWords.indexed)
            (
              start: word.start,
              end: word.end,
              style: grade.matchedReferenceIndexes.contains(index)
                  ? _correctStyle
                  : _missedStyle,
            ),
      ]),
    );
    // 全对时两段内容相同，只显示原句。
    if (attempt.isUnanswered || attempt.isPerfect) return answerCard;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ResultCard(
          label: l10n.dictationYourAnswer,
          child: Text.rich(
            TextSpan(
              style: style,
              children: _inputSpans(attempt.input, grade, _wrongStyle(context)),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.s),
        answerCard,
      ],
    );
  }

  /// 在原句中就地批改：写错的词后面紧跟答案。
  Widget _buildCloze(BuildContext context, ClozeAttempt attempt) {
    final wrongStyle = _wrongStyle(context);
    final source = attempt.exercise.text;
    final text = StringBuffer();
    final ranges = <StyledTextRange>[];
    void write(String value, TextStyle style) {
      final start = text.length;
      text.write(value);
      ranges.add((start: start, end: text.length, style: style));
    }

    var cursor = 0;
    for (final (index, blank) in attempt.exercise.blanks.indexed) {
      text.write(source.substring(cursor, blank.start));
      final input = attempt.inputAt(index).trim();
      final isCorrect = attempt.isCorrectAt(index);
      if (!isCorrect && input.isNotEmpty) {
        write(input, wrongStyle);
        // 间隔不带删除线。
        text.write(' ');
      }
      write(
        blank.text,
        isCorrect
            ? _correctStyle.copyWith(fontWeight: FontWeight.w700)
            : _missedStyle,
      );
      cursor = blank.end;
    }
    text.write(source.substring(cursor));
    return _ResultCard(child: _buildSentence(text.toString(), ranges));
  }

  Widget _buildSentence(String text, List<StyledTextRange> ranges) =>
      SelectableSentenceText(
        text: text,
        style: baseStyle,
        styledRanges: ranges,
        origin: lookupOrigin,
        onBeforeLookup: onBeforeLookup,
      );

  static List<InlineSpan> _inputSpans(
    String input,
    DictationGrade grade,
    TextStyle wrongStyle,
  ) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final (index, word) in grade.inputWords.indexed) {
      if (word.start > cursor) {
        spans.add(TextSpan(text: input.substring(cursor, word.start)));
      }
      spans.add(
        TextSpan(
          text: input.substring(word.start, word.end),
          style: grade.matchedInputIndexes.contains(index) ? null : wrongStyle,
        ),
      );
      cursor = word.end;
    }
    if (cursor < input.length) {
      spans.add(TextSpan(text: input.substring(cursor)));
    }
    return spans;
  }
}

class _ResultCard extends StatelessWidget {
  const _ResultCard({this.label, required this.child});

  final String? label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final label = this.label;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.m),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (label != null) ...[
              Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.xs),
            ],
            child,
          ],
        ),
      ),
    );
  }
}
