import '../../english_level/domain/english_level.dart';
import 'assessment_question.dart';

/// 听力测评算法：答对往上试，答错看正确率决定是否退回，用同一门槛判定水平。
///
/// 不依赖界面、网络和存储。完整规则与取舍见
/// `docs/level-assessment-algorithm.md`，修改规则时需同步更新。
class AssessmentEngine {
  /// [selfRating] 为 null 表示用户不确定自己的水平；自评只决定第一题的等级。
  AssessmentEngine({required this.selfRating})
    : _targetLevel = startLevel(selfRating);

  /// 正确率达到后才升级，低于时才降级；也是判定达标的门槛。
  static const passRate = 0.6;

  /// 一个等级至少答过几题才能判定达标或不达标。
  static const minAnswersPerLevel = 2;

  /// 答够题数且正确率低于此值时，可以确定没有达到该级。
  static const clearFailRate = 0.5;
  static const maxQuestions = 10;

  final EnglishLevel? selfRating;
  final _records = {
    for (final level in QuestionLevel.values) level: const _LevelRecord(),
  };
  QuestionLevel _targetLevel;
  int _answeredCount = 0;

  int get answeredCount => _answeredCount;

  bool get hasReachedLimit => _answeredCount >= maxQuestions;

  /// 第一题的等级；开始前可据此提前加载。
  static QuestionLevel startLevel(EnglishLevel? selfRating) =>
      switch (selfRating) {
        null => QuestionLevel.a2,
        EnglishLevel.preA1 || EnglishLevel.a1 => QuestionLevel.a1,
        EnglishLevel.a2 => QuestionLevel.a2,
        EnglishLevel.b1 => QuestionLevel.b1,
        EnglishLevel.b2 => QuestionLevel.b2,
        EnglishLevel.c1Plus => QuestionLevel.c1,
      };

  /// 记录一次作答；选“没听懂”按答错处理。
  ///
  /// [level] 是实际出题的等级，首选等级没有题目时可能与预期不同。
  void recordAnswer(QuestionLevel level, {required bool isCorrect}) {
    _targetLevel = levelAfter(level, isCorrect: isCorrect);
    _records[level] = _records[level]!.adding(isCorrect: isCorrect);
    _answeredCount++;
  }

  /// 假设 [level] 的当前题答对或答错后的下一题等级，也用于提前加载。
  QuestionLevel levelAfter(QuestionLevel level, {required bool isCorrect}) {
    final isPassing = _records[level]!.adding(isCorrect: isCorrect).isPassing;
    // 答对但正确率不足，或偶然答错但正确率仍够时，留在本级再确认。
    if (isCorrect != isPassing) return level;
    final index = level.index + (isCorrect ? 1 : -1);
    return QuestionLevel.values[index.clamp(
      0,
      QuestionLevel.values.length - 1,
    )];
  }

  /// 按优先顺序排列下一题的等级；首选没有可用题目时由近到远尝试其他等级。
  List<QuestionLevel> get nextLevels {
    int distance(QuestionLevel level) =>
        (level.index - _targetLevel.index).abs();
    return QuestionLevel.values.toList()..sort((a, b) {
      final order = distance(a).compareTo(distance(b));
      return order != 0 ? order : a.index.compareTo(b.index);
    });
  }

  /// 达标的最高等级；没有时为 null。
  QuestionLevel? get _highestPassed {
    for (final level in QuestionLevel.values.reversed) {
      final record = _records[level]!;
      if (record.answered >= minAnswersPerLevel && record.isPassing) {
        return level;
      }
    }
    return null;
  }

  /// 根据目前作答得出的水平，即结果范围的下限；至少答过一题后才能读取。
  EnglishLevel get level {
    if (_highestPassed case final passed?) return _resultOf(passed);
    // 没有等级达标时看答过的最低一级：答对了取该级，否则取低一级。
    // 不能一律算作 Pre-A1，否则没考过 A1 的用户也会得到最低档。
    final lowest = QuestionLevel.values.firstWhere(
      (level) => _records[level]!.answered > 0,
      orElse: () => throw StateError('尚未作答，没有测评结果'),
    );
    final result = _resultOf(lowest);
    return _records[lowest]!.isPassing
        ? result
        : EnglishLevel.values[result.index - 1];
  }

  /// 结果范围的上限：还不能确定没有达到上一级时取上一级，否则与 [level] 相同。
  ///
  /// 最低档和最高档始终只给出单一等级。
  EnglishLevel get upperLevel {
    final lower = level;
    if (lower == EnglishLevel.preA1 || lower == EnglishLevel.c1Plus) {
      return lower;
    }
    // QuestionLevel 没有 Pre-A1，同一序号正好是上一级。
    final above = QuestionLevel.values[lower.index];
    return _records[above]!.isClearlyFailed ? lower : _resultOf(above);
  }

  /// 证据是否足以给出 [level]：最高达标等级的上一级未通过，或已到最高、最低档。
  bool get isLevelConfirmed {
    final passed = _highestPassed;
    if (passed == null) return _records[QuestionLevel.a1]!.isClearlyFailed;
    if (passed == QuestionLevel.values.last) return true;
    final above = _records[QuestionLevel.values[passed.index + 1]]!;
    return above.answered > 0 && !above.isPassing;
  }

  static EnglishLevel _resultOf(QuestionLevel level) => switch (level) {
    QuestionLevel.a1 => EnglishLevel.a1,
    QuestionLevel.a2 => EnglishLevel.a2,
    QuestionLevel.b1 => EnglishLevel.b1,
    QuestionLevel.b2 => EnglishLevel.b2,
    QuestionLevel.c1 => EnglishLevel.c1Plus,
  };
}

/// 一个等级的累计作答。
class _LevelRecord {
  const _LevelRecord({this.answered = 0, this.correct = 0});

  final int answered;
  final int correct;

  /// 只在答过题后有意义。
  double get rate => correct / answered;

  bool get isPassing => rate >= AssessmentEngine.passRate;

  bool get isClearlyFailed =>
      answered >= AssessmentEngine.minAnswersPerLevel &&
      rate < AssessmentEngine.clearFailRate;

  _LevelRecord adding({required bool isCorrect}) => _LevelRecord(
    answered: answered + 1,
    correct: correct + (isCorrect ? 1 : 0),
  );
}
