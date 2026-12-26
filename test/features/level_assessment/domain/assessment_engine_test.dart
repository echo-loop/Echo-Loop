import 'dart:math' as math;

import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_engine.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_question.dart';
import 'package:flutter_test/flutter_test.dart';

ItemParameters _itemOf(QuestionLevel level) =>
    ItemParameters(difficulty: level.defaultDifficulty);

/// 按真实能力随机作答，达到可查看结果或满题即停止。
({int questions, bool isRight, bool isLimited}) _simulate(
  math.Random random,
  EnglishLevel truth, {
  required EnglishLevel? selfRating,
}) {
  final theta = truth.index - 1 + random.nextDouble() - 0.5;
  final engine = AssessmentEngine(selfRating: selfRating);
  while (!engine.hasReachedLimit &&
      engine.estimate.confidenceValue < AssessmentEngine.resultThreshold) {
    final item = _itemOf(engine.nextLevels.first);
    final chance =
        item.guessing +
        (1 - item.guessing) /
            (1 + math.exp(-item.discrimination * (theta - item.difficulty)));
    engine.recordAnswer(item, isCorrect: random.nextDouble() < chance);
  }
  final estimate = engine.estimate;
  return (
    questions: engine.answeredCount,
    isRight:
        truth.index >= estimate.low.index && truth.index <= estimate.high.index,
    isLimited: estimate.confidenceValue < AssessmentEngine.resultThreshold,
  );
}

void main() {
  test('首题使用自评等级，不确定时从 A2 开始', () {
    QuestionLevel first(EnglishLevel? rating) =>
        AssessmentEngine(selfRating: rating).nextLevels.first;
    expect(first(null), QuestionLevel.a2);
    expect(first(EnglishLevel.preA1), QuestionLevel.a1);
    expect(first(EnglishLevel.b1), QuestionLevel.b1);
    expect(first(EnglishLevel.c1Plus), QuestionLevel.c1);
  });

  test('每个等级都会作为备选，没有题目时可以依次改选', () {
    final engine = AssessmentEngine(selfRating: EnglishLevel.b2);
    expect(engine.nextLevels.toSet(), QuestionLevel.values.toSet());
    engine.recordAnswer(_itemOf(QuestionLevel.b2), isCorrect: true);
    expect(engine.nextLevels.toSet(), QuestionLevel.values.toSet());
  });

  test('预测的下一题等级与实际作答后一致', () {
    for (final isCorrect in [true, false]) {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b1);
      final item = _itemOf(QuestionLevel.b1);
      final predicted = engine.levelAfter(item, isCorrect: isCorrect);
      engine.recordAnswer(item, isCorrect: isCorrect);
      expect(engine.nextLevels.first, predicted);
    }
  });

  test('一直答对时只显示最高档，一直答错时只显示最低档', () {
    AssessmentEstimate run({required bool isCorrect}) {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b1);
      while (!engine.hasReachedLimit) {
        engine.recordAnswer(
          _itemOf(engine.nextLevels.first),
          isCorrect: isCorrect,
        );
      }
      return engine.estimate;
    }

    final top = run(isCorrect: true);
    expect((top.low, top.high), (EnglishLevel.c1Plus, EnglishLevel.c1Plus));
    expect(top.confidence, AssessmentConfidence.veryHigh);
    final bottom = run(isCorrect: false);
    expect((bottom.low, bottom.high), (EnglishLevel.preA1, EnglishLevel.preA1));
  });

  test('作答前结果不可信，且结果总是相邻两级', () {
    final estimate = AssessmentEngine(selfRating: EnglishLevel.b1).estimate;
    expect(estimate.confidence, AssessmentConfidence.evaluating);
    expect(estimate.high.index - estimate.low.index, 1);
  });

  // 与算法方案中的模拟结论对照，防止公式或选题规则被改错。
  test('模拟测评的题数和正确率符合算法方案', () {
    const runs = 400;
    for (final isUnsure in [false, true]) {
      final random = math.Random(20261225);
      var questions = 0;
      var right = 0;
      var limited = 0;
      for (final truth in EnglishLevel.values) {
        for (var i = 0; i < runs; i++) {
          final result = _simulate(
            random,
            truth,
            selfRating: isUnsure ? null : truth,
          );
          questions += result.questions;
          if (result.isRight) right++;
          if (result.isLimited) limited++;
        }
      }
      final total = runs * EnglishLevel.values.length;
      final summary =
          '不确定=$isUnsure 平均题数=${questions / total} '
          '正确率=${right / total} 满题=${limited / total}';
      printOnFailure(summary);
      expect(questions / total, inInclusiveRange(4.8, 6.6), reason: summary);
      expect(right / total, greaterThan(0.76), reason: summary);
      expect(limited / total, lessThan(0.06), reason: summary);
    }
  });
}
