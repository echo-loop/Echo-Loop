import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_mistake.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_question.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers.dart';

void main() {
  /// 参数为按作答顺序排列的错题编号，编号前缀是难度。
  List<String> order(List<String> ids, EnglishLevel result) => [
    for (final mistake in closestToLevel([
      for (final id in ids)
        (
          question: questionOf(
            QuestionLevel.values.byName(id.split('-').first),
            id,
          ),
          audioPath: '',
        ),
    ], result))
      mistake.question.id,
  ];

  test('依次取同级、高一级、低一级、高两级，同一难度保持作答顺序', () {
    expect(
      order([
        'c1-0',
        'a2-0',
        'b2-0',
        'b1-0',
        'b2-1',
        'a1-0',
        'b1-1',
      ], EnglishLevel.b1),
      ['b1-0', 'b1-1', 'b2-0', 'b2-1', 'a2-0', 'c1-0', 'a1-0'],
    );
  });

  test('用户先答错高难度题时，仍选接近测评结果的题', () {
    expect(order(['c1-0', 'b2-0'], EnglishLevel.b1), ['b2-0', 'c1-0']);
  });

  test('结果为最低档或最高档时取最近的难度', () {
    expect(order(['b1-0', 'a1-0'], EnglishLevel.preA1), ['a1-0', 'b1-0']);
    expect(order(['a1-0', 'b2-0'], EnglishLevel.c1Plus), ['b2-0', 'a1-0']);
    expect(order([], EnglishLevel.b1), isEmpty);
  });
}
