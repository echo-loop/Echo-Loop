import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../analytics/analytics_service.dart';
import '../../../analytics/models/event_names.dart';
import '../../../providers/pause_other_playback_provider.dart';
import '../../../providers/short_audio_player_provider.dart';
import '../../../services/app_logger.dart';
import '../../../services/pronunciation/local_audio_clip_player.dart';
import '../domain/guided_lesson.dart';
import '../domain/guided_lesson_offer.dart';
import '../domain/guided_lesson_state.dart';
import 'guided_lesson_providers.dart';

const _logTag = 'GuidedLesson';

final guidedLessonControllerProvider = NotifierProvider.autoDispose
    .family<GuidedLessonController, GuidedLessonState, GuidedLessonSession>(
      GuidedLessonController.new,
    );

/// 引导流程：按步骤播放句子、拆分并播放意群、查看解析，并记录完成。
class GuidedLessonController extends Notifier<GuidedLessonState> {
  GuidedLessonController(this._session);

  final GuidedLessonSession _session;
  final _elapsed = Stopwatch();

  /// 每次播放递增，用于丢弃过期的播放回调。
  int _playbackVersion = 0;
  int _playbackFailures = 0;

  GuidedLesson get _lesson => _session.lesson;

  @override
  GuidedLessonState build() {
    final player = ref.read(shortAudioPlayerProvider);
    final analytics = ref.read(analyticsServiceProvider);
    _elapsed.start();
    unawaited(ref.read(pauseOtherPlaybackProvider)());
    AppLogger.log(
      _logTag,
      '开始引导 题目=${_session.candidate.questionId} '
      '大意群=${_lesson.senseGroups.length} '
      '小意群=${_lesson.fineSenseGroups.length}',
    );
    _track(analytics, Events.guidedLessonStarted);
    ref.onDispose(() => unawaited(player.stop()));
    return const GuidedLessonState();
  }

  /// 播放整句，播放中再次点击则停止；第一次完整听完后进入下一步。
  Future<void> toggleSentence() async {
    if (state.isCompleted) return;
    if (state.playback != null) return interruptPlayback();
    await _play(const SentencePlayback(), _lesson.start, _lesson.end);
  }

  /// 点击意群：只播放这一段。
  Future<void> tapGroup(LessonSenseGroup group) async {
    if (!state.canTapGroups) return;
    await _play(GroupPlayback(group), group.start, group.end);
  }

  Future<void> _play(
    LessonPlayback playback,
    Duration start,
    Duration end,
  ) async {
    final version = ++_playbackVersion;
    state = state.copyWith(
      playback: () => playback,
      failedPlayback: () => null,
    );
    final result = await ref
        .read(shortAudioPlayerProvider)
        .playRangeFile(_session.candidate.audioPath, start: start, end: end);
    if (!ref.mounted || version != _playbackVersion) return;
    state = state.copyWith(playback: () => null);
    switch (result) {
      case AudioPlaybackResult.completed:
        _onHeard(playback);
      case AudioPlaybackResult.cancelled:
        break;
      case AudioPlaybackResult.failed:
        _playbackFailures++;
        AppLogger.log(
          _logTag,
          '播放失败 步骤=${state.step.analyticsName} 次数=$_playbackFailures',
        );
        state = state.copyWith(failedPlayback: () => playback);
    }
  }

  void _onHeard(LessonPlayback playback) {
    switch (playback) {
      case SentencePlayback():
        _completeStep(GuidedLessonStep.listen);
      case GroupPlayback(:final group):
        state = state.copyWith(playedGroups: {...state.playedGroups, group});
        _completeStep(GuidedLessonStep.playGroup);
    }
  }

  /// 重新播放失败的片段。
  Future<void> retryPlayback() async {
    switch (state.failedPlayback) {
      case SentencePlayback():
        await toggleSentence();
      case GroupPlayback(:final group):
        await tapGroup(group);
      case null:
        break;
    }
  }

  /// 音频无法播放时仍可继续看讲解，避免用户困在引导里。
  void continueWithoutAudio() {
    final failed = state.failedPlayback;
    if (failed == null) return;
    AppLogger.log(_logTag, '跳过无法播放的音频 步骤=${state.step.analyticsName}');
    state = state.copyWith(failedPlayback: () => null);
    _onHeard(failed);
  }

  /// 应用进入后台时中断播放，步骤保持不变。
  void interruptPlayback() {
    if (state.playback == null) return;
    unawaited(ref.read(shortAudioPlayerProvider).stop());
  }

  void showGroups() => _completeStep(GuidedLessonStep.showGroups);

  void openGroupNote() {
    // 菜单在意群播放时就已出现，不必等播完。
    if (state.playback is GroupPlayback) {
      _completeStep(GuidedLessonStep.playGroup);
      interruptPlayback();
    }
    _completeStep(GuidedLessonStep.openGroupNote);
  }

  /// 关闭意群解析；面板里没播完或播放失败的意群不影响继续。
  void closeGroupNote() {
    interruptPlayback();
    state = state.copyWith(failedPlayback: () => null);
    _completeStep(GuidedLessonStep.readGroupNote);
  }

  void openAnalysis() => _completeStep(GuidedLessonStep.openAnalysis);

  /// 用户确认看懂解析，引导完成。
  Future<void> finish() async {
    if (state.step != GuidedLessonStep.readAnalysis) return;
    interruptPlayback();
    _playbackVersion++;
    state = state.copyWith(playback: () => null, failedPlayback: () => null);
    _completeStep(GuidedLessonStep.readAnalysis);
    final analytics = ref.read(analyticsServiceProvider);
    _track(analytics, Events.guidedLessonCompleted, {
      EventParams.elapsedSeconds: _elapsed.elapsed.inSeconds,
      EventParams.failedCount: _playbackFailures,
    });
    if (_session.isPreview) return;
    try {
      await ref.read(guidedLessonStoreProvider).markCompleted();
    } on Object catch (error, stackTrace) {
      // 没存下来只会让引导以后再出现一次，不阻塞用户。
      AppLogger.log(_logTag, '引导完成记录保存失败: $error\n$stackTrace');
    }
  }

  /// 只有当前步骤能推进；重复播放或重复点击不会改变进度。
  void _completeStep(GuidedLessonStep step) {
    if (state.step != step) return;
    state = state.copyWith(step: GuidedLessonStep.values[step.index + 1]);
    AppLogger.log(
      _logTag,
      '完成步骤 ${step.analyticsName} 用时=${_elapsed.elapsed.inSeconds}秒',
    );
    _track(
      ref.read(analyticsServiceProvider),
      Events.guidedLessonStepCompleted,
      {
        EventParams.step: step.analyticsName,
        EventParams.elapsedSeconds: _elapsed.elapsed.inSeconds,
      },
    );
  }

  void _track(
    AnalyticsService analytics,
    String event, [
    Map<String, Object> params = const {},
  ]) {
    if (_session.isPreview) return;
    unawaited(
      analytics.track(event, {
        EventParams.questionId: _session.candidate.questionId,
        EventParams.questionLevel: _session.candidate.level,
        ...params,
      }),
    );
  }
}
