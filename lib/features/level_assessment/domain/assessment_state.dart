import '../../english_level/domain/english_level.dart';
import 'assessment_question.dart';

/// 用户从哪里进入测评。
enum AssessmentSource {
  /// 用户自己打开。
  user,

  /// 由首页的测评提醒进入。
  reminder,
}

/// 测评页面的状态。
sealed class AssessmentState {
  const AssessmentState();
}

/// 选择自评等级。
class SelfRatingState extends AssessmentState {
  const SelfRatingState();
}

/// 答题中。
class AnsweringState extends AssessmentState {
  const AnsweringState({
    this.question,
    this.hasLoadError = false,
    this.remainingPlays = maxPlays,
    this.isPlaying = false,
    this.hasPlaybackError = false,
    this.canAnswer = false,
    this.selectedOption,
    this.canViewResult = false,
    this.shouldOfferResult = false,
  });

  static const maxPlays = 2;

  /// “没听懂”的选项序号，排在题目选项之后。
  static const unsureOption = AssessmentQuestion.optionCount;

  /// 加载中或加载失败时为 null。
  final AssessmentQuestion? question;
  final bool hasLoadError;
  final int remainingPlays;
  final bool isPlaying;
  final bool hasPlaybackError;

  /// 完整听过一遍后才显示题目、可以作答。
  final bool canAnswer;
  final int? selectedOption;

  /// 水平首次确认后保持为 true。
  final bool canViewResult;

  /// 首次达到要求，需要询问是否查看结果。
  final bool shouldOfferResult;

  bool get canPlay => question != null && !isPlaying && remainingPlays > 0;

  AnsweringState copyWith({
    AssessmentQuestion? question,
    bool? hasLoadError,
    int? remainingPlays,
    bool? isPlaying,
    bool? hasPlaybackError,
    int? selectedOption,
    bool? shouldOfferResult,
  }) => AnsweringState(
    question: question ?? this.question,
    hasLoadError: hasLoadError ?? this.hasLoadError,
    remainingPlays: remainingPlays ?? this.remainingPlays,
    isPlaying: isPlaying ?? this.isPlaying,
    hasPlaybackError: hasPlaybackError ?? this.hasPlaybackError,
    canAnswer: canAnswer,
    selectedOption: selectedOption ?? this.selectedOption,
    canViewResult: canViewResult,
    shouldOfferResult: shouldOfferResult ?? this.shouldOfferResult,
  );
}

/// 已得出并保存结果。
class ResultState extends AssessmentState {
  const ResultState({
    required this.low,
    required this.high,
    required this.canContinue,
    this.isSelfRating = false,
  });

  /// 结果范围；单一等级时两者相同。
  final EnglishLevel low;
  final EnglishLevel high;

  /// 直接采用自评，没有答题。
  final bool isSelfRating;

  /// 未满题数上限，可以接着答题。
  final bool canContinue;
}

/// 中途退出时的处理结果，用于告知用户。
enum AssessmentExit { resultSaved, selfRatingSaved, levelKept, notFinished }
