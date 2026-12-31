/// 逐句练习流程状态
library;

import 'sentence_practice_flow_phase.dart';

/// 逐句练习流程状态
class SentencePracticeFlowState {
  /// 当前阶段
  final SentencePracticeFlowPhase phase;

  /// 当前句索引（0-based）
  final int sentenceIndex;

  /// 句子总数
  final int totalSentences;

  /// 当前遍次（0-based）
  final int repeatIndex;

  /// 当前句总遍数。`0` 表示无限重复当前句。
  final int totalRepeats;

  /// 流程令牌（异步回调校验用）
  final int flowToken;

  const SentencePracticeFlowState({
    this.phase = const SentencePracticeIdle(),
    this.sentenceIndex = 0,
    this.totalSentences = 0,
    this.repeatIndex = 0,
    this.totalRepeats = 1,
    this.flowToken = 0,
  });

  SentencePracticeFlowState copyWith({
    SentencePracticeFlowPhase? phase,
    int? sentenceIndex,
    int? totalSentences,
    int? repeatIndex,
    int? totalRepeats,
    int? flowToken,
  }) {
    return SentencePracticeFlowState(
      phase: phase ?? this.phase,
      sentenceIndex: sentenceIndex ?? this.sentenceIndex,
      totalSentences: totalSentences ?? this.totalSentences,
      repeatIndex: repeatIndex ?? this.repeatIndex,
      totalRepeats: totalRepeats ?? this.totalRepeats,
      flowToken: flowToken ?? this.flowToken,
    );
  }

  bool get isFirstSentence => sentenceIndex <= 0;

  bool get isLastSentence => sentenceIndex >= totalSentences - 1;

  bool get isInfiniteRepeat => totalRepeats == 0;

  bool get isLastRepeat => !isInfiniteRepeat && repeatIndex >= totalRepeats - 1;

  bool get isCountingDown => phase is SentencePracticeWaitingInterval;

  bool get isWaitingForUser => phase is SentencePracticeWaitingForUser;
}
