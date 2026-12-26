import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/dialogs/confirm_dialog.dart';
import '../../english_level/domain/english_level.dart';
import '../domain/assessment_state.dart';
import '../providers/assessment_controller.dart';
import '../widgets/question_view.dart';
import '../widgets/result_view.dart';
import '../widgets/self_rating_view.dart';

/// 英语听力水平测评。
class LevelAssessmentScreen extends ConsumerStatefulWidget {
  const LevelAssessmentScreen({super.key});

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

  void _start(EnglishLevel? selfRating) => unawaited(
    _controller.start(
      selfRating: selfRating,
      locale: Localizations.localeOf(context).toLanguageTag(),
    ),
  );

  /// 首次足够可信时询问一次；关闭对话框等同于继续测试。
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
    return PopScope(
      canPop: !isAnswering,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmExit());
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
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
            onStart: _start,
            onAccept: _controller.acceptSelfRating,
          ),
          AnsweringState() => QuestionView(
            state: state,
            onPlay: () => unawaited(_controller.play()),
            onSelect: _controller.selectOption,
            onSubmit: () => unawaited(_controller.submit()),
            onRetry: () => unawaited(_controller.loadQuestion()),
          ),
          ResultState() => ResultView(
            state: state,
            onDone: () => Navigator.of(context).pop(),
            onContinue: state.confidence == null
                ? () => _start(state.low)
                : () => unawaited(_controller.continueAnswering()),
          ),
        },
      ),
    );
  }
}
