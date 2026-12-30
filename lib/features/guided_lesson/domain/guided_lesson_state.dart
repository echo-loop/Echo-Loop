/// 引导步骤，按顺序进行，不能跳过。
enum GuidedLessonStep {
  /// 听一遍整句。
  listen('listen'),

  /// 点一个意群，单独听这一段。
  playGroup('play_group'),

  /// 打开这个意群的解析。
  openGroupNote('open_group_note'),

  /// 打开整句解析。
  openAnalysis('open_analysis'),

  /// 阅读整句解析，确认看懂。
  readAnalysis('read_analysis'),

  /// 已完成，显示后续的学习方法。
  completed('completed');

  const GuidedLessonStep(this.analyticsName);

  final String analyticsName;

  /// 需要用户操作的步骤数。
  static int get actionCount => values.length - 1;
}

/// 正在播放的片段。
sealed class LessonPlayback {
  const LessonPlayback();
}

class SentencePlayback extends LessonPlayback {
  const SentencePlayback();
}

class GroupPlayback extends LessonPlayback {
  const GroupPlayback(this.index);

  final int index;
}

class GuidedLessonState {
  const GuidedLessonState({
    this.step = GuidedLessonStep.listen,
    this.playback,
    this.selectedGroup,
    this.playedGroups = const {},
    this.failedPlayback,
  });

  final GuidedLessonStep step;

  /// 未在播放时为 null。
  final LessonPlayback? playback;

  /// 最近一次点击的意群，其解析会显示在句子下方。
  final int? selectedGroup;
  final Set<int> playedGroups;

  /// 播放失败的片段，重试或继续后清除。
  final LessonPlayback? failedPlayback;

  bool get canTapGroups =>
      step.index >= GuidedLessonStep.playGroup.index &&
      step != GuidedLessonStep.completed;

  /// 播放完一个意群后才出现「意群解析」按钮。
  bool get canOpenGroupNote => step == GuidedLessonStep.openGroupNote;

  bool get isGroupNoteOpen =>
      selectedGroup != null &&
      step.index > GuidedLessonStep.openGroupNote.index;

  bool get canOpenAnalysis => step == GuidedLessonStep.openAnalysis;

  bool get isAnalysisOpen => step.index > GuidedLessonStep.openAnalysis.index;

  bool get isCompleted => step == GuidedLessonStep.completed;

  GuidedLessonState copyWith({
    GuidedLessonStep? step,
    LessonPlayback? Function()? playback,
    int? selectedGroup,
    Set<int>? playedGroups,
    LessonPlayback? Function()? failedPlayback,
  }) => GuidedLessonState(
    step: step ?? this.step,
    playback: playback == null ? this.playback : playback(),
    selectedGroup: selectedGroup ?? this.selectedGroup,
    playedGroups: playedGroups ?? this.playedGroups,
    failedPlayback: failedPlayback == null
        ? this.failedPlayback
        : failedPlayback(),
  );
}
