import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../l10n/app_localizations.dart';
import '../../../providers/short_audio_player_provider.dart';
import '../../../router/app_router.dart' show AppRoutes;
import '../../../widgets/app_toast.dart';
import '../../../widgets/dialogs/confirm_dialog.dart';
import '../../english_level/domain/english_level.dart';
import '../../guided_lesson/domain/guided_lesson_offer.dart';
import '../../guided_lesson/providers/guided_lesson_offer_provider.dart';
import '../../guided_lesson/screens/guided_lesson_screen.dart';
import '../domain/assessment_state.dart';
import '../providers/assessment_controller.dart';
import '../widgets/assessment_intro_dialog.dart';
import '../widgets/question_view.dart';
import '../widgets/result_view.dart';
import '../widgets/self_rating_view.dart';

/// 英语听力水平测评。
class LevelAssessmentScreen extends ConsumerStatefulWidget {
  const LevelAssessmentScreen({super.key, this.source = AssessmentSource.user});

  final AssessmentSource source;

  @override
  ConsumerState<LevelAssessmentScreen> createState() =>
      _LevelAssessmentScreenState();
}

class _LevelAssessmentScreenState extends ConsumerState<LevelAssessmentScreen> {
  late final AppLifecycleListener _lifecycle;
  bool _isDialogOpen = false;

  AssessmentController get _controller =>
      ref.read(assessmentControllerProvider.notifier);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _controller.interruptPlayback(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  String get _locale => Localizations.localeOf(context).toLanguageTag();

  void _prepare(EnglishLevel? selfRating) =>
      _controller.prepare(selfRating: selfRating, locale: _locale);

  /// 先说明题型和规则，用户确认后才开始答题。
  Future<void> _start(EnglishLevel? selfRating) async {
    if (_isDialogOpen) return;
    _isDialogOpen = true;
    final shouldStart = await showAssessmentIntro(context);
    _isDialogOpen = false;
    if (!mounted || !shouldStart) return;
    await _controller.start(
      selfRating: selfRating,
      locale: _locale,
      source: widget.source,
    );
  }

  /// 水平首次确认时询问一次；关闭对话框等同于继续测试。
  Future<void> _offerResult() async {
    if (_isDialogOpen) return;
    _isDialogOpen = true;
    final l10n = AppLocalizations.of(context)!;
    final shouldView = await showConfirmDialog(
      context: context,
      title: l10n.levelAssessmentOfferTitle,
      message: l10n.levelAssessmentOfferMessage,
      confirmLabel: l10n.levelAssessmentViewResult,
      cancelLabel: l10n.levelAssessmentKeepGoing,
    );
    _isDialogOpen = false;
    if (!mounted) return;
    if (shouldView ?? false) {
      _controller.viewResult();
    } else {
      _controller.dismissResultOffer();
    }
  }

  Future<void> _confirmExit() async {
    if (_isDialogOpen) return;
    _isDialogOpen = true;
    final l10n = AppLocalizations.of(context)!;
    final state = ref.read(assessmentControllerProvider);
    final canViewResult = state is AnsweringState && state.canViewResult;
    final shouldExit = await showConfirmDialog(
      context: context,
      title: l10n.levelAssessmentExitTitle,
      message: canViewResult
          ? l10n.levelAssessmentExitWithResultMessage
          : l10n.levelAssessmentExitMessage,
      confirmLabel: l10n.confirmExit,
      cancelLabel: l10n.levelAssessmentKeepGoing,
    );
    _isDialogOpen = false;
    if (!mounted || !(shouldExit ?? false)) return;
    final outcome = _controller.exit();
    showAppToast(
      overlayState: Overlay.of(context, rootOverlay: true),
      message: switch (outcome) {
        AssessmentExit.resultSaved => l10n.levelAssessmentExitResultSaved,
        AssessmentExit.selfRatingSaved =>
          l10n.levelAssessmentExitSelfRatingSaved,
        AssessmentExit.levelKept => l10n.levelAssessmentExitLevelKept,
        AssessmentExit.notFinished => l10n.levelAssessmentExitNotFinished,
      },
    );
    Navigator.of(context).pop();
  }

  Future<void> _openGuidedLesson(GuidedLessonSession session) async {
    final isCompleted = await GuidedLessonScreen.open(context, session);
    if (!mounted || !(isCompleted ?? false)) return;
    // 用户已看过结果，引导完直接开始学习，不再回到结果页。
    // 开发者预览不是路由页面，go 不会移除它，需要先关闭。
    final router = GoRouter.of(context);
    Navigator.of(
      context,
      rootNavigator: true,
    ).popUntil((route) => route.isFirst || route.settings is Page);
    router.go(AppRoutes.study);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(assessmentControllerProvider, (previous, next) {
      final wasOffered =
          previous is AnsweringState && previous.shouldOfferResult;
      if (next is AnsweringState && next.shouldOfferResult && !wasOffered) {
        unawaited(_offerResult());
      }
    });
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(assessmentControllerProvider);
    final isAnswering = state is AnsweringState;
    final guidedLesson = ref.watch(guidedLessonOfferProvider);
    // 精听引导不可跳过，完成前不能离开结果页。
    final isGuiding = state is ResultState && guidedLesson.isPending;
    return PopScope(
      canPop: !isAnswering && !isGuiding,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && isAnswering) unawaited(_confirmExit());
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          leading: isGuiding
              ? null
              : IconButton(
                  icon: const Icon(Icons.close_rounded),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: () => unawaited(Navigator.of(context).maybePop()),
                ),
          title: Text(l10n.levelAssessmentTitle),
          actions: [
            if (isAnswering && state.canViewResult)
              TextButton(
                onPressed: _controller.viewResult,
                child: Text(l10n.levelAssessmentViewResult),
              ),
          ],
        ),
        body: switch (state) {
          SelfRatingState() => SelfRatingView(
            onSelect: _prepare,
            onStart: (rating) => unawaited(_start(rating)),
            onAccept: _controller.acceptSelfRating,
          ),
          AnsweringState() => QuestionView(
            state: state,
            positions: ref.read(shortAudioPlayerProvider).positionStream,
            onPlay: () => unawaited(_controller.play()),
            onSelect: _controller.selectOption,
            onSubmit: () => unawaited(_controller.submit()),
            onRetry: () => unawaited(_controller.loadQuestion()),
          ),
          ResultState() => ResultView(
            state: state,
            guidedLesson: guidedLesson,
            onStartGuidedLesson: (session) =>
                unawaited(_openGuidedLesson(session)),
            onDone: () => Navigator.of(context).pop(),
            onContinue: state.isSelfRating
                ? () => unawaited(_start(state.low))
                : () => unawaited(_controller.continueAnswering()),
          ),
        },
      ),
    );
  }
}
