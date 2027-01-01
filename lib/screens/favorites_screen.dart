/// 收藏页面
///
/// 聚合两类核心资产：收藏句子（按音频分组）和收藏单词（按时间倒序）。
/// 宽屏左右并排展示两者；窄屏通过顶部分段控件在句子/单词视图间切换。
library;

import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:echo_loop/widgets/common/svg_action_icon.dart';

import '../analytics/models/event_names.dart';
import '../features/media_readiness/media_readiness_provider.dart';
import '../features/usage/usage_event.dart';
import '../features/usage/usage_providers.dart';
import '../features/user_sync/domain/favorite_sync_model.dart';
import '../features/user_sync/widgets/user_sync_entry.dart';
import '../database/app_database.dart';
import '../database/daos/bookmark_dao.dart';
import '../database/daos/saved_word_dao.dart';
import '../database/providers.dart';
import '../l10n/app_localizations.dart';
import '../models/dict_entry.dart';
import '../providers/short_audio_player_provider.dart';
import '../providers/pronunciation/pronunciation_providers.dart';
import '../widgets/review/favorite_auto_advance_prompt.dart';
import '../widgets/tts/speak_button.dart';
import '../providers/learning_session/bookmark_review_provider.dart';
import '../providers/learning_session/favorite_vocabulary_review_provider.dart';
import '../providers/learning_session/favorite_review_due_count_provider.dart';
import '../providers/favorite_sentence_lifecycle_provider.dart';
import '../providers/new_user_guide_provider.dart';
import '../providers/saved_sense_group_provider.dart';
import '../providers/saved_word_provider.dart';
import '../providers/dictionary/dictionary_registry.dart';
import '../providers/dictionary/visible_sources_provider.dart';
import '../services/app_logger.dart';
import '../services/dictionary/ai_dictionary_source.dart';
import '../services/pronunciation/local_audio_clip_player.dart';
import '../features/auth/sign_in_required_dialog.dart';
import '../features/auth/providers/auth_providers.dart';
import '../services/pronunciation/local_audio_range_player.dart';
import '../services/pronunciation/source_sentence_player.dart';
import '../services/pronunciation/sentence_audio_identity.dart';
import '../services/pronunciation/word_audio_identity.dart';
import '../services/pronunciation/word_audio_repository.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';
import '../models/favorites_export/favorites_export_options.dart';
import '../widgets/favorites/favorites_export_dialog.dart';
import '../widgets/favorites/favorites_recycle_bin_sheet.dart';
import '../widgets/favorites/favorites_split_view.dart';
import '../widgets/favorites/source_sentence_detail_navigation.dart';
import '../widgets/bookmark_review/bookmark_review_settings_sheet.dart';
import '../widgets/app_toast.dart';
import '../widgets/common/app_popup_menu.dart';
import '../widgets/common/prewarm_visibility.dart';
import '../widgets/common/sentence_context_menu.dart';
import '../widgets/dialogs/text_input_dialog.dart';
import '../widgets/dictionary/source_switcher.dart';
import '../widgets/dictionary/dictionary_panel_host.dart';
import '../widgets/guide_flow.dart';
import '../widgets/media_readiness_toast.dart';

/// 判断 tile 是否真实位于最近滚动视口内；`cacheExtent` 保留的离屏 widget 不预热。
bool _isInScrollableViewport(BuildContext context) {
  final renderObject = context.findRenderObject();
  if (renderObject is! RenderBox || !renderObject.attached) return false;
  final viewport = RenderAbstractViewport.maybeOf(renderObject);
  if (viewport is! RenderBox) return true;
  // RenderAbstractViewport 的公开工厂返回抽象类型；实际滚动视口同时是 RenderBox。
  final viewportBox = viewport as RenderBox;
  if (!viewportBox.hasSize) return true;
  final rect = MatrixUtils.transformRect(
    renderObject.getTransformTo(viewportBox),
    Offset.zero & renderObject.size,
  );
  return (Offset.zero & viewportBox.size).overlaps(rect);
}

String _favoritePrewarmCacheKey(String text) {
  const locale = 'en-US';
  if (WordAudioRepository.supportsSpeakWordText(text)) {
    return 'words/${wordAudioFileName(text) ?? speakWordMp3FileName(text)}';
  }
  return 'sentences/$locale/${speakSentenceFileName(text)}';
}

/// 句子与词汇并排显示所需的最小可用宽度
const double _kTwoColumnMinWidth = 840;

/// 并排显示所需的最小窗口高度：手机横屏宽度可能够用但高度不足，仍用单列。
const double _kTwoColumnMinHeight = 480;

/// 收藏页面视图模式
enum _FavoritesView { sentences, words }

/// 收藏页「句子 / 词汇」切换：浅灰轨道上用白色浮起块标出选中项。
///
/// 外观与通用的 `AppSlidingSegmentedControl` 一致；这里两段等宽，并支持数量与新手引导。
class _FavoritesSegmentedControl extends StatelessWidget {
  static const double _height = 44;
  static const double _trackPadding = 4;
  static const Duration _switchDuration = Duration(milliseconds: 200);

  final _FavoritesView selected;
  final Widget sentences;
  final Widget words;

  const _FavoritesSegmentedControl({
    super.key,
    required this.selected,
    required this.sentences,
    required this.words,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final trackColor = AppTheme.settingsExpandedBackground(theme.brightness);
    // 深色下纯白太刺眼，选中块在轨道色上提亮一级即可。
    final thumbColor = theme.brightness == Brightness.light
        ? theme.colorScheme.surface
        : Color.alphaBlend(Colors.white.withValues(alpha: 0.12), trackColor);

    return Container(
      height: _height,
      padding: const EdgeInsets.all(_trackPadding),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedAlign(
            duration: _switchDuration,
            curve: Curves.easeOutCubic,
            alignment: selected == _FavoritesView.sentences
                ? Alignment.centerLeft
                : Alignment.centerRight,
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 1,
              child: DecoratedBox(
                key: const Key('favorites-segment-thumb'),
                decoration: BoxDecoration(
                  color: thumbColor,
                  borderRadius: BorderRadius.circular(10),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 6,
                      offset: const Offset(0, 1),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: sentences),
              Expanded(child: words),
            ],
          ),
        ],
      ),
    );
  }
}

/// 收藏页单个分段；选中项使用主题色，与底部复习按钮呼应，未选中时整段弱化。
class _FavoritesSegment extends StatelessWidget {
  final Key segmentKey;
  final GuideStep? guideStep;
  final bool selected;
  final IconData icon;
  final String title;
  final int? count;
  final Key countKey;
  final VoidCallback onTap;

  const _FavoritesSegment({
    required this.segmentKey,
    this.guideStep,
    required this.selected,
    required this.icon,
    required this.title,
    required this.count,
    required this.countKey,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final foregroundColor = selected
        ? colorScheme.primary
        : colorScheme.onSurfaceVariant;
    final countValue = count;

    final segment = InkWell(
      key: segmentKey,
      onTap: onTap,
      // 选中态由滑动浮起块表达，不再叠加水波纹和按压高亮。
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      hoverColor: Colors.transparent,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 18, color: foregroundColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: foregroundColor,
              ),
            ),
          ),
          if (countValue != null && countValue > 0) ...[
            const SizedBox(width: 6),
            Text(
              '$countValue',
              key: countKey,
              style: theme.textTheme.bodySmall?.copyWith(
                fontSize: 13,
                color: foregroundColor,
              ),
            ),
          ],
        ],
      ),
    );

    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      child: guideStep == null
          ? segment
          : GuideTarget(step: guideStep!, child: segment),
    );
  }
}

/// 宽屏单列：标题（图标、名称、收藏数量）、列表和悬浮复习按钮。
class _FavoritesColumn extends StatelessWidget {
  final GuideStep guideStep;
  final IconData icon;
  final String title;
  final int? count;
  final Key countKey;
  final Widget list;
  final Widget reviewButton;

  const _FavoritesColumn({
    required this.guideStep,
    required this.icon,
    required this.title,
    required this.count,
    required this.countKey,
    required this.list,
    required this.reviewButton,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    final countValue = count;

    final header = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.xs,
      ),
      child: Align(
        alignment: Alignment.centerLeft,
        child: GuideTarget(
          step: guideStep,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: AppSpacing.s),
              Flexible(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (countValue != null && countValue > 0) ...[
                const SizedBox(width: 6),
                Text(
                  '$countValue',
                  key: countKey,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: 13,
                    color: color,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );

    return Column(
      children: [
        header,
        Expanded(child: Stack(children: [list, reviewButton])),
      ],
    );
  }
}

/// 收藏页 AppBar 的更多操作。
enum _FavoritesMoreAction { recycleBin, reviewSettings, export }

Future<AudioPlaybackResult> _playSourceSentence(
  BuildContext context,
  WidgetRef ref, {
  required String key,
  required String? audioItemId,
  required String? sentenceText,
  required int? sentenceStartMs,
  required int? sentenceEndMs,
}) async {
  final l10n = AppLocalizations.of(context);
  if (!ref.read(isAuthenticatedProvider)) {
    if (l10n != null) {
      unawaited(
        ensureSignedInForAction(
          context: context,
          ref: ref,
          title: l10n.pronunciationSignInRequiredTitle,
          message: l10n.pronunciationSignInRequiredMessage,
        ),
      );
    }
    return AudioPlaybackResult.cancelled;
  }
  AppLogger.log(
    'FavoritesPlayback',
    'source request key=$key text="$sentenceText" audio=$audioItemId',
  );
  // 原声下载后就能播放，此时只提示下载，不用语音朗读代替；
  // 没有记录原声区间，或素材已删除、下架等无法取得原声时才由播放器回退朗读。
  if (audioItemId != null &&
      SourceSentencePlayer.hasOriginalRange(sentenceStartMs, sentenceEndMs) &&
      ref.read(mediaReadinessProvider(audioItemId)).isAwaitingDownload) {
    showMediaReadinessToast(context, ref, audioItemId);
    return AudioPlaybackResult.cancelled;
  }
  final player = SourceSentencePlayer(
    audioItemDao: ref.read(audioItemDaoProvider),
    audioClipPlayer: ref.read(shortAudioPlayerProvider),
    speak: (text, playbackKey) => ref
        .read(textPlaybackProvider.notifier)
        .speakWithResult(text, key: playbackKey),
  );
  final result = await player.play(
    audioItemId: audioItemId,
    sentenceText: sentenceText,
    sentenceStartMs: sentenceStartMs,
    sentenceEndMs: sentenceEndMs,
    playbackKey: key,
  );
  if (result == AudioPlaybackResult.failed && context.mounted && l10n != null) {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.playbackFailedTitle),
        content: Text(l10n.playbackFailedMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.cancel),
          ),
        ],
      ),
    );
  }
  return result;
}

