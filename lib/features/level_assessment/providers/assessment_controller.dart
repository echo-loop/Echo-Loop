import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../analytics/analytics_providers.dart';
import '../../../analytics/models/event_names.dart';
import '../../../providers/pause_other_playback_provider.dart';
import '../../../providers/short_audio_player_provider.dart';
import '../../../services/app_logger.dart';
import '../../../services/pronunciation/local_audio_clip_player.dart';
import '../../english_level/domain/english_level.dart';
import '../../english_level/providers/english_level_provider.dart';
import '../data/assessment_question_repository.dart';
import '../domain/assessment_engine.dart';
import '../domain/assessment_question.dart';
import '../domain/assessment_state.dart';
import 'assessment_providers.dart';

const _logTag = 'LevelAssessment';

final assessmentControllerProvider =
    NotifierProvider.autoDispose<AssessmentController, AssessmentState>(
      AssessmentController.new,
    );

/// 一次测评的流程：自评、取题、播放、作答、保存结果。
class AssessmentController extends Notifier<AssessmentState> {
  AssessmentEngine? _engine;
  AssessmentQuestionRepository? _questions;
  String? _audioPath;

  /// 每次加载题目递增，用于丢弃过期的加载与播放回调。
  int _questionVersion = 0;
  final _answerTime = Stopwatch();

  bool _hasOfferedResult = false;
  bool _canViewResult = false;
  bool _hasContinuedAfterResult = false;
  int _savedAnswerCount = 0;

  @override
  AssessmentState build() {
    final player = ref.read(shortAudioPlayerProvider);
    ref.onDispose(() {
      unawaited(player.stop());
      unawaited(_questions?.dispose());
    });
    return const SelfRatingState();
  }

  /// 不测试，直接把自评作为结果。
  void acceptSelfRating(EnglishLevel level) {
    ref.read(englishLevelProvider.notifier).saveSelfAssessment(level);
    state = ResultState(
      low: level,
      high: level,
      confidence: null,
      canContinue: true,
    );
  }

  /// 开始答题；[selfRating] 为 null 表示不确定，[locale] 决定题目语言。
  Future<void> start({
    required EnglishLevel? selfRating,
    required String locale,
  }) async {
    if (_engine != null) return;
    _engine = AssessmentEngine(selfRating: selfRating);
    _questions = ref.read(assessmentQuestionRepositoryFactoryProvider)(locale);
    AppLogger.log(
      _logTag,
      '开始测评 自评=${selfRating?.apiValue ?? 'unsure'} locale=$locale',
    );
    unawaited(ref.read(pauseOtherPlaybackProvider)());
    await loadQuestion();
  }

  /// 加载下一题；失败后可再次调用重试。
  Future<void> loadQuestion() async {
    final engine = _engine;
    final questions = _questions;
    if (engine == null || questions == null) return;
    final version = ++_questionVersion;
    state = AnsweringState(
      canViewResult: _canViewResult,
      shouldOfferResult: _takeResultOffer(engine),
    );
    try {
      final next = await questions.take(engine.nextLevels);
      if (!_isCurrent(version)) return;
      _audioPath = next.audioPath;
      _answerTime
        ..reset()
        ..start();
      state = _answering.copyWith(question: next.question);
      questions.prefetch([
        engine.levelAfter(next.question.parameters, isCorrect: true),
        engine.levelAfter(next.question.parameters, isCorrect: false),
      ]);
    } on Object catch (error, stackTrace) {
      // 页面显示加载失败和重试按钮。
      AppLogger.log(_logTag, '题目加载失败: $error\n$stackTrace');
      if (_isCurrent(version)) state = _answering.copyWith(hasLoadError: true);
    }
  }

  bool _isCurrent(int version) =>
      ref.mounted && version == _questionVersion && state is AnsweringState;

  AnsweringState get _answering => state as AnsweringState;

  /// 整次测评只询问一次。
  bool _takeResultOffer(AssessmentEngine engine) {
    if (_hasOfferedResult || !_canViewResult) return false;
    return _hasOfferedResult = true;
  }

  /// 用户已对“查看结果”的询问作出回应。
  void dismissResultOffer() {
    final current = state;
    if (current is AnsweringState) {
      state = current.copyWith(shouldOfferResult: false);
    }
  }

  /// 播放音频。播放失败或被中断时退还次数。
  Future<void> play() async {
    final current = state;
    final path = _audioPath;
    if (current is! AnsweringState || !current.canPlay || path == null) return;
    final version = _questionVersion;
    state = current.copyWith(
      isPlaying: true,
      hasPlaybackError: false,
      canAnswer: true,
      remainingPlays: current.remainingPlays - 1,
    );
    final result = await ref.read(shortAudioPlayerProvider).playFile(path);
    if (!_isCurrent(version)) return;
    final isCompleted = result == AudioPlaybackResult.completed;
    state = AnsweringState(
      question: _answering.question,
      remainingPlays: isCompleted
          ? _answering.remainingPlays
          : current.remainingPlays,
      hasPlaybackError: result == AudioPlaybackResult.failed,
      // 从未成功播放过时仍需先听音频；已选好的答案予以保留。
      canAnswer:
          isCompleted || current.canAnswer || _answering.selectedOption != null,
      selectedOption: _answering.selectedOption,
      canViewResult: _canViewResult,
      shouldOfferResult: _answering.shouldOfferResult,
    );
  }

