import 'dart:math' as math;

import '../../english_level/domain/english_level.dart';
import 'assessment_question.dart';

/// 可信度分档；界面只显示文字，不显示百分比。
enum AssessmentConfidence { evaluating, high, veryHigh }

/// 某一时刻的水平估计。
class AssessmentEstimate {
  const AssessmentEstimate({
    required this.low,
    required this.high,
    required this.confidenceValue,
    required this.theta,
  });

  final EnglishLevel low;
  final EnglishLevel high;

  /// 相邻两级概率和的最大值。
  final double confidenceValue;

  /// 能力期望值，仅用于记录。
  final double theta;

  AssessmentConfidence get confidence => switch (confidenceValue) {
    >= AssessmentEngine.finishThreshold => AssessmentConfidence.veryHigh,
    >= AssessmentEngine.resultThreshold => AssessmentConfidence.high,
    _ => AssessmentConfidence.evaluating,
  };
}

/// 自适应听力测评算法：贝叶斯更新能力分布，并挑选最能缩小不确定性的等级。
///
/// 不依赖界面、网络和存储。能力 θ 以等级为单位，Pre-A1 为 -1，C1+ 为 4，
/// 每级覆盖中心值上下 0.5，两端以外归入最近的等级。
class AssessmentEngine {
  /// [selfRating] 为 null 表示用户不确定自己的水平，此时不做任何预设。
  AssessmentEngine({required this.selfRating})
    : _posterior = _createPrior(selfRating);

  /// 达到后可以查看结果。
  static const resultThreshold = 0.85;

  /// 达到后自动结束。
  static const finishThreshold = 0.95;
  static const maxQuestions = 12;
  static const _priorDeviation = 2.0;

  static const _gridSize = 141;
  static const _stepsPerLevel = 20;

  /// θ = -1.5（Pre-A1 的下边界）对应的网格序号。
  static const _firstBoundary = 10;

  final EnglishLevel? selfRating;
  List<double> _posterior;
  int _answeredCount = 0;

  int get answeredCount => _answeredCount;

  bool get hasReachedLimit => _answeredCount >= maxQuestions;

  static double _thetaAt(int index) => -2 + index / _stepsPerLevel;

  static double _centerOf(EnglishLevel level) => level.index - 1;

  /// 用整数计算边界，避免浮点误差影响恰好落在边界上的点。
  static EnglishLevel _levelAt(int index) {
    final position = (index - _firstBoundary) ~/ _stepsPerLevel;
    return EnglishLevel.values[position.clamp(
      0,
      EnglishLevel.values.length - 1,
    )];
  }

  static List<double> _createPrior(EnglishLevel? selfRating) {
    if (selfRating == null) {
      return List.filled(_gridSize, 1 / _gridSize);
    }
    final center = _centerOf(selfRating);
    return _normalize([
      for (var i = 0; i < _gridSize; i++)
        math.exp(-0.5 * math.pow((_thetaAt(i) - center) / _priorDeviation, 2)),
    ]);
  }

  static List<double> _normalize(List<double> weights) {
    final total = weights.fold<double>(0, (sum, weight) => sum + weight);
    return [for (final weight in weights) weight / total];
  }

  static double _correctProbability(double theta, ItemParameters item) =>
      item.guessing +
      (1 - item.guessing) /
          (1 + math.exp(-item.discrimination * (theta - item.difficulty)));

  /// 记录一次作答；“不确定”按答错处理。
  void recordAnswer(ItemParameters item, {required bool isCorrect}) {
    _posterior = _updated(_posterior, item, isCorrect: isCorrect);
    _answeredCount++;
  }

  static List<double> _updated(
    List<double> distribution,
    ItemParameters item, {
    required bool isCorrect,
  }) => _normalize([
    for (var i = 0; i < _gridSize; i++)
      distribution[i] *
          (isCorrect
              ? _correctProbability(_thetaAt(i), item)
              : 1 - _correctProbability(_thetaAt(i), item)),
  ]);

  AssessmentEstimate get estimate {
    final probabilities = List.filled(EnglishLevel.values.length, 0.0);
    var theta = 0.0;
    for (var i = 0; i < _gridSize; i++) {
      probabilities[_levelAt(i).index] += _posterior[i];
      theta += _posterior[i] * _thetaAt(i);
    }
    var best = 0;
    double pairSum(int index) =>
        probabilities[index] + probabilities[index + 1];
    for (var i = 1; i < probabilities.length - 1; i++) {
      if (pairSum(i) > pairSum(best)) best = i;
    }
    var low = EnglishLevel.values[best];
    var high = EnglishLevel.values[best + 1];
    // 最低和最高档足够确定时只显示这一档。
    if (probabilities.first >= resultThreshold) high = low = EnglishLevel.preA1;
    if (probabilities.last >= resultThreshold) low = high = EnglishLevel.c1Plus;
    return AssessmentEstimate(
      low: low,
      high: high,
      confidenceValue: pairSum(best),
      theta: theta,
    );
  }

  /// 按优先顺序排列下一题的等级；首选没有可用题目时依次尝试后面的。
  List<QuestionLevel> get nextLevels => _answeredCount == 0
      ? _firstLevels()
      : _rankByExpectedVariance(_posterior);

  /// 假设当前题答对或答错后的下一题等级，用于提前加载。
  QuestionLevel levelAfter(ItemParameters item, {required bool isCorrect}) =>
      _rankByExpectedVariance(_updated(_posterior, item, isCorrect: isCorrect))
          .first;

  /// 首题使用自评等级，其余按与它的距离从近到远。
  List<QuestionLevel> _firstLevels() {
    final target = switch (selfRating) {
      null => QuestionLevel.a2,
      EnglishLevel.preA1 || EnglishLevel.a1 => QuestionLevel.a1,
      EnglishLevel.a2 => QuestionLevel.a2,
      EnglishLevel.b1 => QuestionLevel.b1,
      EnglishLevel.b2 => QuestionLevel.b2,
      EnglishLevel.c1Plus => QuestionLevel.c1,
    };
    int distance(QuestionLevel level) => (level.index - target.index).abs();
    return _sortedLevels((level) => distance(level).toDouble());
  }

  static List<QuestionLevel> _rankByExpectedVariance(
    List<double> distribution,
  ) => _sortedLevels((level) {
    final item = ItemParameters(difficulty: level.defaultDifficulty);
    var correct = 0.0;
    for (var i = 0; i < _gridSize; i++) {
      correct += distribution[i] * _correctProbability(_thetaAt(i), item);
    }
    return correct * _variance(_updated(distribution, item, isCorrect: true)) +
        (1 - correct) *
            _variance(_updated(distribution, item, isCorrect: false));
  });

  static List<QuestionLevel> _sortedLevels(
    double Function(QuestionLevel level) score,
  ) {
    final scores = {
      for (final level in QuestionLevel.values) level: score(level),
    };
    return QuestionLevel.values.toList()..sort((a, b) {
      final order = scores[a]!.compareTo(scores[b]!);
      return order != 0 ? order : a.index.compareTo(b.index);
    });
  }

  static double _variance(List<double> distribution) {
    var mean = 0.0;
    var square = 0.0;
    for (var i = 0; i < _gridSize; i++) {
      final theta = _thetaAt(i);
      mean += distribution[i] * theta;
      square += distribution[i] * theta * theta;
    }
    return square - mean * mean;
  }
}