/// 收藏页面
class FavoritesScreen extends ConsumerStatefulWidget {
  const FavoritesScreen({super.key});

  @override
  ConsumerState<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends ConsumerState<FavoritesScreen> {
  _FavoritesView _currentView = _FavoritesView.sentences;
  late final AppLifecycleListener _lifecycleListener;

  /// 收藏 Tab 新手引导 step key（生命周期内稳定）。
  final GlobalKey _keySentencesTab = GlobalKey();
  final GlobalKey _keyVocabularyTab = GlobalKey();

  /// 窗口跨越分栏断点时两个列表会换父节点，用 GlobalKey 保留展开与滚动状态。
  final GlobalKey _keySentencesView = GlobalKey();
  final GlobalKey _keyWordsView = GlobalKey();

  @override
  void initState() {
    super.initState();
    _lifecycleListener = AppLifecycleListener(
      onStateChange: (state) {
        // 应用回到前台时，到期时间可能已跨过当前时刻；重新读取当前入口数量。
        if (state == AppLifecycleState.resumed) {
          refreshFavoriteReviewDueCounts(ref);
        }
      },
    );
  }

  @override
  void dispose() {
    _lifecycleListener.dispose();
    super.dispose();
  }

  /// 上一次排版是否为双列，仅用于在布局切换时记录一次日志。
  bool? _loggedTwoColumn;

  void _logLayoutChange(bool isTwoColumn, double width) {
    if (_loggedTwoColumn == isTwoColumn) return;
    _loggedTwoColumn = isTwoColumn;
    AppLogger.log(
      'FavoritesLayout',
      '布局切换: columns=${isTwoColumn ? 2 : 1}, '
          'width=${width.toStringAsFixed(0)}',
    );
  }

  /// 收藏页重新可见时同时刷新两类入口，避免 StatefulShell 保留旧 Future。
  void _refreshDueCounts() => refreshFavoriteReviewDueCounts(ref);

  /// 打开收藏复习共享设置；收藏页不预展开任一内容分区。
  Future<void> _openReviewSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => BookmarkReviewSettingsSheet(
        task: FavoriteReviewSettingsTask.favorites,
      ),
    );
  }

  /// 导出收藏：先在弹窗中选择内容（句子 / 词汇），确认后进入预览页生成 PDF。
  ///
  /// 数量取自全部收藏（不区分当前子 tab），两类都可单独或同时导出。
  Future<void> _exportFavorites() async {
    final sentenceCount = ref.read(bookmarkListProvider).value?.length ?? 0;
    final wordCount =
        (ref.read(savedWordListProvider).value?.length ?? 0) +
        (ref.read(savedSenseGroupListProvider).value?.length ?? 0);
    final options = await showFavoritesExportDialog(
      context,
      sentenceCount: sentenceCount,
      wordCount: wordCount,
    );
    if (options == null || !mounted) return;
    await AppRoutes.pushNested<void>(
      context,
      AppRoutes.favoritesExportPreviewSegment,
      extra: FavoritesExportRequest(
        options: options,
        format: FavoritesExportFormat.pdf,
      ),
    );
  }

  /// 打开收藏回收站，并在返回后刷新待复习数量。
  Future<void> _openRecycleBin() async {
    await showFavoritesRecycleBinSheet(context: context);
    if (mounted) _refreshDueCounts();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isMainTabActive = MainTabVisibilityScope.isVisible(context, 2);

    // 获取收藏数量
    final bookmarksAsync = ref.watch(bookmarkListProvider);
    final sentenceCount = bookmarksAsync.value?.length;
    final wordCount = ref.watch(savedWordListProvider).value?.length ?? 0;
    final phraseCount =
        ref.watch(savedSenseGroupListProvider).value?.length ?? 0;
    final vocabCount = wordCount + phraseCount;

    // ----- 新手引导 flow 声明 -----
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final tooltipDescColor = isDark
        ? const Color(0xFF9BA3AE)
        : const Color(0xFF5A6270);
    final stepSentencesList = GuideStep(
      key: _keySentencesTab,
      description: l10n.guideFavoritesSentencesListDescription,
      descriptionWidget: Text(
        l10n.guideFavoritesSentencesListDescription,
        style: TextStyle(
          fontSize: 13,
          height: 1.55,
          fontWeight: FontWeight.w400,
          color: tooltipDescColor,
        ),
      ),
    );
    final stepWordsList = GuideStep(
      key: _keyVocabularyTab,
      description: l10n.guideFavoritesVocabularyListDescription,
    );

    final flows = <GuideFlow>[
      GuideFlow(
        flowId: GuideFlowIds.favoritesTabsOverview,
        // 两个目标都是固定存在的 Tab；页面首次可见时连续展示，不依赖收藏数据。
        shouldRun: true,
        steps: [stepSentencesList, stepWordsList],
      ),
    ];

    return GuideFlowSequenceHost(
      flows: flows,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // 高度取整个窗口而非约束高度，避免键盘弹出时切换布局。
          final isTwoColumn =
              constraints.maxWidth >= _kTwoColumnMinWidth &&
              MediaQuery.sizeOf(context).height >= _kTwoColumnMinHeight;
          _logLayoutChange(isTwoColumn, constraints.maxWidth);
          final sentencesView = _SentencesView(key: _keySentencesView);
          final wordsView = _WordsView(
            key: _keyWordsView,
            // 仅词汇列表可见时才预热（单列下 IndexedStack 会同时构建两个列表，
            // 不门控则停在句子 tab 也会为词汇起引擎合成、浪费 CPU）。
            isActive:
                isMainTabActive &&
                (isTwoColumn || _currentView == _FavoritesView.words),
          );

          return Scaffold(
            appBar: AppBar(
              actionsPadding: const EdgeInsets.only(right: AppSpacing.s),
              title: UserSyncShortcutTitle(title: l10n.favorites),
              actions: [
                IconButton(
                  key: const Key('favorites-statistics'),
                  icon: SvgPicture.asset(
                    'assets/icon/bar-chart.svg',
                    width: 21,
                    height: 21,
                    colorFilter: ColorFilter.mode(
                      Theme.of(context).colorScheme.onSurfaceVariant,
                      BlendMode.srcIn,
                    ),
                  ),
                  tooltip: '复习统计',
                  onPressed: () async {
                    await context.push<void>(AppRoutes.reviewStatistics);
                    if (mounted) _refreshDueCounts();
                  },
                ),
                PopupMenuButton<_FavoritesMoreAction>(
                  key: const Key('favorites-more'),
                  icon: const Icon(Icons.more_horiz),
                  tooltip: MaterialLocalizations.of(context).showMenuTooltip,
                  onSelected: (action) {
                    switch (action) {
                      case _FavoritesMoreAction.recycleBin:
                        unawaited(_openRecycleBin());
                      case _FavoritesMoreAction.reviewSettings:
                        unawaited(_openReviewSettings());
                      case _FavoritesMoreAction.export:
                        unawaited(_exportFavorites());
                    }
                  },
                  itemBuilder: (context) => [
                    appPopupMenuItem(
                      context,
                      value: _FavoritesMoreAction.reviewSettings,
                      icon: const Icon(Icons.tune),
                      label: l10n.bookmarkReviewSettingsTitle,
                    ),
                    appPopupMenuItem(
                      context,
                      value: _FavoritesMoreAction.export,
                      icon: const SvgActionIcon(
                        assetName: 'assets/icon/upload.svg',
                      ),
                      label: l10n.favoritesExportMenu,
                    ),
                    appPopupMenuItem(
                      context,
                      value: _FavoritesMoreAction.recycleBin,
                      icon: const Icon(Icons.restore),
                      label: l10n.recycleBinTitle,
                    ),
                  ],
                ),
              ],
            ),
            body: Column(
              children: [
                // 句子 / 词汇切换（仅单列）
                if (!isTwoColumn)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.m,
                      vertical: AppSpacing.s,
                    ),
                    child: _FavoritesSegmentedControl(
                      key: const Key('favorites-segmented-control-shell'),
                      selected: _currentView,
                      sentences: _FavoritesSegment(
                        guideStep: stepSentencesList,
                        segmentKey: const Key('favorites-sentences-segment'),
                        selected: _currentView == _FavoritesView.sentences,
                        // 图标与学习页的收藏复习入口一致。
                        icon: CupertinoIcons.text_bubble_fill,
                        title: l10n.favoritesSentences,
                        count: sentenceCount,
                        countKey: const Key('favorites-sentences-count'),
                        onTap: () =>
                            _selectFavoritesView(_FavoritesView.sentences),
                      ),
                      words: _FavoritesSegment(
                        guideStep: stepWordsList,
                        segmentKey: const Key('favorites-vocabulary-segment'),
                        selected: _currentView == _FavoritesView.words,
                        icon: CupertinoIcons.book_fill,
                        title: l10n.favoritesVocabulary,
                        count: vocabCount,
                        countKey: const Key('favorites-vocabulary-count'),
                        onTap: () => _selectFavoritesView(_FavoritesView.words),
                      ),
                    ),
                  ),

                // 内容区域
                // 词汇列表的 AI 查词面板挂在这里，层级高于底部悬浮按钮
                Expanded(
                  child: DictionaryPanelHost(
                    handleBackButton: true,
                    child: isTwoColumn
                        ? FavoritesSplitView(
                            left: _FavoritesColumn(
                              guideStep: stepSentencesList,
                              icon: CupertinoIcons.text_bubble,
                              title: l10n.favoritesSentences,
                              count: sentenceCount,
                              countKey: const Key('favorites-sentences-count'),
                              list: sentencesView,
                              reviewButton:
                                  const _FloatingSentenceReviewButton(),
                            ),
                            right: _FavoritesColumn(
                              guideStep: stepWordsList,
                              icon: CupertinoIcons.book,
                              title: l10n.favoritesVocabulary,
                              count: vocabCount,
                              countKey: const Key('favorites-vocabulary-count'),
                              list: wordsView,
                              reviewButton: const _FloatingFlashcardButton(),
                            ),
                          )
                        : Stack(
                            children: [
                              // IndexedStack 保留两个 tab 的状态，切换不重建
                              IndexedStack(
                                index: _currentView.index,
                                children: [sentencesView, wordsView],
                              ),

                              // 底部悬浮复习按钮
                              if (_currentView == _FavoritesView.sentences)
                                const _FloatingSentenceReviewButton()
                              else
                                const _FloatingFlashcardButton(),
                            ],
                          ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// 切换收藏视图并刷新两个入口的待复习数量。
  void _selectFavoritesView(_FavoritesView nextView) {
    if (_currentView == nextView) return;
    debugPrint('[PERF] tab 切换: $nextView');
    final sw = Stopwatch()..start();
    setState(() => _currentView = nextView);
    // IndexedStack 会保留两个 Tab；显式失效避免复用旧 Future 结果。
    _refreshDueCounts();
    debugPrint('[PERF] setState 完成: ${sw.elapsedMilliseconds}ms');
  }
}

// ============================================================
// 句子视图
// ============================================================

/// 句子视图 — 按音频分组展示收藏的书签句子
class _SentencesView extends ConsumerStatefulWidget {
  const _SentencesView({super.key});

  @override
  ConsumerState<_SentencesView> createState() => _SentencesViewState();
}

class _SentencesViewState extends ConsumerState<_SentencesView> {
  @override
  Widget build(BuildContext context) {
    final bookmarksAsync = ref.watch(bookmarkListProvider);

    return bookmarksAsync.when(
      loading: () => const Center(child: CircularProgressIndicator.adaptive()),
      error: (e, _) => Center(child: Text('Error: $e')),
      data: (allBookmarks) {
        if (allBookmarks.isEmpty) {
          return _buildEmptyState(context, isSentences: true);
        }

        // 按音频名称分组
        final grouped = <String, List<BookmarkWithAudio>>{};
        for (final item in allBookmarks) {
          (grouped[item.bookmark.audioItemId] ??= []).add(item);
        }

        return ListView.builder(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.m,
            AppSpacing.s,
            AppSpacing.m,
            80, // 底部留出悬浮按钮空间
          ),
          itemCount: grouped.length,
          itemBuilder: (context, index) {
            final audioId = grouped.keys.elementAt(index);
            final items = grouped[audioId]!;
            final audioName = items.first.audioName;
            final tile = _AudioBookmarkGroup(
              audioId: audioId,
              audioName: audioName,
              bookmarks: items,
            );
            return tile;
          },
        );
      },
    );
  }
}

/// 底部悬浮句子复习按钮
class _FloatingSentenceReviewButton extends ConsumerWidget {
  const _FloatingSentenceReviewButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final allBookmarks = ref.watch(bookmarkListProvider).value ?? [];
    if (allBookmarks.isEmpty) return const SizedBox.shrink();

    // 过滤掉无效书签（迁移遗留的无时长条目）
    final validBookmarks = allBookmarks.where((b) {
      final duration = b.bookmark.endTime - b.bookmark.startTime;
      return duration > 0 && b.bookmark.sentenceText.isNotEmpty;
    }).toList();
    if (validBookmarks.isEmpty) return const SizedBox.shrink();

    final dueCountAsync = ref.watch(favoriteSentenceDueCountProvider);
    final dueCount = dueCountAsync.value;
    final l10n = AppLocalizations.of(context)!;

    return _FloatingReviewButton(
      leading: dueCount == 0
          ? const Text('🎉', style: TextStyle(fontSize: 18))
          : const Icon(Icons.style_outlined, size: 18),
      // 待复习数量尚未加载时不回退显示总收藏数，避免切换 Tab 时文案闪烁。
      label: dueCount == null
          ? l10n.downloadLoading
          : dueCount == 0
          ? l10n.bookmarkReviewNothingToReview
          : l10n.bookmarkReviewDueCount(dueCount),
      enabled: dueCount != null && dueCount > 0,
      onPressed: () => _startSentenceReview(
        context,
        ref,
        sentenceCount: validBookmarks.length,
      ),
    );
  }
}

/// 进入收藏句复习并在返回后刷新待复习数量；[audioItemId] 非空时只复习该材料。
Future<void> _startSentenceReview(
  BuildContext context,
  WidgetRef ref, {
  required int sentenceCount,
  String? audioItemId,
}) async {
  ref
      .read(usageTrackerProvider)
      .record(
        UsageEvent.bookmarkReviewButtonTapped,
        analyticsParams: {
          EventParams.totalSentencesCount: sentenceCount,
          if (audioItemId != null) EventParams.reviewScope: 'item',
        },
      );
  final item = audioItemId ?? 'all';
  AppLogger.log('FavoriteSentenceReview', 'entry.tap item=$item');
  await maybePromptFavoriteAutoAdvance(context: context, ref: ref);
  if (!context.mounted) return;
  final stopwatch = Stopwatch()..start();
  await ref
      .read(bookmarkReviewProvider.notifier)
      .initialize(audioItemId: audioItemId);
  AppLogger.log(
    'FavoriteSentenceReview',
    'entry.initialized item=$item elapsedMs=${stopwatch.elapsedMilliseconds}',
  );
  if (!context.mounted) return;
  await context.push<void>(AppRoutes.bookmarkReview);
  AppLogger.log('FavoriteSentenceReview', 'entry.returned item=$item');
  if (context.mounted) {
    // 返回收藏页时重新计算，覆盖评分、取消收藏及会话停留期间到期的卡片。
    refreshFavoriteReviewDueCounts(ref);
  }
}

/// 展开的材料分组上的「只复习本篇」按钮。
class _ItemReviewButton extends ConsumerWidget {
  const _ItemReviewButton({
    required this.audioItemId,
    required this.sentenceCount,
  });

  final String audioItemId;
  final int sentenceCount;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final dueCount = ref
        .watch(favoriteSentenceItemDueCountProvider(audioItemId))
        .value;

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // 胶囊形按钮，数量单独放在深一级的角标里；高度与词汇卡片的 AI 按钮一致。
    // 主色实底：展开后的标题区是灰底，浅色底对比不足。
    return FilledButton.icon(
      key: ValueKey('favorite-item-review-$audioItemId'),
      style: FilledButton.styleFrom(
        backgroundColor: colorScheme.primary,
        foregroundColor: colorScheme.onPrimary,
        // 悬浮与按下只加深同色底，不加阴影。
        overlayColor: colorScheme.onPrimary,
        elevation: 0,
        shadowColor: Colors.transparent,
        minimumSize: const Size(0, 32),
        padding: const EdgeInsets.fromLTRB(12, 4, 5, 4),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const StadiumBorder(),
        textStyle: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
      onPressed: dueCount == null || dueCount == 0
          ? null
          : () => _startSentenceReview(
              context,
              ref,
              sentenceCount: sentenceCount,
              audioItemId: audioItemId,
            ),
      icon: const Icon(Icons.style_outlined, size: 16),
      label: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(l10n.favoritesItemReview),
          // 数量尚未读到时不显示角标。
          if (dueCount != null) ...[
            const SizedBox(width: AppSpacing.s),
            Container(
              // 只约束最小尺寸，系统放大字体时角标随文字增高。
              constraints: const BoxConstraints(minWidth: 24, minHeight: 22),
              padding: const EdgeInsets.symmetric(horizontal: 6),
              decoration: BoxDecoration(
                color: colorScheme.onPrimary.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(11),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text('$dueCount'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 底部悬浮 Flashcard 按钮
class _FloatingFlashcardButton extends ConsumerWidget {
  const _FloatingFlashcardButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final savedWordsAsync = ref.watch(savedWordListProvider);
    final savedPhrasesAsync = ref.watch(savedSenseGroupListProvider);

    final words = savedWordsAsync.value ?? [];
    final phrases = savedPhrasesAsync.value ?? [];
    final totalCount = words.length + phrases.length;

    if (totalCount == 0) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context)!;
    final dueCountAsync = ref.watch(favoriteVocabularyDueCountProvider);
    final dueCount = dueCountAsync.value;
    return _FloatingReviewButton(
      leading: dueCount == 0
          ? const Text('🎉', style: TextStyle(fontSize: 18))
          : const Icon(Icons.style_outlined, size: 18),
      // 待复习数量尚未加载时不回退显示总收藏数，避免切换 Tab 时文案闪烁。
      label: dueCount == null
          ? l10n.downloadLoading
          : dueCount == 0
          ? l10n.favoriteReviewNothingToReview
          : l10n.favoriteVocabularyReviewDueCount(dueCount),
      enabled: dueCount != null && dueCount > 0,
      onPressed: () async {
        ref
            .read(usageTrackerProvider)
            .record(
              UsageEvent.flashcardButtonTapped,
              analyticsParams: {EventParams.totalCards: totalCount},
            );
        await maybePromptFavoriteAutoAdvance(context: context, ref: ref);
        if (!context.mounted) return;
        await ref.read(favoriteVocabularyReviewProvider.notifier).initialize();
        if (!context.mounted) return;
        await context.push<void>(AppRoutes.favoriteVocabularyReview);
        if (context.mounted) {
          // 返回收藏页时重新计算，避免保留进入复习前的缓存数量。
          refreshFavoriteReviewDueCounts(ref);
        }
      },
    );
  }
}

/// 底部悬浮复习按钮 — 渐变遮罩 + 全宽 FilledButton
class _FloatingReviewButton extends StatelessWidget {
  final Widget leading;
  final String label;
  final VoidCallback onPressed;

  final bool enabled;

  const _FloatingReviewButton({
    required this.leading,
    required this.label,
    required this.onPressed,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // 常规字号保持紧凑 36px；放大系统字体时允许按文本自然增高，
    // 避免全局 FilledButton 的垂直内边距把复习文案裁切掉。
    Widget button = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 36),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: enabled ? onPressed : null,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              leading,
              const SizedBox(width: 8),
              Flexible(child: Text(label, textAlign: TextAlign.center)),
            ],
          ),
        ),
      ),
    );
    final buttonBox = Container(
      color: theme.colorScheme.surface,
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.l,
        0,
        AppSpacing.l,
        AppSpacing.m,
      ),
      child: button,
    );

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // 渐变遮罩
          IgnorePointer(
            child: Container(
              height: 24,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    theme.colorScheme.surface.withValues(alpha: 0.0),
                    theme.colorScheme.surface,
                  ],
                ),
              ),
            ),
          ),
          // 按钮区域
          buttonBox,
        ],
      ),
    );
  }
}

