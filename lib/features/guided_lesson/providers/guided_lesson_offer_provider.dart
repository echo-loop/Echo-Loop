import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../analytics/models/event_names.dart';
import '../../../database/providers.dart' show studyTimeServiceProvider;
import '../../../services/app_logger.dart';
import '../data/guided_lesson_store.dart';
import '../domain/guided_lesson.dart';
import '../domain/guided_lesson_offer.dart';
import 'guided_lesson_providers.dart';

const _logTag = 'GuidedLesson';

/// 累计学习不到这么久才算新用户；老用户已熟悉这些功能，不再打扰。
const newLearnerStudyLimit = Duration(minutes: 30);

/// 获取讲解最多等待的时间，超时后直接显示正常的测评结果。
const lessonPrepareTimeout = Duration(seconds: 6);

/// 最难的题没有讲解时，最多再尝试的题数包含在内。
const _maxCandidates = 3;

final guidedLessonOfferProvider =
    NotifierProvider.autoDispose<GuidedLessonOfferNotifier, GuidedLessonOffer>(
      GuidedLessonOfferNotifier.new,
    );

/// 决定测评结束后是否邀请用户精听错题，并提前取回讲解。
///
/// 任何一步不可用都不邀请，不影响用户查看测评结果。
class GuidedLessonOfferNotifier extends Notifier<GuidedLessonOffer> {
  int _version = 0;

  @override
  GuidedLessonOffer build() => const NoGuidedLesson();

  /// [candidates] 按优先顺序排列，使用第一道有讲解的题。
  Future<void> prepare(
    List<LessonCandidate> candidates, {
    required String locale,
  }) async {
    final version = ++_version;
    final record = ref.read(guidedLessonStoreProvider).read();
    if (record == GuidedLessonRecord.completed) return;
    if (candidates.isEmpty) {
      _reportUnavailable('no_mistake');
      return;
    }
    state = const PreparingGuidedLesson();
    try {
      final session = await _findSession(
        candidates,
        locale: locale,
        isForced: record == GuidedLessonRecord.reset,
      ).timeout(lessonPrepareTimeout);
      if (!_isCurrent(version)) return;
      if (session == null) {
        state = const NoGuidedLesson();
        return;
      }
      state = GuidedLessonReady(session);
      final candidate = session.candidate;
      AppLogger.log(
        _logTag,
        '邀请精听错题 题目=${candidate.questionId} 等级=${candidate.level}',
      );
      _track(Events.guidedLessonOffered, {
        EventParams.questionId: candidate.questionId,
        EventParams.questionLevel: candidate.level,
      });
    } on Object catch (error, stackTrace) {
      // 引导只是附加体验，失败时照常显示测评结果。
      AppLogger.log(_logTag, '讲解准备失败: $error\n$stackTrace');
      if (!_isCurrent(version)) return;
      state = const NoGuidedLesson();
      _reportUnavailable(error is TimeoutException ? 'timeout' : 'failed');
    }
  }

  /// 用户已完成引导，恢复正常的结果页。
  void complete() {
    _version++;
    state = const NoGuidedLesson();
  }

  bool _isCurrent(int version) => ref.mounted && version == _version;

  Future<GuidedLessonSession?> _findSession(
    List<LessonCandidate> candidates, {
    required String locale,
    required bool isForced,
  }) async {
    final api = ref.read(guidedLessonApiProvider);
    if (!isForced && !await _isNewLearner()) {
      if (ref.mounted) _reportUnavailable('not_new_learner');
      return null;
    }
    for (final candidate in candidates.take(_maxCandidates)) {
      final lesson = await api.fetch(
        questionId: candidate.questionId,
        locale: locale,
      );
      if (lesson != null) {
        return GuidedLessonSession(candidate: candidate, lesson: lesson);
      }
      AppLogger.log(_logTag, '题目没有讲解 题目=${candidate.questionId}');
    }
    if (ref.mounted) _reportUnavailable('no_lesson');
    return null;
  }

  Future<bool> _isNewLearner() async {
    final seconds = await ref
        .read(studyTimeServiceProvider)
        .getTotalStudyTime();
    return seconds < newLearnerStudyLimit.inSeconds;
  }

  void _reportUnavailable(String reason) {
    AppLogger.log(_logTag, '不邀请精听错题 原因=$reason');
    _track(Events.guidedLessonUnavailable, {EventParams.reason: reason});
  }

  void _track(String event, Map<String, Object> params) =>
      unawaited(ref.read(analyticsServiceProvider).track(event, params));
}
