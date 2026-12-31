/// 用户对一句话的一次听写作答。
library;

import 'dart:math' as math;

import 'cloze_exercise.dart';
import 'dictation_grader.dart';
import 'dictation_word.dart';
import 'sentence_practice_mode.dart';

/// 作答状态：先填写，检查后只读；重做回到空白状态。
sealed class DictationAttempt {
  const DictationAttempt({required this.isChecked});

  /// 为 [mode] 创建空白作答。相同参数得到相同题目。
  factory DictationAttempt.start({
    required SentencePracticeMode mode,
    required String text,
    required int blankRatioPercent,
  }) {
    ClozeExercise exercise() => ClozeExercise.generate(
      text: text,
      blankRatioPercent: blankRatioPercent,
    );
    return switch (mode) {
      SentencePracticeMode.fullDictation => FullDictationAttempt(
        reference: text,
      ),
      SentencePracticeMode.typedCloze => TypedClozeAttempt.empty(exercise()),
      SentencePracticeMode.wordBankCloze => WordBankClozeAttempt.empty(
        exercise(),
      ),
      SentencePracticeMode.blindListening => throw ArgumentError.value(
        mode,
        'mode',
        '盲听没有作答内容',
      ),
    };
  }

  /// 是否已检查并显示答案。
  final bool isChecked;

  /// 用户是否还没有填写任何内容。
  bool get isBlank;

  int get correctCount;

  int get totalCount;

  bool get isPerfect;

  DictationAttempt checked();

  DictationAttempt restarted();
}

/// 完整听写作答。
final class FullDictationAttempt extends DictationAttempt {
  FullDictationAttempt({
    required this.reference,
    this.input = '',
    super.isChecked = false,
  });

  final String reference;
  final String input;

  /// 判分结果，仅在检查后读取。
  late final DictationGrade grade = gradeDictation(
    reference: reference,
    input: input,
  );

  FullDictationAttempt withInput(String value) =>
      FullDictationAttempt(reference: reference, input: value);

  @override
  bool get isBlank => input.trim().isEmpty;

  @override
  int get correctCount => grade.correctCount;

  @override
  int get totalCount => grade.totalCount;

  @override
  bool get isPerfect => grade.isPerfect;

  @override
  FullDictationAttempt checked() =>
      FullDictationAttempt(reference: reference, input: input, isChecked: true);

  @override
  FullDictationAttempt restarted() =>
      FullDictationAttempt(reference: reference);
}

/// 两种填空作答的共同部分，结果展示只依赖这一层。
sealed class ClozeAttempt extends DictationAttempt {
  const ClozeAttempt({required this.exercise, required super.isChecked});

  final ClozeExercise exercise;

  /// 第 [blankIndex] 个空的填写内容，未填写为空字符串。
  String answerAt(int blankIndex);

  bool isCorrectAt(int blankIndex) =>
      normalizeDictationAnswer(answerAt(blankIndex)) ==
      exercise.blanks[blankIndex].normalized;

  Iterable<int> get _blankIndexes =>
      Iterable<int>.generate(exercise.blanks.length);

  @override
  bool get isBlank =>
      _blankIndexes.every((index) => answerAt(index).trim().isEmpty);

  @override
  int get correctCount => _blankIndexes.where(isCorrectAt).length;

  @override
  int get totalCount => exercise.blanks.length;

  @override
  bool get isPerfect => correctCount == totalCount;
}

/// 填空听写作答。
final class TypedClozeAttempt extends ClozeAttempt {
  const TypedClozeAttempt({
    required super.exercise,
    required this.answers,
    super.isChecked = false,
  });

  TypedClozeAttempt.empty(ClozeExercise exercise)
    : this(
        exercise: exercise,
        answers: List.filled(exercise.blanks.length, ''),
      );

  final List<String> answers;

  @override
  String answerAt(int blankIndex) => answers[blankIndex];

  TypedClozeAttempt withAnswer(int blankIndex, String value) =>
      TypedClozeAttempt(
        exercise: exercise,
        answers: [...answers]..[blankIndex] = value,
      );

  @override
  TypedClozeAttempt checked() =>
      TypedClozeAttempt(exercise: exercise, answers: answers, isChecked: true);

  @override
  TypedClozeAttempt restarted() => TypedClozeAttempt.empty(exercise);
}

/// 选词填空作答。
final class WordBankClozeAttempt extends ClozeAttempt {
  const WordBankClozeAttempt({
    required super.exercise,
    required this.options,
    required this.placements,
    required this.activeBlank,
    super.isChecked = false,
  });

  /// 候选词即各空答案的乱序排列；打乱结果由句子决定，重建界面时不变。
  factory WordBankClozeAttempt.empty(ClozeExercise exercise) {
    final options = [for (final blank in exercise.blanks) blank.text]
      ..shuffle(math.Random(stableTextSeed(exercise.text) ^ 0x5bd1e995));
    return WordBankClozeAttempt(
      exercise: exercise,
      options: List.unmodifiable(options),
      placements: List.filled(exercise.blanks.length, null),
      activeBlank: exercise.blanks.isEmpty ? null : 0,
    );
  }

  final List<String> options;

  /// 每个空填入的候选词下标，未填写为 null。候选词可能重复，因此记录下标而不是文本。
  final List<int?> placements;

  /// 下一个点选的候选词会填入的空；全部填满时为 null。
  final int? activeBlank;

  bool isOptionUsed(int optionIndex) => placements.contains(optionIndex);

  @override
  String answerAt(int blankIndex) {
    final option = placements[blankIndex];
    return option == null ? '' : options[option];
  }

  /// 把候选词填入 [activeBlank]，再移到其后的空位；候选词已使用或已填满时不变。
  WordBankClozeAttempt withOptionPlaced(int optionIndex) {
    final blank = activeBlank;
    if (blank == null || isOptionUsed(optionIndex)) return this;
    final next = [...placements]..[blank] = optionIndex;
    final following = next.indexOf(null, blank);
    final target = following < 0 ? next.indexOf(null) : following;
    return _copyWith(placements: next, activeBlank: target < 0 ? null : target);
  }

  /// 选中一个空作为填写目标；已填的词退回候选。
  WordBankClozeAttempt withBlankSelected(int blankIndex) => _copyWith(
    placements: [...placements]..[blankIndex] = null,
    activeBlank: blankIndex,
  );

  WordBankClozeAttempt _copyWith({
    required List<int?> placements,
    required int? activeBlank,
    bool isChecked = false,
  }) => WordBankClozeAttempt(
    exercise: exercise,
    options: options,
    placements: placements,
    activeBlank: activeBlank,
    isChecked: isChecked,
  );

  @override
  WordBankClozeAttempt checked() => _copyWith(
    placements: placements,
    activeBlank: activeBlank,
    isChecked: true,
  );

  @override
  WordBankClozeAttempt restarted() => WordBankClozeAttempt.empty(exercise);
}