/// 收藏页统一的可展开卡片：细描边，展开后标题区铺浅色底、正文保持卡片底色。
class _FavoriteExpansionCard extends StatefulWidget {
  const _FavoriteExpansionCard({
    required this.titleBuilder,
    required this.children,
    this.subtitle,
    this.actionsBuilder,
    this.controller,
  });

  final Widget Function(bool isExpanded) titleBuilder;

  /// 仅收起时显示的预览行
  final Widget? subtitle;

  /// 展开箭头左侧的内容（数量、发音与 AI 按钮等）
  final List<Widget> Function(bool isExpanded)? actionsBuilder;
  final ExpansibleController? controller;
  final List<Widget> children;

  @override
  State<_FavoriteExpansionCard> createState() => _FavoriteExpansionCardState();
}

class _FavoriteExpansionCardState extends State<_FavoriteExpansionCard> {
  static const Duration _chevronDuration = Duration(milliseconds: 200);

  /// 标题行右侧内容最多占卡片宽度的比例
  static const double _maxTrailingFraction = 0.6;

  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.only(bottom: AppSpacing.s),
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      // 深色沿用主题自带描边；浅色主题卡片无描边，这里补一条细线。
      shape: theme.brightness == Brightness.dark
          ? null
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: colorScheme.outlineVariant.withValues(alpha: 0.6),
              ),
            ),
      child: LayoutBuilder(
        builder: (context, constraints) => ExpansionTile(
          controller: widget.controller,
          shape: const Border(),
          collapsedShape: const Border(),
          backgroundColor: AppTheme.settingsExpandedBackground(
            theme.brightness,
          ),
          childrenPadding: EdgeInsets.zero,
          minTileHeight: 52,
          tilePadding: const EdgeInsets.only(
            left: AppSpacing.m,
            right: AppSpacing.s,
          ),
          onExpansionChanged: (expanded) =>
              setState(() => _isExpanded = expanded),
          title: widget.titleBuilder(_isExpanded),
          subtitle: _isExpanded ? null : widget.subtitle,
          // 窄屏或放大字号时右侧内容等比缩小，给标题留出空间。
          trailing: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: constraints.maxWidth * _maxTrailingFraction,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ...?widget.actionsBuilder?.call(_isExpanded),
                  const SizedBox(width: AppSpacing.s),
                  AnimatedRotation(
                    turns: _isExpanded ? 0.5 : 0,
                    duration: _chevronDuration,
                    child: Icon(
                      Icons.expand_more,
                      color: colorScheme.onSurfaceVariant.withValues(
                        alpha: 0.6,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          children: [
            Material(
              color: colorScheme.surface,
              child: SizedBox(
                width: double.infinity,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: widget.children,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单个音频的书签分组卡片
class _AudioBookmarkGroup extends StatelessWidget {
  final String audioId;
  final String audioName;
  final List<BookmarkWithAudio> bookmarks;

  const _AudioBookmarkGroup({
    required this.audioId,
    required this.audioName,
    required this.bookmarks,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;

    return _FavoriteExpansionCard(
      titleBuilder: (_) => Text(
        audioName,
        style: theme.textTheme.titleSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      actionsBuilder: (isExpanded) => [
        Text(
          l10n.favoritesBookmarkCount(bookmarks.length),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        if (isExpanded) ...[
          const SizedBox(width: AppSpacing.s),
          _ItemReviewButton(
            audioItemId: audioId,
            sentenceCount: bookmarks.length,
          ),
        ],
      ],
      children: [
        for (int i = 0; i < bookmarks.length; i++) ...[
          if (i > 0)
            Divider(
              height: 1,
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
            ),
          _BookmarkSentenceTile(
            bookmark: bookmarks[i].bookmark,
            audioId: audioId,
            audioName: audioName,
            displayNumber: i + 1,
          ),
        ],
      ],
    );
  }
}

/// 单条书签句子列表项（可展开查看翻译/解析，支持播放和点词查词典）
class _BookmarkSentenceTile extends ConsumerStatefulWidget {
  final Bookmark bookmark;
  final String audioId;
  final String audioName;
  final int displayNumber;

  const _BookmarkSentenceTile({
    required this.bookmark,
    required this.audioId,
    required this.audioName,
    required this.displayNumber,
  });

  @override
  ConsumerState<_BookmarkSentenceTile> createState() =>
      _BookmarkSentenceTileState();
}

class _BookmarkSentenceTileState extends ConsumerState<_BookmarkSentenceTile> {
  /// 播放该句子的原声片段
  Future<void> _playSentence() async {
    final key = 'saved-sentence:${widget.bookmark.id}';
    final player = ref.read(shortAudioPlayerProvider);
    if (player.state.playingKey == key) {
      await player.stop();
      return;
    }
    try {
      final start = Duration(
        milliseconds: (widget.bookmark.startTime * 1000).round(),
      );
      final end = Duration(
        milliseconds: (widget.bookmark.endTime * 1000).round(),
      );
      final result = await LocalAudioRangePlayer(
        audioItemDao: ref.read(audioItemDaoProvider),
        audioClipPlayer: player,
      ).play(
        audioItemId: widget.audioId,
        start: start,
        end: end,
        playbackKey: key,
      );
      if (result != AudioPlaybackResult.failed) return;
    } catch (error) {
      AppLogger.log(
        'FavoritesPlayback',
        'sentence playback failed audio=${widget.audioId}: $error',
      );
    }
    if (mounted) showMediaReadinessToast(context, ref, widget.audioId);
  }

  /// 跳转到句子详情页（单句精听）；视频材料会先加载画面再进入讲解页。
  void _openDetail() {
    final bm = widget.bookmark;
    unawaited(
      openFavoriteSentenceDetail(
        context: context,
        ref: ref,
        audioItemId: widget.audioId,
        sentenceText: bm.sentenceText,
        sentenceStartMs: (bm.startTime * 1000).round(),
        sentenceEndMs: (bm.endTime * 1000).round(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bm = widget.bookmark;
    final hasText = bm.sentenceText.trim().isNotEmpty;

    // 提前捕获统一生命周期服务，避免 Dismissible 销毁 widget 后 ref 失效。
    final sentenceLifecycle = ref.read(favoriteSentenceLifecycleProvider);

    return Dismissible(
      key: ValueKey('bookmark_${bm.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.l),
        color: theme.colorScheme.error,
        child: Icon(Icons.bookmark_remove, color: theme.colorScheme.onError),
      ),
      onDismissed: (_) {
        unawaited(sentenceLifecycle.removeBookmark(bm));
      },
      child: _FavoriteSourceSentenceTile(
        // 旧版本同步的播客与网盘收藏可能不带文字，素材未下载时既无文字也无法试听：
        // 显示说明，点击正文与箭头一样打开讲解页并下载。
        sentenceText: hasText
            ? bm.sentenceText
            : AppLocalizations.of(context)!.favoriteSentenceTextPending,
        displayNumber: widget.displayNumber,
        displayNumberKey: ValueKey('saved-sentence-number-${bm.id}'),
        onPlay: hasText ? _playSentence : _openDetail,
        onOpenDetail: _openDetail,
      ),
    );
  }
}

/// 收藏句与词汇来源句共用的分段交互行。
///
/// 左侧正文负责来源句试听；右侧整块操作区进入句子讲解页，降低箭头误触。
class _FavoriteSourceSentenceTile extends StatelessWidget {
  final String sentenceText;
  final int? displayNumber;
  final Key? displayNumberKey;
  final VoidCallback onPlay;
  final VoidCallback? onOpenDetail;

  /// 需要在句中高亮的收藏词汇
  final String? highlight;

  const _FavoriteSourceSentenceTile({
    super.key,
    required this.sentenceText,
    required this.onPlay,
    this.displayNumber,
    this.displayNumberKey,
    this.onOpenDetail,
    this.highlight,
  });

  /// 按整词、忽略大小写匹配 [highlight]；匹配不到时整句按原样显示。
  TextSpan _sentenceSpan(Color highlightColor) {
    final target = highlight?.trim() ?? '';
    if (target.isEmpty) return TextSpan(text: sentenceText);
    final pattern = RegExp(
      '(?<![A-Za-z])${RegExp.escape(target)}(?![A-Za-z])',
      caseSensitive: false,
    );
    final spans = <TextSpan>[];
    sentenceText.splitMapJoin(
      pattern,
      onMatch: (match) {
        spans.add(
          TextSpan(
            text: match[0],
            style: TextStyle(
              color: highlightColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        );
        return '';
      },
      onNonMatch: (text) {
        spans.add(TextSpan(text: text));
        return '';
      },
    );
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = displayNumber;
    final canOpenDetail = onOpenDetail != null;
    final leftPadding = number == null ? 0.0 : AppSpacing.m;
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: InkWell(
                onTap: onPlay,
                child: Padding(
                  // 无编号的来源句与外层释义、分隔线共用左边界；收藏句保留编号所需的内边距。
                  padding: EdgeInsets.only(
                    left: leftPadding,
                    right: AppSpacing.s,
                    top: 12,
                    bottom: 12,
                  ),
                  child: Row(
                    children: [
                      if (number != null) ...[
                        SizedBox(
                          key: displayNumberKey,
                          width: 24,
                          child: Text(
                            '$number',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text.rich(
                          _sentenceSpan(theme.colorScheme.primary),
                          style: theme.textTheme.bodyMedium?.copyWith(
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (canOpenDetail)
              SizedBox(
                key: const Key('favorite-source-sentence-open-action'),
                width: 42,
                child: Material(
                  // 默认保持透明，仅由 InkWell 提供按下、悬停等即时反馈。
                  color: Colors.transparent,
                  child: Semantics(
                    button: true,
                    label: 'Open sentence explanation',
                    child: InkWell(
                      onTap: onOpenDetail,
                      child: Center(
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 20,
                          color: theme.colorScheme.onSurfaceVariant.withValues(
                            alpha: 0.55,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// 单词视图
// ============================================================

/// 单词视图 — 按收藏时间倒序展示
///
/// 批量预加载字典释义，所有释义一次性渲染（不会逐个闪烁）。
class _WordsView extends ConsumerStatefulWidget {
  /// 词汇列表当前是否可见（单列下 IndexedStack 会同时构建两个列表，用此门控预热——
  /// 仅可见时才为词汇起引擎合成）。
  final bool isActive;

  const _WordsView({super.key, this.isActive = false});

  @override
  ConsumerState<_WordsView> createState() => _WordsViewState();
}

class _WordsViewState extends ConsumerState<_WordsView> {
  /// 批量查询得到的字典条目缓存
  Map<String, DictEntry> _dictMap = {};

  /// 上次触发查询的单词列表，用于去重
  List<String> _lastWordKeys = [];

  /// 预热控制器（build 时缓存，dispose 内不能再读 ref）。
  TextPlaybackController? _textPlaybackController;
  bool _isScrolling = false;
  int _scrollSession = 0;

  bool _handleScroll(ScrollNotification notification) {
    if (!widget.isActive) return false;
    if (notification is ScrollStartNotification && !_isScrolling) {
      _isScrolling = true;
      final startedSession = ++_scrollSession;
      AppLogger.log(
        'FavoritesTts',
        'scroll start session=$startedSession: cancel prewarm',
      );
      _textPlaybackController?.cancelTextPrewarm(owner: this);
      // 让已创建的 tile 收到 isScrolling=true 并清除提交标记；滚动停止后
      // 才能对当前视口重新提交预热。通知在布局期派发，延后重建避免 frame 异常。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.isActive &&
            _isScrolling &&
            _scrollSession == startedSession) {
          setState(() {});
        }
      });
    } else if (notification is ScrollEndNotification && _isScrolling) {
      _isScrolling = false;
      final completedSession = ++_scrollSession;
      AppLogger.log(
        'FavoritesTts',
        'scroll end session=$completedSession: schedule visible tile prewarm',
      );
      // ScrollEndNotification 可能由 Viewport 布局期间派发，延后重建以避免在布局期
      // 调度 build；会话号确保下一次滚动已开始时不恢复旧视口的预热。
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            widget.isActive &&
            !_isScrolling &&
            _scrollSession == completedSession) {
          AppLogger.log(
            'FavoritesTts',
            'scroll restore session=$completedSession: rebuild visible tiles',
          );
          setState(() {});
        } else {
          AppLogger.log(
            'FavoritesTts',
            'scroll restore discarded session=$completedSession '
                'active=${widget.isActive} scrolling=$_isScrolling '
                'current=$_scrollSession',
          );
        }
      });
    }
    return false;
  }

  @override
  void didUpdateWidget(_WordsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 切离词汇 tab（IndexedStack 不销毁本视图）时取消在途预热。
    if (oldWidget.isActive && !widget.isActive) {
      _textPlaybackController?.cancelTextPrewarm(owner: this);
    }
  }

  @override
  void dispose() {
    // 离开收藏页即停止在途 CDN 查询。
    _textPlaybackController?.cancelTextPrewarm(owner: this);
    super.dispose();
  }

  /// 当单词列表变化时，批量查询字典释义
  Future<void> _loadDictEntries(List<SavedWord> words) async {
    final wordStrings = words.map((w) => w.word).toList();
    // 单词列表未变化时跳过
    if (_listEquals(wordStrings, _lastWordKeys)) return;
    _lastWordKeys = wordStrings;

    final entries = await ref
        .read(dictionaryServiceProvider)
        .lookupAll(wordStrings);
    // 查询期间列表已变化时丢弃过期结果，避免旧释义覆盖新列表
    if (!mounted || !_listEquals(wordStrings, _lastWordKeys)) return;
    setState(() => _dictMap = entries);
  }

  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final savedWordsAsync = ref.watch(savedWordListProvider);
    final savedPhrasesAsync = ref.watch(savedSenseGroupListProvider);

    // 等待两个数据源都加载完成
    if (savedWordsAsync.isLoading || savedPhrasesAsync.isLoading) {
      return const Center(child: CircularProgressIndicator.adaptive());
    }
    if (savedWordsAsync.hasError) {
      return Center(child: Text('Error: ${savedWordsAsync.error}'));
    }

    final words = savedWordsAsync.value ?? [];
    final phrases = savedPhrasesAsync.value ?? [];

    if (words.isEmpty && phrases.isEmpty) {
      return _buildEmptyState(context, isSentences: false);
    }

    // 触发批量字典查询
    _loadDictEntries(words);

    // 合并并按 createdAt 倒序排列
    final items = <_VocabularyItem>[
      for (final w in words) _VocabularyWord(w),
      for (final p in phrases) _VocabularyPhrase(p),
    ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));

    // Tile 负责提交 CDN 预热；父视图缓存控制器以便切 tab 或离页时取消任务。
    if (widget.isActive) {
      _textPlaybackController = ref.read(textPlaybackProvider.notifier);
    }

    return NotificationListener<ScrollNotification>(
      onNotification: _handleScroll,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.m,
          AppSpacing.s,
          AppSpacing.m,
          80,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) {
          final item = items[index];
          final tile = switch (item) {
            _VocabularyWord(word: final w) => _SavedWordTile(
              key: ValueKey('w_${w.id}'),
              savedWord: w,
              dictEntry: _dictMap[w.word],
              expansionController: null,
              isActive: widget.isActive,
              isScrolling: _isScrolling,
              prewarmOwner: this,
            ),
            _VocabularyPhrase(phrase: final p) => _SavedPhraseTile(
              key: ValueKey('p_${p.id}'),
              savedPhrase: p,
              expansionController: null,
              isActive: widget.isActive,
              isScrolling: _isScrolling,
              prewarmOwner: this,
            ),
          };
          return tile;
        },
      ),
    );
  }
}

/// 词汇列表项（单词 / 意群）
sealed class _VocabularyItem {
  DateTime get createdAt;
}

class _VocabularyWord extends _VocabularyItem {
  final SavedWord word;
  _VocabularyWord(this.word);
  @override
  DateTime get createdAt => word.createdAt;
}

class _VocabularyPhrase extends _VocabularyItem {
  final SavedSenseGroup phrase;
  _VocabularyPhrase(this.phrase);
  @override
  DateTime get createdAt => phrase.createdAt;
}

/// 收藏意群列表项（可展开，样式与 _SavedWordTile 一致）
/// 收藏单词、词组和意群共用的标题行发音按钮。
class _FavoriteSpeakButton extends StatelessWidget {
  const _FavoriteSpeakButton({
    required this.buttonKey,
    required this.text,
    this.speakKey,
  });

  final Key buttonKey;
  final String text;
  final String? speakKey;

  @override
  Widget build(BuildContext context) {
    return SpeakButton(
      key: buttonKey,
      text: text,
      speakKey: speakKey,
      size: 20,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.standard,
      constraints: const BoxConstraints.tightFor(width: 40, height: 40),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(40),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
    );
  }
}

/// 词汇列表项的 AI 查词入口：直接复用查词面板的 [AiSourceButton]，样式保持一致。
/// 点击在收藏页内打开查词面板并预选 AI 源；按钮本身不表达选中态，故 selectedId 传空。
class _FavoriteAiLookupButton extends StatelessWidget {
  const _FavoriteAiLookupButton({
    required this.buttonKey,
    required this.onPressed,
  });

  final Key buttonKey;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AiSourceButton(
      key: buttonKey,
      selectedId: '',
      tinted: true,
      onSelected: (_) => onPressed(),
    );
  }
}

/// 收藏词汇卡片的长按（桌面端右键）菜单：复制、编辑显示文本、取消收藏。
class _VocabularyContextMenuRegion extends StatelessWidget {
  const _VocabularyContextMenuRegion({
    required this.text,
    required this.onEdit,
    required this.onUnsave,
    required this.child,
  });

  /// 当前显示文本：用于复制，也是编辑的初始内容。
  final String text;

  /// 保存编辑后的显示文本。
  final Future<void> Function(String) onEdit;

  /// 与左滑取消收藏共用的操作。
  final VoidCallback onUnsave;
  final Widget child;

  /// 弹出编辑框；长度上限与同步一致，避免保存后无法同步。
  Future<void> _editText(BuildContext context) async {
    final l10n = AppLocalizations.of(context)!;
    final edited = await showTextInputDialog(
      context: context,
      title: l10n.favoritesEditVocabulary,
      labelText: l10n.favoritesEditVocabularyLabel,
      initialValue: text,
      confirmLabel: l10n.save,
      cancelLabel: l10n.cancel,
      validator: (value) {
        if (value.isEmpty) return l10n.favoritesEditVocabularyEmpty;
        if (value.length > favoriteFieldLabelMaxLength) {
          return l10n.favoritesEditVocabularyTooLong(
            favoriteFieldLabelMaxLength,
          );
        }
        return null;
      },
    );
    if (!context.mounted || edited == null || edited == text) return;
    // 保存期间该词汇可能被移出列表，提示须显示在根 Overlay。
    final overlay = Overlay.of(context, rootOverlay: true);
    try {
      await onEdit(edited);
    } catch (error, stackTrace) {
      // 只记录错误类型，数据库异常的内容可能含用户文本。
      AppLogger.log(
        'FavoritesScreen',
        'event=edit_display_text_failed errorType=${error.runtimeType}\n'
            '$stackTrace',
      );
      showAppToast(
        overlayState: overlay,
        message: l10n.sentenceMenuActionFailed,
        icon: Icons.error_outline,
      );
    }
  }

  Future<void> _showContextMenu(BuildContext context, Offset position) async {
    final l10n = AppLocalizations.of(context)!;
    final action = await showSentenceContextMenu(
      context: context,
      position: position,
      isBookmarked: true,
      canToggleBookmark: true,
      canExplain: false,
      includeExplain: false,
      includeEdit: true,
      bookmarkLabel: l10n.favoritesUnsaveVocabulary,
    );
    // 菜单打开期间该词汇可能已被同步移除，此时不再执行操作。
    if (!context.mounted) return;
    switch (action) {
      case SentenceContextAction.copy:
        await Clipboard.setData(ClipboardData(text: text));
        if (!context.mounted) return;
        showAppToast(
          overlayState: Overlay.of(context, rootOverlay: true),
          message: l10n.copied,
        );
      case SentenceContextAction.edit:
        await _editText(context);
      case SentenceContextAction.toggleBookmark:
        onUnsave();
      case SentenceContextAction.explain:
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onLongPressStart: (details) =>
        unawaited(_showContextMenu(context, details.globalPosition)),
    onSecondaryTapDown: (details) =>
        unawaited(_showContextMenu(context, details.globalPosition)),
    child: child,
  );
}

class _SavedPhraseTile extends ConsumerStatefulWidget {
  final SavedSenseGroup savedPhrase;

  /// 仅词汇 tab 激活时预热，避免 IndexedStack 预建子树造成后台合成。
  final bool isActive;
  final bool isScrolling;

  /// 预热所有者（词汇列表）：列表离开词汇 tab 时只取消自己的预热。
  final Object prewarmOwner;

  /// 展开控制器（可选）：用于新手引导时由外部主动展开
  final ExpansibleController? expansionController;

  const _SavedPhraseTile({
    super.key,
    required this.savedPhrase,
    this.expansionController,
    required this.isActive,
    required this.isScrolling,
    required this.prewarmOwner,
  });

  @override
  ConsumerState<_SavedPhraseTile> createState() => _SavedPhraseTileState();
}

class _SavedPhraseTileState extends ConsumerState<_SavedPhraseTile> {
  String? _audioName;
  bool _sourceAudioResolved = false;
  bool _hasSubmittedPrewarm = false;
  String? _lastPrewarmGateLog;

  @override
  void initState() {
    super.initState();
    _sourceAudioResolved = widget.savedPhrase.audioItemId == null;
    _loadAudioName();
    _schedulePrewarm();
  }

  @override
  void didUpdateWidget(_SavedPhraseTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 显示文本变化后需为新文本重新预热发音。
    if (oldWidget.savedPhrase.displayText != widget.savedPhrase.displayText ||
        (oldWidget.isActive && !widget.isActive) ||
        (!oldWidget.isScrolling && widget.isScrolling)) {
      _hasSubmittedPrewarm = false;
    }
    if ((!oldWidget.isActive && widget.isActive) ||
        (oldWidget.isScrolling && !widget.isScrolling)) {
      _schedulePrewarm();
    }
  }

  /// Tile 被列表创建后才提交意群预热；增量接口负责跨 tile 去重与后台排队。
  void _schedulePrewarm() {
    if (!widget.isActive || widget.isScrolling || _hasSubmittedPrewarm) {
      final reason = !widget.isActive
          ? 'inactive'
          : widget.isScrolling
          ? 'scrolling'
          : 'already-submitted';
      if (_lastPrewarmGateLog != reason) {
        AppLogger.log(
          'FavoritesTts',
          '意群 tile 预热暂缓：id=${widget.savedPhrase.id} reason=$reason',
        );
        _lastPrewarmGateLog = reason;
      }
      return;
    }
    _hasSubmittedPrewarm = true;
    _lastPrewarmGateLog = null;
    final text = widget.savedPhrase.displayText;
    final cacheKey = _favoritePrewarmCacheKey(text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        AppLogger.log(
          'FavoritesTts',
          '意群 tile 预热跳过：id=${widget.savedPhrase.id} key=$cacheKey reason=unmounted',
        );
        return;
      }
      final isInViewport = _isInScrollableViewport(context);
      if (!widget.isActive || widget.isScrolling || !isInViewport) {
        _hasSubmittedPrewarm = false;
        final reason = !widget.isActive
            ? 'inactive'
            : widget.isScrolling
            ? 'scrolling'
            : 'outside-viewport';
        AppLogger.log(
          'FavoritesTts',
          '意群 tile 预热跳过：id=${widget.savedPhrase.id} '
              'key=$cacheKey reason=$reason',
        );
        return;
      }
      AppLogger.log(
        'FavoritesTts',
        '意群 tile 提交预热：id=${widget.savedPhrase.id} key=$cacheKey',
      );
      ref
          .read(textPlaybackProvider.notifier)
          .prewarmText(text, owner: widget.prewarmOwner);
    });
  }

  Future<void> _loadAudioName() async {
    final audioId = widget.savedPhrase.audioItemId;
    if (audioId == null) return;
    final dao = ref.read(audioItemDaoProvider);
    final row = await dao.getById(audioId);
    if (mounted) {
      setState(() {
        _audioName = row?.name;
        _sourceAudioResolved = true;
      });
    }
  }

  Future<void> _updateDisplayText(String displayText) => ref
      .read(savedSenseGroupListProvider.notifier)
      .updateDisplayText(widget.savedPhrase.phraseText, displayText);

  /// 取消收藏该意群；左滑与长按菜单共用。
  void _unsave() {
    unawaited(
      ref
          .read(savedSenseGroupListProvider.notifier)
          .removeSenseGroup(widget.savedPhrase.phraseText),
    );
  }

  /// 以意群类型打开 AI 查词面板；来源句随查询传入，便于面板内再次收藏时保留出处。
  void _lookupWithAi() {
    final phrase = widget.savedPhrase;
    DictionaryPanelHost.of(context).show(
      DictionaryPanelQuery(
        word: phrase.displayText,
        bookmarkKey: phrase.phraseText,
        preferredSourceId: AiDictionarySource.sourceId,
        bookmarkKind: DictionaryBookmarkKind.senseGroup,
        audioItemId: phrase.audioItemId,
        sentenceText: phrase.sentenceText,
        sentenceStartMs: phrase.sentenceStartMs,
        sentenceEndMs: phrase.sentenceEndMs,
      ),
    );
  }

  /// 打开来源句讲解：讲解页按收藏区间定位到当前字幕。
  Future<void> _openSourceSentenceDetail() {
    final phrase = widget.savedPhrase;
    final audioItemId = phrase.audioItemId;
    final sentenceText = phrase.sentenceText;
    if (audioItemId == null || sentenceText == null) return Future.value();
    return openFavoriteSentenceDetail(
      context: context,
      ref: ref,
      audioItemId: audioItemId,
      sentenceText: sentenceText,
      sentenceStartMs: phrase.sentenceStartMs,
      sentenceEndMs: phrase.sentenceEndMs,
    );
  }

  /// 播放意群片段（优先意群时间，回退句子时间）
  Future<void> _playSentence() async {
    final phrase = widget.savedPhrase;
    AppLogger.log(
      'FavoritesPlayback',
      'source sentence tap phraseId=${phrase.id} text="${phrase.sentenceText}"',
    );
    final key = 'saved-phrase-source:${phrase.id}';
    final player = ref.read(shortAudioPlayerProvider);

    // 播放来源句子（非意群片段）
    if (player.state.playingKey == key) {
      await player.stop();
      return;
    }
    await _playSourceSentence(
      context,
      ref,
      key: key,
      audioItemId: phrase.audioItemId,
      sentenceText: phrase.sentenceText,
      sentenceStartMs: phrase.sentenceStartMs,
      sentenceEndMs: phrase.sentenceEndMs,
    );
    return;
  }

  @override
  Widget build(BuildContext context) {
    _schedulePrewarm();
    final theme = Theme.of(context);
    final phrase = widget.savedPhrase;
    final aiLookupEnabled = ref
        .watch(visibleDictionarySourcesProvider)
        .any((source) => source.id == AiDictionarySource.sourceId);

    return Dismissible(
      key: ValueKey('phrase_${phrase.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.l),
        color: theme.colorScheme.error,
        child: Icon(Icons.bookmark_remove, color: theme.colorScheme.onError),
      ),
      onDismissed: (_) => _unsave(),
      child: _VocabularyContextMenuRegion(
        text: phrase.displayText,
        onEdit: _updateDisplayText,
        onUnsave: _unsave,
        child: _FavoriteExpansionCard(
          controller: widget.expansionController,
          titleBuilder: (_) => Text(
            phrase.displayText,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          // 收起时仅预览一行，超长内容省略以保持列表紧凑。
          subtitle: phrase.sentenceText != null
              ? Text(
                  phrase.sentenceText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              : null,
          // 发音与 AI 查词仅在展开后出现在标题行。
          actionsBuilder: (isExpanded) => [
            if (isExpanded) ...[
              _FavoriteSpeakButton(
                buttonKey: const Key('favorite_phrase_speak'),
                text: phrase.displayText,
                speakKey: 'favorite-phrase:${phrase.id}',
              ),
              if (aiLookupEnabled) ...[
                const SizedBox(width: AppSpacing.s),
                _FavoriteAiLookupButton(
                  buttonKey: const Key('favorite_phrase_ai_lookup'),
                  onPressed: _lookupWithAi,
                ),
              ],
            ],
          ],
          children: [
            Padding(
              key: const Key('favorite-phrase-expanded-content'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.m,
                0,
                AppSpacing.s,
                AppSpacing.s,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 来源句复用收藏句行：正文试听，箭头打开讲解。
                  if (phrase.sentenceText != null)
                    _FavoriteSourceSentenceTile(
                      key: const Key('favorite-phrase-source-sentence'),
                      sentenceText: phrase.sentenceText!,
                      highlight: phrase.displayText,
                      onPlay: _playSentence,
                      onOpenDetail: _audioName != null
                          ? () => unawaited(_openSourceSentenceDetail())
                          : null,
                    ),

                  // 来源材料
                  if (_audioName != null && phrase.audioItemId != null) ...[
                    const Divider(height: 1),
                    const SizedBox(height: AppSpacing.xs),
                    _SourceAudioReference(
                      key: const Key('favorite-source-audio-reference'),
                      label: _audioName!,
                      onTap: () => context.push(
                        AppRoutes.audioLearningPlan(phrase.audioItemId!),
                      ),
                    ),
                  ] else if (phrase.sentenceText != null &&
                      _sourceAudioResolved) ...[
                    const Divider(height: 1),
                    const SizedBox(height: AppSpacing.xs),
                    const _MissingSourceAudioReference(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 单条收藏单词列表项（可展开）
class _SavedWordTile extends ConsumerStatefulWidget {
  final SavedWord savedWord;

  /// 仅词汇 tab 激活时预热，避免 IndexedStack 预建子树造成后台合成。
  final bool isActive;
  final bool isScrolling;

  /// 由父组件批量预加载的字典条目，避免每个 tile 独立异步查询
  final DictEntry? dictEntry;

  /// 预热所有者（词汇列表）：列表离开词汇 tab 时只取消自己的预热。
  final Object prewarmOwner;

  /// 展开控制器（可选）：用于新手引导时由外部主动展开
  final ExpansibleController? expansionController;

  const _SavedWordTile({
    super.key,
    required this.savedWord,
    this.dictEntry,
    this.expansionController,
    required this.isActive,
    required this.isScrolling,
    required this.prewarmOwner,
  });

  @override
  ConsumerState<_SavedWordTile> createState() => _SavedWordTileState();
}

class _SavedWordTileState extends ConsumerState<_SavedWordTile> {
  /// 源音频名称（异步加载）
  String? _audioName;
  bool _sourceAudioResolved = false;
  bool _hasSubmittedPrewarm = false;
  String? _lastPrewarmGateLog;

  @override
  void initState() {
    super.initState();
    _sourceAudioResolved = widget.savedWord.audioItemId == null;
    _loadAudioName();
    _schedulePrewarm();
  }

  @override
  void didUpdateWidget(_SavedWordTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // 显示文本变化后需为新文本重新预热发音。
    if (oldWidget.savedWord.effectiveDisplayText !=
            widget.savedWord.effectiveDisplayText ||
        (oldWidget.isActive && !widget.isActive) ||
        (!oldWidget.isScrolling && widget.isScrolling)) {
      _hasSubmittedPrewarm = false;
    }
    if ((!oldWidget.isActive && widget.isActive) ||
        (oldWidget.isScrolling && !widget.isScrolling)) {
      _schedulePrewarm();
    }
  }

  /// Tile 被列表创建后才预热；CDN 单词音频命中时无需再生成同词的 TTS 缓存。
  void _schedulePrewarm() {
    if (!widget.isActive || widget.isScrolling || _hasSubmittedPrewarm) {
      final reason = !widget.isActive
          ? 'inactive'
          : widget.isScrolling
          ? 'scrolling'
          : 'already-submitted';
      if (_lastPrewarmGateLog != reason) {
        AppLogger.log(
          'FavoritesTts',
          '单词 tile 预热暂缓：id=${widget.savedWord.id} reason=$reason',
        );
        _lastPrewarmGateLog = reason;
      }
      return;
    }
    _hasSubmittedPrewarm = true;
    _lastPrewarmGateLog = null;
    final word = widget.savedWord.effectiveDisplayText;
    final cacheKey = _favoritePrewarmCacheKey(word);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        AppLogger.log(
          'FavoritesTts',
          '单词 tile 预热跳过：id=${widget.savedWord.id} key=$cacheKey reason=unmounted',
        );
        return;
      }
      final isInViewport = _isInScrollableViewport(context);
      if (!widget.isActive || widget.isScrolling || !isInViewport) {
        _hasSubmittedPrewarm = false;
        final reason = !widget.isActive
            ? 'inactive'
            : widget.isScrolling
            ? 'scrolling'
            : 'outside-viewport';
        AppLogger.log(
          'FavoritesTts',
          '单词 tile 预热跳过：id=${widget.savedWord.id} '
              'key=$cacheKey reason=$reason',
        );
        return;
      }
      AppLogger.log(
        'FavoritesTts',
        '单词 tile 提交预热：id=${widget.savedWord.id} key=$cacheKey',
      );
      ref
          .read(textPlaybackProvider.notifier)
          .prewarmText(word, owner: widget.prewarmOwner);
    });
  }

  /// 加载源音频名称
  Future<void> _loadAudioName() async {
    final audioId = widget.savedWord.audioItemId;
    if (audioId == null) return;
    final dao = ref.read(audioItemDaoProvider);
    final row = await dao.getById(audioId);
    if (mounted) {
      setState(() {
        _audioName = row?.name;
        _sourceAudioResolved = true;
      });
    }
  }

  /// 打开来源句讲解：讲解页按收藏区间定位到当前字幕。
  Future<void> _openSourceSentenceDetail() {
    final word = widget.savedWord;
    final audioItemId = word.audioItemId;
    final sentenceText = word.sentenceText;
    if (audioItemId == null || sentenceText == null) return Future.value();
    return openFavoriteSentenceDetail(
      context: context,
      ref: ref,
      audioItemId: audioItemId,
      sentenceText: sentenceText,
      sentenceStartMs: word.sentenceStartMs,
      sentenceEndMs: word.sentenceEndMs,
    );
  }

  Future<void> _updateDisplayText(String displayText) => ref
      .read(savedWordListProvider.notifier)
      .updateDisplayText(widget.savedWord.word, displayText);

  /// 取消收藏该单词；左滑与长按菜单共用。
  void _unsave() {
    unawaited(
      ref
          .read(savedWordListProvider.notifier)
          .removeWord(widget.savedWord.word),
    );
  }

  /// 以单词类型打开 AI 查词面板；来源句随查询传入，便于面板内再次收藏时保留出处。
  void _lookupWithAi() {
    final word = widget.savedWord;
    DictionaryPanelHost.of(context).show(
      DictionaryPanelQuery(
        word: word.effectiveDisplayText,
        bookmarkKey: word.word,
        preferredSourceId: AiDictionarySource.sourceId,
        audioItemId: word.audioItemId,
        sentenceText: word.sentenceText,
        sentenceStartMs: word.sentenceStartMs,
        sentenceEndMs: word.sentenceEndMs,
      ),
    );
  }

  /// 播放来源句子的原声片段
  ///
  /// 优先使用冗余存储的 sentenceStartMs/sentenceEndMs（不依赖字幕文件），
  /// 仅在无时间信息时回退到加载字幕。
  Future<void> _playSentence() async {
    final word = widget.savedWord;
    final key = 'saved-word-source:${word.id}';
    final player = ref.read(shortAudioPlayerProvider);
    if (player.state.playingKey == key) {
      await player.stop();
      return;
    }
    await _playSourceSentence(
      context,
      ref,
      key: key,
      audioItemId: word.audioItemId,
      sentenceText: word.sentenceText,
      sentenceStartMs: word.sentenceStartMs,
      sentenceEndMs: word.sentenceEndMs,
    );
    return;
  }

  @override
  Widget build(BuildContext context) {
    _schedulePrewarm();
    final theme = Theme.of(context);
    final word = widget.savedWord;
    final dictEntry = widget.dictEntry;
    final previewText = _collapsedPreviewText(word, dictEntry);
    final aiLookupEnabled = ref
        .watch(visibleDictionarySourcesProvider)
        .any((source) => source.id == AiDictionarySource.sourceId);
    return Dismissible(
      key: ValueKey('word_${word.id}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: AppSpacing.l),
        color: theme.colorScheme.error,
        child: Icon(Icons.bookmark_remove, color: theme.colorScheme.onError),
      ),
      onDismissed: (_) => _unsave(),
      child: _VocabularyContextMenuRegion(
        text: word.effectiveDisplayText,
        onEdit: _updateDisplayText,
        onUnsave: _unsave,
        child: _FavoriteExpansionCard(
          controller: widget.expansionController,
          titleBuilder: (_) => Text(
            word.effectiveDisplayText,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          // 收起时仅预览一行，超长内容省略以保持列表紧凑。
          subtitle: previewText != null
              ? Text(
                  previewText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              : null,
          // 发音与 AI 查词仅在展开后出现在标题行。
          actionsBuilder: (isExpanded) => [
            if (isExpanded) ...[
              _FavoriteSpeakButton(
                buttonKey: const Key('favorite_speak'),
                text: word.effectiveDisplayText,
              ),
              if (aiLookupEnabled) ...[
                const SizedBox(width: AppSpacing.s),
                _FavoriteAiLookupButton(
                  buttonKey: const Key('favorite_word_ai_lookup'),
                  onPressed: _lookupWithAi,
                ),
              ],
            ],
          ],
          children: [
            Padding(
              key: const Key('favorite-word-expanded-content'),
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.m,
                0,
                AppSpacing.s,
                AppSpacing.s,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 音标与完整释义仅在在线词典精确命中时展示。
                  if (dictEntry != null) ...[
                    if (dictEntry.phonetic.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.s),
                      Text(
                        '/${dictEntry.phonetic}/',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (dictEntry.translation != null) ...[
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        dictEntry.translation!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          height: 1.6,
                          color: theme.colorScheme.onSurface,
                        ),
                      ),
                    ],

                    // 柯林斯星级 + 考试标签
                    if (dictEntry.collins > 0 ||
                        dictEntry.examTags.isNotEmpty) ...[
                      const SizedBox(height: AppSpacing.s),
                      _buildMetaTags(theme, dictEntry),
                    ],
                    const SizedBox(height: AppSpacing.xs),
                  ],
                  // 来源句复用收藏句行：正文试听，箭头打开讲解。
                  if (word.sentenceText != null)
                    _FavoriteSourceSentenceTile(
                      key: const Key('favorite-word-source-sentence'),
                      sentenceText: word.sentenceText!,
                      highlight: word.effectiveDisplayText,
                      onPlay: _playSentence,
                      onOpenDetail: _audioName != null
                          ? () => unawaited(_openSourceSentenceDetail())
                          : null,
                    ),

                  // 来源材料
                  if (_audioName != null && word.audioItemId != null) ...[
                    const Divider(height: 1),
                    const SizedBox(height: AppSpacing.xs),
                    _SourceAudioReference(
                      key: const Key('favorite-source-audio-reference'),
                      label: _audioName!,
                      onTap: () => context.push(
                        AppRoutes.audioLearningPlan(word.audioItemId!),
                      ),
                    ),
                  ] else if (word.sentenceText != null &&
                      _sourceAudioResolved) ...[
                    const Divider(height: 1),
                    const SizedBox(height: AppSpacing.xs),
                    const _MissingSourceAudioReference(),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 简短副标题：音标 + 首行释义
  String _buildSubtitle(DictEntry entry) {
    final parts = <String>[];
    if (entry.phonetic.isNotEmpty) {
      parts.add('/${entry.phonetic}/');
    }
    if (entry.translation != null && entry.translation!.isNotEmpty) {
      final firstLine = entry.translation!.split('\n').first.trim();
      parts.add(firstLine);
    }
    return parts.join(' ');
  }

  /// 多词收藏优先预览来源句子，单词继续展示词典摘要。
  String? _collapsedPreviewText(SavedWord word, DictEntry? dictEntry) {
    final hasMultipleWords = word.word.trim().contains(RegExp(r'\s'));
    if (hasMultipleWords && (word.sentenceText?.isNotEmpty ?? false)) {
      return word.sentenceText;
    }
    if (dictEntry == null) return null;
    return _buildSubtitle(dictEntry);
  }

  /// 柯林斯星级 + 考试标签 Wrap
  Widget _buildMetaTags(ThemeData theme, DictEntry entry) {
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (entry.collins > 0)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(5, (i) {
              return Icon(
                Icons.star_rounded,
                size: 12,
                color: i < entry.collins
                    ? Colors.amber.shade600
                    : theme.colorScheme.outlineVariant.withValues(alpha: 0.5),
              );
            }),
          ),
        for (final tag in entry.examTags)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer.withValues(alpha: 0.4),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              tag,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
      ],
    );
  }
}

/// 来源音频固定为整行单行显示，并以右侧箭头提示可跳转。
class _SourceAudioReference extends StatelessWidget {
  final String label;
  final VoidCallback onTap;

  const _SourceAudioReference({
    super.key,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      button: true,
      label: '打开来源材料 $label',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          mouseCursor: SystemMouseCursors.click,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
            child: Row(
              children: [
                Icon(Icons.headphones_outlined, size: 16, color: color),
                const SizedBox(width: AppSpacing.s),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: color),
                  ),
                ),
                // 与来源句的箭头操作区同宽，两个箭头上下对齐。
                SizedBox(
                  width: 42,
                  child: Icon(
                    Icons.chevron_right_rounded,
                    size: 20,
                    color: color,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 已删除来源材料的只读提示，外观与可跳转的来源材料行保持一致。
class _MissingSourceAudioReference extends StatelessWidget {
  const _MissingSourceAudioReference();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.outline.withValues(alpha: 0.7);
    final l10n = AppLocalizations.of(context)!;
    return Semantics(
      label: l10n.favoriteSourceMaterialNotFound,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.s),
        child: Row(
          children: [
            Icon(Icons.headphones_outlined, size: 16, color: color),
            const SizedBox(width: AppSpacing.s),
            Expanded(
              child: Text(
                l10n.favoriteSourceMaterialNotFound,
                style: theme.textTheme.bodySmall?.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ============================================================
// 共用空状态
// ============================================================

Widget _buildEmptyState(BuildContext context, {required bool isSentences}) {
  final l10n = AppLocalizations.of(context)!;
  final theme = Theme.of(context);

  return Center(
    child: Padding(
      padding: const EdgeInsets.all(AppSpacing.xl),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            isSentences
                ? CupertinoIcons.text_bubble_fill
                : CupertinoIcons.book_fill,
            size: 56,
            color: theme.colorScheme.outline.withValues(alpha: 0.5),
          ),
          const SizedBox(height: AppSpacing.m),
          Text(
            isSentences
                ? l10n.favoritesNoSentences
                : l10n.favoritesNoVocabulary,
            style: theme.textTheme.titleMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s),
          Text(
            isSentences
                ? l10n.favoritesNoSentencesHint
                : l10n.favoritesNoVocabularyHint,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.outline,
            ),
          ),
        ],
      ),
    ),
  );
}
