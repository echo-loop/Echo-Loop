/// 逐句练习流程阶段状态机
///
/// 表达逐句练习的顶层阶段，每个阶段互斥。
library;

/// 逐句练习流程阶段
sealed class SentencePracticeFlowPhase {
  const SentencePracticeFlowPhase();
}

/// 空闲（未开始或已停止）
class SentencePracticeIdle extends SentencePracticeFlowPhase {
  const SentencePracticeIdle();
}

/// 播放原句中
class SentencePracticePlayingPrompt extends SentencePracticeFlowPhase {
  const SentencePracticePlayingPrompt();
}

/// 倒计时等待
class SentencePracticeWaitingInterval extends SentencePracticeFlowPhase {
  /// 倒计时剩余时间
  final Duration remaining;

  /// 倒计时总时长
  final Duration total;

  /// 是否暂停
  final bool isPaused;

  /// 是否为句间停顿
  final bool isBetweenSentences;

  const SentencePracticeWaitingInterval({
    required this.remaining,
    required this.total,
    required this.isBetweenSentences,
    this.isPaused = false,
  });

  SentencePracticeWaitingInterval copyWith({
    Duration? remaining,
    Duration? total,
    bool? isPaused,
    bool? isBetweenSentences,
  }) {
    return SentencePracticeWaitingInterval(
      remaining: remaining ?? this.remaining,
      total: total ?? this.total,
      isPaused: isPaused ?? this.isPaused,
      isBetweenSentences: isBetweenSentences ?? this.isBetweenSentences,
    );
  }
}

/// 等待用户操作
class SentencePracticeWaitingForUser extends SentencePracticeFlowPhase {
  /// 等待原因
  final SentencePracticeWaitingReason reason;

  const SentencePracticeWaitingForUser(this.reason);
}

/// 等待用户原因
enum SentencePracticeWaitingReason {
  /// 用户主动交互
  userInteraction,
}

/// 整个会话完成
class SentencePracticeSessionCompleted extends SentencePracticeFlowPhase {
  const SentencePracticeSessionCompleted();
}
