import 'package:echo_loop/features/level_assessment/domain/assessment_mistake.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_question.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('错题按等级从高到低排列，等级相同时音频长的在前', () {
    AssessmentMistake mistake(String id, QuestionLevel level, int seconds) => (
      question: AssessmentQuestion(
        id: id,
        level: level,
        audioUrl: Uri.parse('https://cdn.test/$id.m4a'),
        audioUrlChina: null,
        duration: Duration(seconds: seconds),
        text: '',
        options: const ['', '', ''],
        correctOption: 0,
      ),
      audioPath: '',
    );
    final sorted = hardestFirst([
      mistake('b1', QuestionLevel.b1, 30),
      mistake('c1-short', QuestionLevel.c1, 8),
      mistake('c1-long', QuestionLevel.c1, 20),
      mistake('b2', QuestionLevel.b2, 25),
    ]);
    expect(
      [for (final item in sorted) item.question.id],
      ['c1-long', 'c1-short', 'b2', 'b1'],
    );
  });
}