  /// 应用进入后台等情况下中断播放。
  void interruptPlayback() {
    final current = state;
    if (current is AnsweringState && current.isPlaying) {
      unawaited(ref.read(shortAudioPlayerProvider).stop());
    }
  }

  void selectOption(int option) {
    final current = state;
    if (current is! AnsweringState || !current.canAnswer) return;
    state = current.copyWith(selectedOption: option);
  }

  /// 提交当前答案，并进入下一题或结果。
  Future<void> submit() async {
    final current = state;
    final engine = _engine;
    if (current is! AnsweringState || engine == null) return;
    final question = current.question;
    final selected = current.selectedOption;
    if (question == null || selected == null) return;

    // 作废仍在进行的播放回调，避免影响下一题。
    _questionVersion++;
    if (current.isPlaying) unawaited(ref.read(shortAudioPlayerProvider).stop());
    final isCorrect = selected == question.correctOption;
    engine.recordAnswer(question.parameters, isCorrect: isCorrect);
    final estimate = engine.estimate;
    _trackAnswer(engine, estimate, question, selected, current.remainingPlays);

    if (estimate.confidenceValue >= AssessmentEngine.resultThreshold) {
      _canViewResult = true;
    }
    final isConfident =
        estimate.confidenceValue >= AssessmentEngine.finishThreshold;
    if (engine.hasReachedLimit || (isConfident && !_hasContinuedAfterResult)) {
      _finish(engine.hasReachedLimit ? 'question_limit' : 'confident');
      return;
    }
    await loadQuestion();
  }

  /// 按目前的作答查看结果。
  void viewResult() {
    if (state is! AnsweringState || !_canViewResult) return;
    interruptPlayback();
    _finish('user');
  }

  /// 在结果页选择再测几题。
  Future<void> continueAnswering() async {
    final engine = _engine;
    if (state is! ResultState || engine == null || engine.hasReachedLimit) {
      return;
    }
    _hasContinuedAfterResult = true;
    _hasOfferedResult = true;
    await loadQuestion();
  }

  void _finish(String reason) {
    final engine = _engine!;
    final estimate = engine.estimate;
    _questionVersion++;
    _canViewResult = true;
    _saveResult(engine, estimate, reason);
    state = ResultState(
      low: estimate.low,
      high: estimate.high,
      confidence: estimate.confidence,
      canContinue: !engine.hasReachedLimit,
    );
  }

  void _saveResult(
    AssessmentEngine engine,
    AssessmentEstimate estimate,
    String reason,
  ) {
    // 继续后没有新的作答时，结果不变，不重复保存。
    if (engine.answeredCount == _savedAnswerCount) return;
    _savedAnswerCount = engine.answeredCount;
    ref
        .read(englishLevelProvider.notifier)
        .saveAssessment(low: estimate.low, high: estimate.high);
    AppLogger.log(
      _logTag,
      '测评得出结果 原因=$reason 题数=${engine.answeredCount} '
      '结果=${estimate.low.apiValue}..${estimate.high.apiValue}',
    );
    _track(Events.levelAssessmentCompleted, engine, estimate, {
      EventParams.reason: reason,
      EventParams.levelLow: estimate.low.apiValue,
      EventParams.levelHigh: estimate.high.apiValue,
    });
  }

  /// 答题途中退出：已足够可信时保存结果，否则暂用自评，但不覆盖已有的测评或手动设置。
  AssessmentExit exit() {
    final engine = _engine!;
    final estimate = engine.estimate;
    if (_canViewResult) {
      _saveResult(engine, estimate, 'exit');
      return AssessmentExit.resultSaved;
    }
    AppLogger.log(_logTag, '中途退出测评 题数=${engine.answeredCount}');
    _track(Events.levelAssessmentAbandoned, engine, estimate, const {});
    final current = ref.read(englishLevelProvider);
    if (current != null &&
        current.source != EnglishLevelSource.selfAssessment) {
      return AssessmentExit.levelKept;
    }
    final selfRating = engine.selfRating;
    if (selfRating == null) return AssessmentExit.notFinished;
    ref.read(englishLevelProvider.notifier).saveSelfAssessment(selfRating);
    return AssessmentExit.selfRatingSaved;
  }

  void _trackAnswer(
    AssessmentEngine engine,
    AssessmentEstimate estimate,
    AssessmentQuestion question,
    int selected,
    int remainingPlays,
  ) => _track(Events.levelAssessmentAnswered, engine, estimate, {
    EventParams.questionId: question.id,
    EventParams.questionLevel: question.level.apiValue,
    EventParams.selectedOption: selected == AnsweringState.unsureOption
        ? 'unsure'
        : '$selected',
    EventParams.isCorrect: selected == question.correctOption,
    EventParams.playCount: AnsweringState.maxPlays - remainingPlays,
    EventParams.elapsedSeconds: _answerTime.elapsed.inSeconds,
  });

  void _track(
    String event,
    AssessmentEngine engine,
    AssessmentEstimate estimate,
    Map<String, Object> details,
  ) => unawaited(
    ref.read(analyticsServiceProvider).track(event, {
      EventParams.selfRating: engine.selfRating?.apiValue ?? 'unsure',
      EventParams.answeredCount: engine.answeredCount,
      EventParams.theta: _rounded(estimate.theta),
      EventParams.confidence: _rounded(estimate.confidenceValue),
      ...details,
    }),
  );

  static double _rounded(double value) => (value * 1000).round() / 1000;
}
