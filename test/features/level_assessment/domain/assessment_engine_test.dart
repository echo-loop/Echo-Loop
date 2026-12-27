import 'dart:math' as math;

import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_engine.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_question.dart';
import 'package:flutter_test/flutter_test.dart';

/// 按算法给出的等级依次作答，返回每题实际考的等级。
List<QuestionLevel> _answer(AssessmentEngine engine, List<bool> answers) => [
  for (final isCorrect in answers) _answerNext(engine, isCorrect),
];

QuestionLevel _answerNext(AssessmentEngine engine, bool isCorrect) {
  final level = engine.nextLevels.first;
  engine.recordAnswer(level, isCorrect: isCorrect);
  return level;
}

/// 按真实能力随机作答到满题，并记录首次可以查看结果时的题数与水平。
({EnglishLevel result, EnglishLevel? firstResult, int? firstCount}) _simulate(
  math.Random random,
  EnglishLevel truth,
  EnglishLevel? selfRating,
) {
  final ability = truth.index - 1 + random.nextDouble() - 0.5;
  final engine = AssessmentEngine(selfRating: selfRating);
  EnglishLevel? firstResult;
  int? firstCount;
  while (!engine.hasReachedLimit) {
    final difficulty = engine.nextLevels.first.index;
    // 完全不会时仍有 25% 的概率猜对。
    final chance = 0.25 + 0.75 / (1 + math.exp(-1.7 * (ability - difficulty)));
    _answerNext(engine, random.nextDouble() < chance);
    if (firstResult == null && engine.isLevelConfirmed) {
      firstResult = engine.level;
      firstCount = engine.answeredCount;
    }
  }
  return (
    result: engine.level,
    firstResult: firstResult,
    firstCount: firstCount,
  );
}

