import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../../l10n/app_localizations.dart';
import '../../../models/sense_group_result.dart';
import '../../../theme/app_theme.dart';
import '../../../utils/sense_group_timing.dart';
import '../../../widgets/app_toast.dart';
import '../../../widgets/dictionary/dictionary_panel_host.dart';
import '../../../widgets/guide_flow.dart';
import '../../../widgets/practice/sense_group_action_bar.dart';
import '../../../widgets/practice/sentence_annotation_card.dart';
import '../../../widgets/selection/selection_toolbar.dart';
import '../domain/guided_lesson.dart';
import '../domain/guided_lesson_offer.dart';
import '../domain/guided_lesson_state.dart';
import '../providers/guided_lesson_controller.dart';
import '../widgets/lesson_done_view.dart';
import '../widgets/lesson_footer.dart';
import '../widgets/sense_group_note_sheet.dart';

/// 用正式的单句讲解界面，引导新用户精听一句错题。
///
/// 每一步高亮一个真实按钮，点了才继续。一次性体验，完成前不能返回；
/// 完成后关闭页面并返回 true。
class GuidedLessonScreen extends ConsumerStatefulWidget {
  const GuidedLessonScreen({super.key, required this.session});

  final GuidedLessonSession session;

  /// 用根导航器打开，盖住底部导航栏，避免中途切走。
  static Future<bool?> open(
    BuildContext context,
    GuidedLessonSession session,
  ) => Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<bool>(
      settings: const RouteSettings(name: 'guided_lesson'),
      builder: (_) => GuidedLessonScreen(session: session),
    ),
  );

  @override
  ConsumerState<GuidedLessonScreen> createState() => _GuidedLessonScreenState();
}

/// 意群快捷菜单：指向的意群，及其在 Overlay 中的位置。
typedef _GroupMenu = ({
  LessonSenseGroup group,
  TextSelectionToolbarAnchors anchors,
});

class _GuidedLessonScreenState extends ConsumerState<GuidedLessonScreen> {
  /// 上一步的结果先停留片刻，再出现下一步的提示。
  static const _guideDelay = Duration(milliseconds: 400);

  /// 需要用户点击的引导提示数，用于显示进度。
  static const _guideCount = 5;

  late final AppLifecycleListener _lifecycle;
  final _panelHostKey = GlobalKey<DictionaryPanelHostState>();
  final _cardKey = GlobalKey<SentenceAnnotationCardState>();
  final _menuController = OverlayPortalController();

  final _playKey = GlobalKey();
  final _showGroupsKey = GlobalKey();
  final _groupKey = GlobalKey();
  final _groupNoteKey = GlobalKey();
  final _analysisKey = GlobalKey();

  _GroupMenu? _menu;

  /// 当前显示的粒度对应的意群。
  late List<LessonSenseGroup> _activeGroups = widget.session.lesson.senseGroups;
  Size? _screenSize;

  /// 当前应高亮的目标；没有需要用户点击的目标时为 null。
  GlobalKey? _guideTarget;
  Timer? _guideTimer;

  late final _provider = guidedLessonControllerProvider(widget.session);

