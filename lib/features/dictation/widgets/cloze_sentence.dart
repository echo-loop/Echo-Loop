/// 挖空句子的排版。
library;

import 'package:flutter/material.dart';

import '../../../theme/app_theme.dart';
import '../domain/cloze_exercise.dart';

/// 按原句顺序排列文字与空位，空位内容由 [blankBuilder] 提供。
///
/// 以空白分隔的片段为换行单位，使标点始终跟随相邻的单词或空位。
class ClozeSentence extends StatelessWidget {
  const ClozeSentence({
    super.key,
    required this.exercise,
    required this.style,
    required this.blankBuilder,
  });

  static final RegExp _chunkPattern = RegExp(r'\S+');

  final ClozeExercise exercise;
  final TextStyle style;
  final Widget Function(BuildContext context, int blankIndex) blankBuilder;

  @override
  Widget build(BuildContext context) {
    // 整体居中，与下方候选词和按钮对齐；换行后各行仍靠左，便于阅读。
    return Center(
      child: Wrap(
        spacing: 6,
        runSpacing: AppSpacing.s,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final chunk in _chunkPattern.allMatches(exercise.text))
            _buildChunk(context, chunk.start, chunk.end),
        ],
      ),
    );
  }

  Widget _buildChunk(BuildContext context, int start, int end) {
    final pieces = <Widget>[];
    var cursor = start;
    for (final (index, blank) in exercise.blanks.indexed) {
      if (blank.start < start || blank.end > end) continue;
      if (blank.start > cursor) pieces.add(_literal(cursor, blank.start));
      pieces.add(blankBuilder(context, index));
      cursor = blank.end;
    }
    if (cursor < end) pieces.add(_literal(cursor, end));
    if (pieces.length == 1) return pieces.single;
    // 片段通常很短；超宽时允许在片段内部换行，避免溢出。
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: pieces,
    );
  }

  Widget _literal(int start, int end) =>
      Text(exercise.text.substring(start, end), style: style);
}
