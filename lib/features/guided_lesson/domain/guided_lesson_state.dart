import 'guided_lesson.dart';

/// 引导步骤，按顺序进行，不能跳过。
enum GuidedLessonStep {
  /// 不看字幕，盲听一遍整句。
  listen('listen'),

  /// 点「意群」按钮，把句子拆成几段。
  showGroups('show_groups'),

  /// 点一个意群，单独听这一段。
  playGroup('play_group'),

  /// 打开整句解析。
  openAnalysis('open_analysis'),

  /// 阅读整句解析，确认听懂。
  readAnalysis('read_analysis'),

  /// 已完成，显示后续的学习方法。
  completed('completed');

  const GuidedLessonStep(this.analyticsName);

  final String analyticsName;
}

/// 正在播放的片段。
sealed class LessonPlayback {
  const LessonPlayback();
}

class SentencePlayback extends LessonPlayback {
  const SentencePlayback();
}

class GroupPlayback extends LessonPlayback {
  const GroupPlayback(this.group);

  final LessonSenseGroup group;
}

class GuidedLessonState {
  const GuidedLessonState({
    this.step = GuidedLessonStep.listen,
    this.playback,
    this.playedGroups = const {},
    this.failedPlayback,
  });

  final GuidedLessonStep step;

  /// 未在播放时为 null。
  final LessonPlayback? playback;

  final Set<LessonSenseGroup> playedGroups;

  /// 播放失败的片段，重试或继续后清除。
  final LessonPlayback? failedPlayback;

  /// 盲听完才显示字幕。
  bool get isTranscriptVisible => step != GuidedLessonStep.listen;

  bool get canTapGroups =>
      step.index >= GuidedLessonStep.playGroup.index && !isCompleted;

  /// 引导操作已走完，用户可以自由使用页面上的所有功能。
  bool get isExploring => step == GuidedLessonStep.readAnalysis;

  bool get isCompleted => step == GuidedLessonStep.completed;

  GuidedLessonState copyWith({
    GuidedLessonStep? step,
    LessonPlayback? Function()? playback,
    Set<LessonSenseGroup>? playedGroups,
    LessonPlayback? Function()? failedPlayback,
  }) => GuidedLessonState(
    step: step ?? this.step,
    playback: playback == null ? this.playback : playback(),
    playedGroups: playedGroups ?? this.playedGroups,
    failedPlayback: failedPlayback == null
        ? this.failedPlayback
        : failedPlayback(),
  );
}