  GuidedLessonController get _controller => ref.read(_provider.notifier);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onHide: () => _controller.interruptPlayback(),
    );
    _syncGuide();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final size = MediaQuery.sizeOf(context);
    if (_screenSize != null && _screenSize != size && _menu != null) {
      // 旋转或改变窗口大小后菜单位置已失效，需要重新点意群。
      _menu = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncGuide();
      });
    }
    _screenSize = size;
  }

  @override
  void dispose() {
    _guideTimer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }

  GlobalKey? _resolveGuideTarget(GuidedLessonState state) {
    if (state.playback != null || state.failedPlayback != null) return null;
    return switch (state.step) {
      GuidedLessonStep.listen => _playKey,
      GuidedLessonStep.showGroups => _showGroupsKey,
      GuidedLessonStep.playGroup => _groupKey,
      GuidedLessonStep.openGroupNote =>
        _menu == null ? _groupKey : _groupNoteKey,
      GuidedLessonStep.openAnalysis => _analysisKey,
      GuidedLessonStep.readGroupNote ||
      GuidedLessonStep.readAnalysis ||
      GuidedLessonStep.completed => null,
    };
  }

  /// 让高亮的目标与当前步骤一致。
  void _syncGuide() {
    final target = _resolveGuideTarget(ref.read(_provider));
    if (target == _guideTarget) return;
    final previous = _guideTarget;
    _guideTarget = target;
    _guideTimer?.cancel();
    final showcase = ShowcaseView.get();
    if (previous != null && showcase.getActiveShowcaseKey == previous) {
      showcase.dismiss();
    }
    if (target == null) return;
    _guideTimer = Timer(_guideDelay, () => showcase.startShowCase([target]));
  }

  GuideStep _guideStep(GlobalKey key, int number, String title, String hint) =>
      GuideStep(
        key: key,
        title: '$number/$_guideCount  $title',
        description: hint,
        requiresTargetTap: true,
      );

  void _showMenu(int index, Rect groupRect) {
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    setState(() {
      _menu = (
        group: _activeGroups[index],
        anchors: TextSelectionToolbarAnchors(
          primaryAnchor: overlay.globalToLocal(groupRect.topCenter),
          secondaryAnchor: overlay.globalToLocal(groupRect.bottomCenter),
        ),
      );
    });
    _menuController.show();
    _syncGuide();
  }

  void _hideMenu() {
    if (_menu == null) return;
    setState(() => _menu = null);
    _syncGuide();
  }

  /// 切换大、小意群：之前的播放和菜单不再对应屏幕上的意群。
  void _onGroupModeChanged(List<String> texts) {
    final lesson = widget.session.lesson;
    final isFine = listEquals(texts, _textsOf(lesson.fineSenseGroups));
    setState(() {
      _activeGroups = isFine ? lesson.fineSenseGroups : lesson.senseGroups;
    });
    _controller.interruptPlayback();
    _hideMenu();
  }

  static List<String> _textsOf(List<LessonSenseGroup> groups) => [
    for (final group in groups) group.text,
  ];

  /// 不在当前粒度中时为 null。
  int? _indexOf(LessonSenseGroup? group) {
    final index = group == null ? -1 : _activeGroups.indexOf(group);
    return index < 0 ? null : index;
  }

  Future<void> _openGroupNote(LessonSenseGroup group) async {
    _controller.openGroupNote();
    _hideMenu();
    await SenseGroupNoteSheet.show(
      context,
      group: group,
      onPlay: () => unawaited(_controller.tapGroup(group)),
    );
    if (mounted) _controller.closeGroupNote();
  }

  void _handleBack(AppLocalizations l10n) {
    if (_panelHostKey.currentState?.closeIfOpen() ?? false) return;
    showMessageToast(context, l10n.guidedLessonCannotSkip);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(_provider, (_, _) => _syncGuide());
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(_provider);
    return PopScope(
      canPop: state.isCompleted,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _handleBack(l10n);
      },
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          centerTitle: true,
          title: Text(l10n.guidedLessonTitle),
        ),
        body: state.isCompleted
            ? LessonDoneView(onClose: () => Navigator.of(context).pop(true))
            : DictionaryPanelHost(
                key: _panelHostKey,
                child: OverlayPortal(
                  controller: _menuController,
                  overlayChildBuilder: (_) => _buildMenu(state, l10n),
                  child: _buildLesson(state, l10n),
                ),
              ),
      ),
    );
  }

  Widget _buildLesson(GuidedLessonState state, AppLocalizations l10n) {
    return Column(
      children: [
        Expanded(
          child: IgnorePointer(
            // 引导中只响应高亮的目标；播放等间隙里不能提前点后面的功能。
            ignoring: !state.isExploring && _guideTarget == null,
            child: NotificationListener<ScrollStartNotification>(
              onNotification: (_) {
                if (state.isExploring) _hideMenu();
                return false;
              },
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.m,
                  0,
                  AppSpacing.m,
                  AppSpacing.l,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      // 与正式讲解页的工具栏间距一致。
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: _cardKey.currentState?.buildToolbar(context),
                    ),
                    _buildCard(state, l10n),
                  ],
                ),
              ),
            ),
          ),
        ),
        LessonFooter(
          state: state,
          playGuideStep: _guideStep(
            _playKey,
            1,
            l10n.guidedLessonListenTitle,
            l10n.guidedLessonListenHint,
          ),
          onTogglePlay: () => unawaited(_controller.toggleSentence()),
          onRetryPlayback: () => unawaited(_controller.retryPlayback()),
          onContinueWithoutAudio: _controller.continueWithoutAudio,
          onFinish: () => unawaited(_controller.finish()),
        ),
      ],
    );
  }

  Widget _buildCard(GuidedLessonState state, AppLocalizations l10n) {
    final lesson = widget.session.lesson;
    return SentenceAnnotationCard(
      key: _cardKey,
      text: lesson.text,
      showToolbar: false,
      onToolbarStateChanged: () => setState(() {}),
      onRequestTranslation: (_, _) => Stream.value(lesson.translation),
      onRequestAnalysis: (_, _) {
        _controller.openAnalysis();
        return Stream.value(lesson.analysis);
      },
      onRequestSenseGroups: (_) async => _controller.showGroups(),
      // 点过「意群」后才提供：卡片一拿到意群就会显示。
      senseGroupResult: state.canTapGroups
          ? SenseGroupResult(
              medium: _textsOf(lesson.senseGroups),
              fine: _textsOf(lesson.fineSenseGroups),
            )
          : null,
      senseGroupTimings: [
        for (final group in _activeGroups)
          SenseGroupTiming(start: group.start, end: group.end),
      ],
      onSenseGroupModeChanged: _onGroupModeChanged,
      playingSenseGroupIndex: switch (state.playback) {
        GroupPlayback(:final group) => _indexOf(group),
        _ => null,
      },
      selectedSenseGroupIndex: _indexOf(_menu?.group),
      playedSenseGroupIndices: {
        for (final (index, group) in _activeGroups.indexed)
          if (state.playedGroups.contains(group)) index,
      },
      onTapSenseGroup: (index) =>
          unawaited(_controller.tapGroup(_activeGroups[index])),
      onTapGroupWithRect: _showMenu,
      senseGroupGuideStep: _guideStep(
        _showGroupsKey,
        2,
        l10n.guidedLessonShowGroupsTitle,
        l10n.guidedLessonShowGroupsHint,
      ),
      guidedGroupIndex: lesson.suggestedGroupIndex,
      guidedGroupStep: _guideStep(
        _groupKey,
        3,
        l10n.guidedLessonGroupTitle,
        l10n.guidedLessonGroupHint,
      ),
      analysisGuideStep: _guideStep(
        _analysisKey,
        5,
        l10n.guidedLessonAnalysisTitle,
        l10n.guidedLessonAnalysisHint,
      ),
    );
  }

  /// 点意群后出现的快捷菜单，外观与正式讲解页一致，只保留不需要登录的操作。
  Widget _buildMenu(GuidedLessonState state, AppLocalizations l10n) {
    final menu = _menu;
    if (menu == null) return const SizedBox.shrink();
    return TapRegion(
      // 引导中菜单要一直留着，等用户点「解析」。
      onTapUpOutside: state.isExploring ? (_) => _hideMenu() : null,
      child: SenseGroupActionBar(
        anchors: menu.anchors,
        actions: [
          SelectionToolbarAction(
            label: l10n.chatCopy,
            onPressed: () {
              unawaited(
                Clipboard.setData(ClipboardData(text: menu.group.text)),
              );
              if (state.isExploring) _hideMenu();
            },
          ),
          SelectionToolbarAction(
            label: l10n.annotationBtnAnalysis,
            onPressed: () => unawaited(_openGroupNote(menu.group)),
            guideStep: _guideStep(
              _groupNoteKey,
              4,
              l10n.guidedLessonGroupNoteTitle,
              l10n.guidedLessonGroupNoteHint,
            ),
          ),
        ],
      ),
    );
  }
}