void main() {
  const a1 = QuestionLevel.a1;
  const a2 = QuestionLevel.a2;
  const b1 = QuestionLevel.b1;
  const b2 = QuestionLevel.b2;
  const c1 = QuestionLevel.c1;

  test('自评只决定第一题的等级，不确定时从 A2 开始', () {
    const expected = {
      null: a2,
      EnglishLevel.preA1: a1,
      EnglishLevel.a1: a1,
      EnglishLevel.a2: a2,
      EnglishLevel.b1: b1,
      EnglishLevel.b2: b2,
      EnglishLevel.c1Plus: c1,
    };
    for (final MapEntry(key: rating, value: level) in expected.entries) {
      final engine = AssessmentEngine(selfRating: rating);
      expect(engine.nextLevels.first, level, reason: '自评 $rating');
      expect(engine.isLevelConfirmed, isFalse);
      expect(() => engine.level, throwsStateError, reason: '没有作答就没有结果');
    }
  });

  group('升降级', () {
    test('一直答对逐级上升，到 C1 后停在 C1', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.a1);
      expect(_answer(engine, List.filled(6, true)), [a1, a2, b1, b2, c1, c1]);
    });

    test('一直答错逐级下降，到 A1 后停在 A1', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.c1Plus);
      expect(_answer(engine, List.filled(6, false)), [c1, b2, b1, a2, a1, a1]);
    });

    test('第一版的问题：答对 B2 或 C1 后不会改出更低等级', () {
      for (final rating in [EnglishLevel.b2, EnglishLevel.c1Plus]) {
        final engine = AssessmentEngine(selfRating: rating);
        final levels = _answer(engine, [true, true]);
        expect(levels.last, c1);
      }
    });

    test('偶然答错但正确率仍达 60% 时留在本级', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b2);
      // B2 对、C1 错、B2 对、C1 错，再次回到 B2 后答错：2/3。
      _answer(engine, [true, false, true, false, false]);
      expect(engine.nextLevels.first, b2);
      expect(engine.level, EnglishLevel.b2);
      // 再错一次为 2/4，跌破门槛才降级。
      _answerNext(engine, false);
      expect(engine.nextLevels.first, b1);
    });

    test('答对但正确率仍不足 60% 时留在本级再确认', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b2);
      _answer(engine, [false, true]);
      expect(engine.nextLevels.first, b2);
      _answerNext(engine, true); // 1/2
      expect(engine.nextLevels.first, b2);
      _answerNext(engine, true); // 2/3
      expect(engine.nextLevels.first, c1);
    });

    test('正确率恰好 60% 算达到门槛', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b2);
      for (final isCorrect in [true, true, true, false]) {
        engine.recordAnswer(b2, isCorrect: isCorrect);
      }
      expect(engine.levelAfter(b2, isCorrect: false), b2); // 3/5
      engine.recordAnswer(b2, isCorrect: false);
      expect(engine.level, EnglishLevel.b2);
      expect(engine.levelAfter(b2, isCorrect: false), b1); // 3/6
    });
  });

  group('判定水平', () {
    test('5 道 B2 错 1 道仍是 B2', () {
      for (var wrong = 0; wrong < 5; wrong++) {
        final engine = AssessmentEngine(selfRating: EnglishLevel.b2);
        for (var i = 0; i < 5; i++) {
          engine.recordAnswer(b2, isCorrect: i != wrong);
        }
        expect(engine.level, EnglishLevel.b2, reason: '第 ${wrong + 1} 题答错');
      }
    });

    test('低等级偶然答错不会拉低已达标的高等级', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b1);
      for (final (level, isCorrect) in [
        (b1, true),
        (b1, true),
        (b1, false),
        (b2, true),
        (b2, true),
      ]) {
        engine.recordAnswer(level, isCorrect: isCorrect);
      }
      expect(engine.level, EnglishLevel.b2);
    });

    test('只答对一题不算达标', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b1);
      _answer(engine, [true, true]); // B1、B2 各一题
      expect(engine.isLevelConfirmed, isFalse);
      expect(engine.level, EnglishLevel.b1, reason: '取答过的最低一级');
    });

    test('没有等级达标且没考过 A1 时，不会直接判为 Pre-A1', () {
      final engine = AssessmentEngine(selfRating: EnglishLevel.b2);
      _answer(engine, [true, false, true, false, false, false]);
      expect(engine.level, EnglishLevel.b1, reason: 'B2 只有 2/4，取低一级');
      expect(engine.isLevelConfirmed, isFalse);
    });
  });

  group('结果范围', () {
    /// 按 (等级, 对错) 直接计分，返回结果的下限与上限。
    (EnglishLevel, EnglishLevel) rangeOf(List<(QuestionLevel, bool)> answers) {
      final engine = AssessmentEngine(selfRating: null);
      for (final (level, isCorrect) in answers) {
        engine.recordAnswer(level, isCorrect: isCorrect);
      }
      return (engine.level, engine.upperLevel);
    }

    const b1Passed = [(b1, true), (b1, true)];

    test('上一级对一半时显示范围，低于一半时只给一级', () {
      expect(rangeOf([...b1Passed, (b2, true), (b2, false)]), (
        EnglishLevel.b1,
        EnglishLevel.b2,
      ));
      expect(rangeOf([...b1Passed, (b2, true), (b2, false), (b2, false)]), (
        EnglishLevel.b1,
        EnglishLevel.b1,
      ));
    });

    test('上一级没考过或只答过一题时，不能排除上一级', () {
      const range = (EnglishLevel.b1, EnglishLevel.b2);
      expect(rangeOf(b1Passed), range);
      expect(rangeOf([...b1Passed, (b2, false)]), range);
      expect(rangeOf([...b1Passed, (b2, true)]), range);
      expect(rangeOf([...b1Passed, (b2, false), (b2, false)]), (
        EnglishLevel.b1,
        EnglishLevel.b1,
      ));
    });

    test('B2 达标但 C1 未定时，上限为 C1+', () {
      expect(rangeOf([(b2, true), (b2, true), (c1, true), (c1, false)]), (
        EnglishLevel.b2,
        EnglishLevel.c1Plus,
      ));
    });

    test('没有等级达标、取低一级时，同样按上一级判断', () {
      expect(rangeOf([(b2, true), (b2, false)]), (
        EnglishLevel.b1,
        EnglishLevel.b2,
      ));
      expect(rangeOf([(b2, false), (b2, false)]), (
        EnglishLevel.b1,
        EnglishLevel.b1,
      ));
    });

    test('Pre-A1 和 C1+ 只给单一等级', () {
      expect(rangeOf([(a1, true), (a1, false)]), (
        EnglishLevel.preA1,
        EnglishLevel.preA1,
      ));
      expect(rangeOf([(c1, true), (c1, true)]), (
        EnglishLevel.c1Plus,
        EnglishLevel.c1Plus,
      ));
    });
  });

  group('首次确认', () {
    /// 逐题作答，返回首次确认时的题数和水平。
    (int, EnglishLevel)? firstConfirmed(
      EnglishLevel rating,
      List<bool> answers,
    ) {
      final engine = AssessmentEngine(selfRating: rating);
      for (final isCorrect in answers) {
        _answerNext(engine, isCorrect);
        if (engine.isLevelConfirmed) {
          return (engine.answeredCount, engine.level);
        }
      }
      return null;
    }

    test('本级达标且上一级未通过时确认', () {
      expect(firstConfirmed(EnglishLevel.b2, [true, false, true]), (
        3,
        EnglishLevel.b2,
      ));
      expect(
        firstConfirmed(EnglishLevel.c1Plus, [false, false, true, false, true]),
        (5, EnglishLevel.b1),
      );
    });

    test('最高档连对两道 C1、最低档连错两道 A1 即可确认', () {
      expect(firstConfirmed(EnglishLevel.c1Plus, [true, true]), (
        2,
        EnglishLevel.c1Plus,
      ));
      expect(firstConfirmed(EnglishLevel.b1, List.filled(4, true)), (
        4,
        EnglishLevel.c1Plus,
      ));
      expect(firstConfirmed(EnglishLevel.preA1, [false, false]), (
        2,
        EnglishLevel.preA1,
      ));
    });

    test('A1 一对一错时证据不足，不确认', () {
      expect(firstConfirmed(EnglishLevel.a1, [false, true]), isNull);
    });
  });

  test('首选等级没有题目时由近到远改选，并按实际等级计分', () {
    final engine = AssessmentEngine(selfRating: EnglishLevel.b2);
    expect(engine.nextLevels, [b2, b1, c1, a2, a1]);
    engine.recordAnswer(b1, isCorrect: true);
    engine.recordAnswer(b1, isCorrect: true);
    expect(engine.level, EnglishLevel.b1);
    expect(engine.nextLevels.first, b2);
  });

  test('穷举所有自评与 10 题对错组合，规则始终成立', () {
    const total = 1 << AssessmentEngine.maxQuestions;
    for (final rating in [null, ...EnglishLevel.values]) {
      for (var pattern = 0; pattern < total; pattern++) {
        final engine = AssessmentEngine(selfRating: rating);
        final answered = List.filled(QuestionLevel.values.length, 0);
        final correct = List.filled(QuestionLevel.values.length, 0);
        bool isPassing(int i) => correct[i] * 10 >= answered[i] * 6;
        final path = StringBuffer('自评=$rating');
        while (!engine.hasReachedLimit) {
          final isCorrect = pattern >> engine.answeredCount & 1 == 1;
          final level = engine.nextLevels.first;
          final predicted = engine.levelAfter(level, isCorrect: isCorrect);
          engine.recordAnswer(level, isCorrect: isCorrect);
          path.write(' ${level.apiValue}${isCorrect ? '对' : '错'}');
          answered[level.index]++;
          if (isCorrect) correct[level.index]++;

          final step = engine.nextLevels.first.index - level.index;
          if (engine.nextLevels.first != predicted ||
              (isCorrect ? step < 0 || step > 1 : step > 0 || step < -1)) {
            fail('升降级错误：$path');
          }
          final passed = [
            for (var i = 0; i < answered.length; i++)
              if (answered[i] >= 2 && isPassing(i)) i,
          ];
          final result = engine.level;
          if (passed.isNotEmpty) {
            // QuestionLevel 从 A1 开始，EnglishLevel 多一档 Pre-A1。
            if (result.index != passed.last + 1) fail('水平错误：$path');
          } else if (result == EnglishLevel.preA1 &&
              (answered[0] == 0 || isPassing(0))) {
            fail('没有依据就判为 Pre-A1：$path');
          }
          final span = engine.upperLevel.index - result.index;
          final isMiddle =
              result != EnglishLevel.preA1 && result != EnglishLevel.c1Plus;
          final isAboveOpen =
              isMiddle &&
              (answered[result.index] < 2 ||
                  correct[result.index] * 2 >= answered[result.index]);
          if (span != (isAboveOpen ? 1 : 0)) fail('结果范围错误：$path');
          if (engine.isLevelConfirmed) {
            final isSupported = switch (result) {
              EnglishLevel.preA1 => answered[0] >= 2 && !isPassing(0),
              EnglishLevel.c1Plus => answered[4] >= 2 && isPassing(4),
              _ => answered[result.index] > 0 && !isPassing(result.index),
            };
            if (!isSupported) fail('证据不足就确认：$path');
          }
        }
        if (pattern == total - 1 && engine.level != EnglishLevel.c1Plus) {
          fail('全部答对应为 C1+：$path');
        }
        if (pattern == 0 && engine.level != EnglishLevel.preA1) {
          fail('全部答错应为 Pre-A1：$path');
        }
      }
    }
  });

  // 与算法文档中的模拟结论对照，防止规则或门槛被改错。
  test('模拟测评的题数和准确率符合算法文档', () {
    const runs = 400;
    final random = math.Random(20261227);
    var count = 0;
    var exact = 0;
    var near = 0;
    var over = 0;
    var confirmed = 0;
    var confirmedQuestions = 0;
    var confirmedExact = 0;
    var confirmedNear = 0;
    var confirmedOver = 0;
    // 自评准确、偏高一级、偏高两级、偏低一级、不确定各占五分之一。
    for (final offset in [0, 1, 2, -1, null]) {
      for (final truth in EnglishLevel.values) {
        final rating = offset == null
            ? null
            : EnglishLevel.values[(truth.index + offset).clamp(0, 5)];
        for (var i = 0; i < runs; i++) {
          final run = _simulate(random, truth, rating);
          count++;
          final difference = run.result.index - truth.index;
          if (difference == 0) exact++;
          if (difference.abs() <= 1) near++;
          if (difference > 0) over++;
          if (run.firstResult case final first?) {
            confirmed++;
            confirmedQuestions += run.firstCount!;
            final difference = first.index - truth.index;
            if (difference == 0) confirmedExact++;
            if (difference.abs() <= 1) confirmedNear++;
            if (difference > 0) confirmedOver++;
          }
        }
      }
    }
    final summary =
        '满题：准确=${exact / count} 差一级内=${near / count} 高估=${over / count}；'
        '首次确认：比例=${confirmed / count} 题数=${confirmedQuestions / confirmed} '
        '准确=${confirmedExact / confirmed} 差一级内=${confirmedNear / confirmed} '
        '高估=${confirmedOver / confirmed}';
    printOnFailure(summary);
    expect(exact / count, greaterThan(0.5));
    expect(near / count, greaterThan(0.92));
    expect(over / count, lessThan(0.19));
    expect(confirmed / count, greaterThan(0.97));
    expect(confirmedQuestions / confirmed, inInclusiveRange(4, 5));
    expect(confirmedNear / confirmed, greaterThan(0.9));
  });
}
