import '../../english_level/domain/english_level.dart';
import 'assessment_question.dart';

/// 答错或没听懂的题，以及已下载的音频。
typedef AssessmentMistake = ({AssessmentQuestion question, String audioPath});

/// 按与测评结果 [level] 的难度接近程度排列，用于挑选适合精听的错题。
///
/// 依次为同级、高一级、低一级、高两级、低两级……；同一难度保持作答顺序。
List<AssessmentMistake> closestToLevel(
  List<AssessmentMistake> mistakes,
  EnglishLevel level,
) {
  int rank(AssessmentMistake mistake) {
    // EnglishLevel 比 QuestionLevel 多一个 Pre-A1，序号相差一。
    final above = mistake.question.level.index + 1 - level.index;
    return above > 0 ? above * 2 - 1 : -above * 2;
  }

  // List.sort 不保证稳定，按名次分组取出。
  final ranks = mistakes.map(rank).toSet().toList()..sort();
  return [
    for (final value in ranks)
      ...mistakes.where((mistake) => rank(mistake) == value),
  ];
}
