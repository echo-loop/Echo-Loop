import 'assessment_question.dart';

/// 答错或没听懂的题，以及已下载的音频。
typedef AssessmentMistake = ({AssessmentQuestion question, String audioPath});

/// 从难到易排列；等级相同时，音频较长的句子通常更难，排在前面。
List<AssessmentMistake> hardestFirst(Iterable<AssessmentMistake> mistakes) =>
    mistakes.toList()..sort((a, b) {
      final byLevel = b.question.level.index.compareTo(a.question.level.index);
      return byLevel != 0
          ? byLevel
          : b.question.duration.compareTo(a.question.duration);
    });
