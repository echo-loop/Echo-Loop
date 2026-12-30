import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../theme/app_theme.dart';
import '../../../widgets/app_toast.dart';
import '../domain/guided_lesson_offer.dart';
import '../domain/guided_lesson_state.dart';
import '../providers/guided_lesson_controller.dart';
import '../widgets/lesson_coach.dart';
import '../widgets/lesson_done_view.dart';
import '../widgets/lesson_panels.dart';
import '../widgets/lesson_scaffold.dart';
import '../widgets/lesson_sentence_card.dart';

/// 引导新用户精听一句错题：播放、点意群、看意群解析、看整句解析。
///
/// 一次性体验，完成前不能返回；完成后关闭页面并返回 true。
class GuidedLessonScreen extends ConsumerStatefulWidget {
  const GuidedLessonScreen({super.key, required this.session});

  final GuidedLessonSession session;

  static Future<bool?> open(
    BuildContext context,
    GuidedLessonSession session,
  ) => Navigator.of(context).push(
    MaterialPageRoute<bool>(
      settings: const RouteSettings(name: 'guided_lesson'),
      builder: (_) => GuidedLessonScreen(session: session),
    ),
  );

  @override
  ConsumerState<GuidedLessonScreen> createState() => _GuidedLessonScreenState();
}

class _GuidedLessonScreenState extends ConsumerState<GuidedLessonScreen> {
  late final AppLifecycleListener _lifecycle;
  final _groupNoteButtonKey = GlobalKey();
  final _groupNoteKey = GlobalKey();
  final _analysisKey = GlobalKey();

  GuidedLessonController get _controller =>
      ref.read(guidedLessonControllerProvider(widget.session).notifier);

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

  /// 新出现的内容滚动到可见位置；默认滚到顶部，方便从头读。
  void _reveal(
    GlobalKey key, {
    ScrollPositionAlignmentPolicy policy =
        ScrollPositionAlignmentPolicy.explicit,
  }) => WidgetsBinding.instance.addPostFrameCallback((_) {
    final target = key.currentContext;
    if (target == null || !target.mounted) return;
    unawaited(
      Scrollable.ensureVisible(
        target,
        alignmentPolicy: policy,
        duration: MediaQuery.disableAnimationsOf(target)
            ? Duration.zero
            : const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  });

  @override
  Widget build(BuildContext context) {
    final provider = guidedLessonControllerProvider(widget.session);
    ref.listen(provider.select((state) => state.step), (_, step) {
      switch (step) {
        case GuidedLessonStep.openGroupNote:
          // 按钮已完整显示时不滚动，句子留在原位。
          _reveal(
            _groupNoteButtonKey,
            policy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          );
        case GuidedLessonStep.openAnalysis:
          _reveal(_groupNoteKey);
        case GuidedLessonStep.readAnalysis:
          _reveal(_analysisKey);
        case _:
          break;
      }
    });
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(provider);
    return PopScope(
      canPop: state.isCompleted,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) showMessageToast(context, l10n.guidedLessonCannotSkip);
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Text(l10n.guidedLessonTitle),
        ),
        body: state.isCompleted
            ? LessonDoneView(onClose: () => Navigator.of(context).pop(true))
            : _buildLesson(state, l10n),
      ),
    );
  }

  Widget _buildLesson(GuidedLessonState state, AppLocalizations l10n) {
    final lesson = widget.session.lesson;
    final selected = state.selectedGroup;
    return LessonScaffold(
      bottom: LessonCoach(
        state: state,
        onFinish: () => unawaited(_controller.finish()),
        onRetryPlayback: () => unawaited(_controller.retryPlayback()),
        onContinueWithoutAudio: _controller.continueWithoutAudio,
      ),
      children: [
        LessonSentenceCard(
          lesson: lesson,
          state: state,
          onPlaySentence: () => unawaited(_controller.playSentence()),
          onTapGroup: (index) => unawaited(_controller.tapGroup(index)),
        ),
        if (state.canOpenGroupNote) ...[
          const SizedBox(height: AppSpacing.m),
          LessonActionButton(
            key: _groupNoteButtonKey,
            label: l10n.guidedLessonOpenGroupNote,
            icon: Icons.lightbulb_outline_rounded,
            isTarget: true,
            onPressed: _controller.openGroupNote,
          ),
        ],
        if (state.isGroupNoteOpen && selected != null) ...[
          const SizedBox(height: AppSpacing.m),
          SenseGroupNotePanel(
            key: _groupNoteKey,
            group: lesson.senseGroups[selected],
          ),
        ],
        // 紧跟在讲解后面，小屏上读完就能点到。
        if (state.canOpenAnalysis) ...[
          const SizedBox(height: AppSpacing.m),
          LessonActionButton(
            label: l10n.annotationBtnAnalysis,
            icon: Icons.auto_awesome,
            isTarget: true,
            onPressed: _controller.openAnalysis,
          ),
        ],
        if (state.isAnalysisOpen) ...[
          const SizedBox(height: AppSpacing.m),
          LessonAnalysisPanel(key: _analysisKey, lesson: lesson),
        ],
      ],
    );
  }
}
