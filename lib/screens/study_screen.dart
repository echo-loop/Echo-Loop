import 'package:flutter/cupertino.dart' show CupertinoIcons;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../analytics/analytics_providers.dart';
import '../analytics/models/event_names.dart';
import '../features/usage/usage_event.dart';
import '../features/remote_config/remote_config_providers.dart';
import '../features/remote_config/study_tab_banner.dart';
import '../features/study_tab_banner/study_tab_banner_dismissals.dart';
import '../features/subscription/providers/subscription_availability.dart';
import '../features/subscription/widgets/feature_gate.dart' show openPaywall;
import '../features/usage/usage_providers.dart';
import '../features/user_sync/widgets/user_sync_entry.dart';
import '../services/runtime_endpoint_router.dart';
import '../database/daos/stage_completion_dao.dart';
import '../database/enums.dart';
import '../l10n/app_localizations.dart';
import '../models/audio_item.dart';
import '../models/learning_progress.dart';
import '../providers/audio_library_provider.dart';
import '../providers/favorite_review_settings_provider.dart';
import '../providers/learning_plan_provider.dart';
import '../providers/learning_progress_provider.dart';
import '../providers/learning_session/bookmark_review_provider.dart';
import '../providers/learning_session/favorite_review_due_count_provider.dart';
import '../providers/learning_session/favorite_vocabulary_review_provider.dart';
import '../providers/learning_settings_provider.dart';
import '../providers/new_user_guide_provider.dart';
import '../providers/study_stats_provider.dart';
import '../providers/study_task_provider.dart';
import '../providers/time_provider.dart';
import '../router/app_router.dart';
import '../theme/app_theme.dart';
import '../theme/list_item_text_styles.dart';
import '../services/app_logger.dart';
import '../services/startup_trace.dart';
import '../widgets/guide_flow.dart';
import '../widgets/learning_progress_bar.dart';
import '../widgets/audio_artwork.dart';
import '../widgets/audio_meta_line.dart';
import '../widgets/audio_list_tile.dart';
import '../widgets/review/favorite_auto_advance_prompt.dart';
import '../widgets/study/favorite_review_task_card.dart';
import '../widgets/study/study_lookup_button.dart';
import '../widgets/study/study_streak_badge.dart';
import '../widgets/study/study_stats_header.dart';

/// 学习 Tab 待复习分组标题图标。
const String _studyReviewIconAsset = 'assets/icon/refresh.svg';

/// 学习页任务卡与推荐卡左侧方形图标的边长。与右侧三行内容（标题、阶段、进度条）等高，与合集列表项图标一致。
const double _kStudyCardIconSize = 56;

/// 学习页卡片进度条右侧百分比文案的宽度，与合集列表项的进度文案保持一致。
const double _kProgressLabelWidth = 44;

/// 学习任务列表页
///
/// 页面结构（从上到下）：
/// 1. AppBar（标题）
/// 2. 统计 Chips + 7天柱状图
/// 3. Ready to Review（收藏句子 → 收藏词汇 → 可开始的音视频复习）
/// 4. Upcoming Reviews（默认折叠）
/// 5. 为你推荐
/// 6. Completed（默认折叠）
class StudyScreen extends ConsumerStatefulWidget {
  const StudyScreen({super.key});

  @override
  ConsumerState<StudyScreen> createState() => _StudyScreenState();
}

class _StudyScreenState extends ConsumerState<StudyScreen> {
  /// 引导 step 的 key 需在整个页面生命周期内保持稳定，故放在 State 中持有。
  final GlobalKey _keyStatsHeader = GlobalKey();
  final GlobalKey _keyStreakChip = GlobalKey();

  @override
  void initState() {
    super.initState();
    activeStartupTrace?.mark('study_tab_mounted');
    AppLogger.log('StartupLoad', 'study_screen_mounted');
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        activeStartupTrace?.mark('study_tab_first_frame_rendered');
        AppLogger.log('StartupLoad', 'study_screen_first_frame_rendered');
      }
    });
  }

  /// 打开学习日历并记录曝光，由 streak badge 与本周学习时长卡片共用。
  void _openActivityCalendar() {
    final streak = ref.read(studyStatsProvider).value?.streak ?? 0;
    ref.read(analyticsServiceProvider).track(Events.activityCalendarViewed, {
      EventParams.streak: streak,
    });
    context.push(AppRoutes.activityCalendar);
  }

  /// 建立复习会话后打开收藏复习页；返回后的数量刷新由 MainShell 统一负责。
  Future<void> _openFavoriteReview({
    required String taskType,
    required Future<void> Function() initialize,
    required String route,
  }) async {
    ref
        .read(usageTrackerProvider)
        .record(
          UsageEvent.studyTaskTapped,
          analyticsParams: {EventParams.taskType: taskType},
        );
    await maybePromptFavoriteAutoAdvance(context: context, ref: ref);
    if (!mounted) return;
    await initialize();
    if (!mounted) return;
    await context.push<void>(route);
  }

  /// 首次加载尚无结果；失败不算加载中，避免骨架屏一直不消失。
  bool _isFirstLoading(AsyncValue<int> value) =>
      !value.hasValue && !value.hasError;

  void _logDueCountFailure(String label, AsyncValue<int> value) {
    value.whenOrNull(
      error: (error, stackTrace) => AppLogger.log(
        'StudyFavoriteReview',
        '$label到期数量加载失败: $error\n$stackTrace',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final audioLibraryState = ref.watch(audioLibraryProvider);
    final progressState = ref.watch(learningProgressProvider);
    final tasks = ref.watch(studyTaskProvider);
    final completedAudios = ref.watch(completedAudioProvider);
    final now = ref.watch(nowProvider)();
    final statsAsync = ref.watch(studyStatsProvider);
    final recommendationAsync = ref.watch(studyRecommendationProvider);
    final showRecommendation = ref.watch(
      learningSettingsProvider.select((s) => s.showStudyRecommendation),
    );
    final recommendation = showRecommendation
        ? recommendationAsync.value
        : null;
    ref.listen(studyRecommendationProvider, (previous, next) {
      next.whenOrNull(
        error: (error, stackTrace) => AppLogger.log(
          'StudyRecommendation',
          'load failed: $error\n$stackTrace',
        ),
      );
    });
    final sentenceDueAsync = ref.watch(favoriteSentenceDueCountProvider);
    final vocabularyDueAsync = ref.watch(favoriteVocabularyDueCountProvider);
    ref.listen(
      favoriteSentenceDueCountProvider,
      (_, next) => _logDueCountFailure('收藏句子', next),
    );
    ref.listen(
      favoriteVocabularyDueCountProvider,
      (_, next) => _logDueCountFailure('收藏词汇', next),
    );
    // 到期数量与收藏页复习按钮同源；刷新期间沿用旧值，避免卡片闪烁。
    final sentenceDueCount = sentenceDueAsync.value ?? 0;
    final vocabularyDueCount = vocabularyDueAsync.value ?? 0;
    final minDueCount = ref.watch(
      favoriteReviewSettingsProvider.select((s) => s.studyPageMinDueCount),
    );
    final isLoadingFavoriteDue =
        _isFirstLoading(sentenceDueAsync) ||
        _isFirstLoading(vocabularyDueAsync);
    final isBootstrappingStudy =
        audioLibraryState.isLoading ||
        progressState.isLoading ||
        isLoadingFavoriteDue;

    final recentCompletionsAsync = ref.watch(recentCompletionsProvider);
    final hasRecentCompletions =
        recentCompletionsAsync.value?.isNotEmpty ?? false;

    final readyReviews = tasks
        .where((t) => t.type == StudyTaskType.reviewReady)
        .toList();
    final upcomingReviews = tasks
        .where((t) => t.type == StudyTaskType.reviewUpcoming)
        .toList();
    final brightness = Theme.of(context).brightness;
    final readyCards = <Widget>[
      if (sentenceDueCount >= minDueCount)
        FavoriteReviewTaskCard(
          key: const ValueKey('study-favorite-sentence-review'),
          icon: CupertinoIcons.text_bubble_fill,
          accentColor: AppTheme.savedTextMarkColor(brightness),
          title: l10n.studyFavoriteSentences,
          dueCount: sentenceDueCount,
          dueCountSemanticsLabel: l10n.bookmarkReviewDueCount(sentenceDueCount),
          onOpen: () => _openFavoriteReview(
            taskType: 'favorite_sentence_review',
            initialize: ref.read(bookmarkReviewProvider.notifier).initialize,
            route: AppRoutes.bookmarkReview,
          ),
        ),
      if (vocabularyDueCount >= minDueCount)
        FavoriteReviewTaskCard(
          key: const ValueKey('study-favorite-vocabulary-review'),
          icon: CupertinoIcons.book_fill,
          accentColor: AppTheme.savedVocabularyColor(brightness),
          title: l10n.studyFavoriteVocabulary,
          dueCount: vocabularyDueCount,
          dueCountSemanticsLabel: l10n.favoriteVocabularyReviewDueCount(
            vocabularyDueCount,
          ),
          onOpen: () => _openFavoriteReview(
            taskType: 'favorite_vocabulary_review',
            initialize: ref
                .read(favoriteVocabularyReviewProvider.notifier)
                .initialize,
            route: AppRoutes.favoriteVocabularyReview,
          ),
        ),
      for (final task in readyReviews)
        _TaskCard(task: task, l10n: l10n, now: now),
    ];
    final hasVisibleStudyTasks =
        readyCards.isNotEmpty || upcomingReviews.isNotEmpty;
    final hasAnyContent =
        hasVisibleStudyTasks ||
        recommendation != null ||
        hasRecentCompletions ||
        completedAudios.isNotEmpty;
    final shouldShowAllDone =
        !hasVisibleStudyTasks &&
        recommendation == null &&
        !hasRecentCompletions &&
        !recommendationAsync.isLoading &&
        !isLoadingFavoriteDue &&
        completedAudios.isNotEmpty;

    // AppBar streak chip（始终显示，可点击进入活动日历）
    final streak = statsAsync.value?.streak ?? 0;
    final streakChip = Padding(
      padding: const EdgeInsets.only(right: AppSpacing.m),
      child: StudyStreakBadge(streak: streak, onTap: _openActivityCalendar),
    );

    // ----- 新手引导 flow 声明 -----
    final stepStatsHeader = GuideStep(
      key: _keyStatsHeader,
      title: l10n.guideStudyStatsHeaderTitle,
      description: l10n.guideStudyStatsHeaderDescription,
    );
    final stepStreakChip = GuideStep(
      key: _keyStreakChip,
      description: l10n.guideStudyStreakDescription,
    );
    // 门槛：用户本周已经累计过学习时长才触发引导。
    final hasStudyTime = (statsAsync.value?.weekTotalSeconds ?? 0) > 0;
    final flows = <GuideFlow>[
      GuideFlow(
        flowId: GuideFlowIds.studyStatsStreak,
        shouldRun: hasStudyTime,
        steps: [stepStatsHeader, stepStreakChip],
      ),
    ];

    return GuideFlowSequenceHost(
      flows: flows,
      child: Scaffold(
        appBar: AppBar(
          title: UserSyncShortcutTitle(title: l10n.studyTasks),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: AppSpacing.s),
              child: StudyLookupButton(
                onTap: () => context.push(AppRoutes.dictionaryLookup),
              ),
            ),
            GuideTarget(step: stepStreakChip, child: streakChip),
          ],
        ),
        // 任务或推荐尚未加载且当前无内容时显示骨架，避免冷启动闪空态。
        body:
            ((isBootstrappingStudy || recommendationAsync.isLoading) &&
                !hasAnyContent)
            ? const _StudyLoadingSkeleton()
            : !hasAnyContent
            ? const _EmptyState(type: _EmptyStateType.noTasks)
            : shouldShowAllDone
            ? _buildAllDoneContent(
                context,
                l10n,
                completedAudios,
                stepStatsHeader,
              )
            : ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.m,
                  vertical: AppSpacing.s,
                ),
                children: [
                  // 加入学习社群邀请（置顶，保持单行紧凑高度，颜色对齐发现入口）
                  const _StudyTabBannerSlot(),

                  // 统计 Chips + 柱状图
                  GuideTarget(
                    step: stepStatsHeader,
                    child: StudyStatsHeader(
                      onOpenCalendar: _openActivityCalendar,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.l),

                  // 可立即复习任务优先显示。
                  if (readyCards.isNotEmpty) ...[
                    _TaskSection(
                      title: l10n.readyToReview(readyCards.length),
                      iconAsset: _studyReviewIconAsset,
                      cards: readyCards,
                    ),
                    const SizedBox(height: AppSpacing.m),
                  ],

                  if (recommendation != null) ...[
                    _RecommendedMaterialCard(
                      material: recommendation,
                      l10n: l10n,
                    ),
                    const SizedBox(height: AppSpacing.m),
                  ],

                  // 待解锁任务放在推荐卡之后，避免抢占当前可继续学习的入口。
                  if (upcomingReviews.isNotEmpty) ...[
                    _CollapsibleSection(
                      title: l10n.upcomingReviews(upcomingReviews.length),
                      initiallyExpanded: false,
                      expansionStorageKey: 'study-upcoming-reviews',
                      children: upcomingReviews
                          .map(
                            (t) => _TaskCard(
                              task: t,
                              l10n: l10n,
                              now: now,
                              isBadgeInSubtitle: true,
                            ),
                          )
                          .toList(),
                    ),
                    const SizedBox(height: AppSpacing.m),
                  ],

                  // 最近完成（过去24小时，默认折叠）
                  ...recentCompletionsAsync.whenOrNull(
                        data: (completions) => completions.isNotEmpty
                            ? [
                                _RecentCompletionsSection(
                                  completions: completions,
                                  l10n: l10n,
                                  now: now,
                                ),
                                const SizedBox(height: AppSpacing.m),
                              ]
                            : null,
                      ) ??
                      [],

                  // Completed (默认折叠) — 放在最下面
                  if (completedAudios.isNotEmpty) ...[
                    _CompletedSection(completedAudios: completedAudios),
                    const SizedBox(height: AppSpacing.m),
                  ],
                ],
              ),
      ),
    );
  }

  /// 全部完成时的内容
  Widget _buildAllDoneContent(
    BuildContext context,
    AppLocalizations l10n,
    List<AudioItem> completedAudios,
    GuideStep stepStatsHeader,
  ) {
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.s,
      ),
      children: [
        const _StudyTabBannerSlot(),
        GuideTarget(
          step: stepStatsHeader,
          child: StudyStatsHeader(onOpenCalendar: _openActivityCalendar),
        ),
        const SizedBox(height: AppSpacing.xl),
        const _EmptyState(type: _EmptyStateType.allDone),
        if (completedAudios.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.m),
          _CompletedSection(completedAudios: completedAudios),
        ],
      ],
    );
  }
}

// ============================================================
// Task Sections
// ============================================================

/// 任务区段（固定 SVG 图标 + 标题 + 卡片列表）
class _TaskSection extends StatelessWidget {
  final String title;
  final String iconAsset;
  final List<Widget> cards;

  const _TaskSection({
    required this.title,
    required this.iconAsset,
    required this.cards,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // 区段标题
        Row(
          children: [
            // 图标 SVG 未声明填充色，需跟随主题前景色着色，否则深色主题下会变成黑色不可见。
            SvgPicture.asset(
              iconAsset,
              width: 20,
              height: 20,
              colorFilter: ColorFilter.mode(
                theme.colorScheme.onSurface,
                BlendMode.srcIn,
              ),
            ),
            const SizedBox(width: 6),
            Text(
              title,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s),
        for (final card in cards)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.s),
            child: card,
          ),
      ],
    );
  }
}

/// 任务和推荐材料共用的卡片布局，统一标题、阶段信息和进度展示。
/// 整张卡片即操作入口，不再单独放置「继续 / 开始」按钮。
class _StudyMaterialCard extends StatelessWidget {
  final String title;
  final Widget leading;
  final Widget subtitle;

  /// 状态角标（如逾期、可学习时间），为 null 时不展示。
  final Widget? statusBadge;

  /// 角标是否放在副标题行末尾（而非标题行右侧），避免挤占音频名称。
  final bool isBadgeInSubtitle;
  final LearningProgress? progress;
  final double progressPercent;
  final VoidCallback? onTap;

  const _StudyMaterialCard({
    required this.title,
    required this.leading,
    required this.subtitle,
    required this.progress,
    required this.progressPercent,
    required this.onTap,
    this.statusBadge,
    this.isBadgeInSubtitle = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 卡片不自带外边距，纵向间距由调用方布局决定（折叠区末尾不留空白）。
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: audioTitleStyle(theme),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        if (!isBadgeInSubtitle && statusBadge != null) ...[
                          const SizedBox(width: AppSpacing.s),
                          statusBadge!,
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    if (isBadgeInSubtitle && statusBadge != null)
                      Row(
                        children: [
                          Expanded(child: subtitle),
                          const SizedBox(width: AppSpacing.s),
                          statusBadge!,
                        ],
                      )
                    else
                      subtitle,
                    if (progressPercent > 0) ...[
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: LearningProgressTrack(
                              value: progressPercent,
                              color: learningProgressColor(theme, progress),
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: _kProgressLabelWidth,
                            child: Text(
                              '${(progressPercent * 100).round()}%',
                              textAlign: TextAlign.end,
                              maxLines: 1,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 学习页单条推荐材料卡片。
class _RecommendedMaterialCard extends ConsumerWidget {
  final AudioItem material;
  final AppLocalizations l10n;

  const _RecommendedMaterialCard({required this.material, required this.l10n});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final progressState = ref.watch(learningProgressProvider);
    final progress = progressState.progressMap[material.id];
    final stage = progress?.currentStage ?? LearningStage.firstLearn;
    final subStage = progress?.currentSubStage ?? SubStageType.blindListen;
    final completedKeys = progressState.completionsFor(material.id);
    final plan = ref.watch(learningPlanForAudioProvider(material.id));
    final progressPercent =
        progress?.progressPercent(plan, completedKeys) ?? 0.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(
              Icons.auto_awesome_rounded,
              size: 20,
              color: AppTheme.studyRecommendationAccentColor(theme.brightness),
            ),
            const SizedBox(width: 6),
            Text(
              l10n.recommendedForYou,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            IconButton(
              icon: Icon(
                Icons.close_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant.withValues(
                  alpha: 0.4,
                ),
              ),
              tooltip: l10n.hideRecommendationTooltip,
              // 固定 32×32 方形约束，高亮区域保持圆形；不用 VisualDensity.compact
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              onPressed: () => _confirmHide(context, ref),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.s),
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.s),
          child: _StudyMaterialCard(
            title: material.name,
            leading: AudioItemArtwork(
              audioId: material.id,
              size: _kStudyCardIconSize,
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AudioMetaLine(audio: material, showTranscriptBadge: false),
                const SizedBox(height: 3),
                Text(
                  _stageSubStageLabel(l10n, stage, subStage),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            progress: progress,
            progressPercent: progressPercent,
            onTap: () => context.push(AppRoutes.audioLearningPlan(material.id)),
          ),
        ),
      ],
    );
  }

  /// 弹出确认框，确认后永久隐藏推荐卡（可在设置 › 学习 › 显示设置中重新开启）。
  Future<void> _confirmHide(BuildContext context, WidgetRef ref) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.hideRecommendationTitle),
        content: Text(l10n.hideRecommendationMessage),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.confirm),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    await ref
        .read(learningSettingsProvider.notifier)
        .setShowStudyRecommendation(false);
  }
}

/// 展开后的内容区：灰色底衬托出条目卡片，条目保持自身背景色。
/// 左右不留内边距，条目卡片占满整行宽度；条目之间与顶部用 AppSpacing.s 分隔，末尾不留空白。
/// 条目外侧不应再自带左右或底部间距（如 AudioListTile 需传 outerPadding: zero）。
Widget _buildExpandedArea(BuildContext context, List<Widget> items) {
  final theme = Theme.of(context);
  return ColoredBox(
    color: theme.colorScheme.surfaceContainerLowest,
    child: Padding(
      padding: const EdgeInsets.only(top: AppSpacing.s),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < items.length; index++) ...[
            if (index > 0) const SizedBox(height: AppSpacing.s),
            items[index],
          ],
        ],
      ),
    ),
  );
}

/// 可折叠区段的卡片外壳：展开后在浅色主题下补细边框。
///
/// 浅色下白色区段落在白底上边界不明显，仅展开时加边框；折叠态沿用卡片主题。
///
/// 展开状态会在页面路由内记住：列表滚动或数据刷新导致条目 State 被重建时，
/// 不应把用户已展开的区段重置回 initiallyExpanded。冷启动后仍按 initiallyExpanded 折叠。
class _ExpansionCard extends StatefulWidget {
  final Widget title;
  final Widget? subtitle;
  final bool initiallyExpanded;
  final EdgeInsetsGeometry childrenPadding;
  final List<Widget> children;

  /// 同一页面内唯一的展开状态存储键。
  final String expansionStorageKey;

  const _ExpansionCard({
    required this.title,
    required this.subtitle,
    required this.initiallyExpanded,
    required this.childrenPadding,
    required this.children,
    required this.expansionStorageKey,
  });

  @override
  State<_ExpansionCard> createState() => _ExpansionCardState();
}

class _ExpansionCardState extends State<_ExpansionCard> {
  late bool _isExpanded;

  @override
  void initState() {
    super.initState();
    _isExpanded = _readStoredExpansion() ?? widget.initiallyExpanded;
  }

  /// 展开状态存入路由级 PageStorage（路由存活期间有效），不会跨冷启动保留。
  bool? _readStoredExpansion() {
    final stored = PageStorage.maybeOf(context)
        ?.readState(context, identifier: widget.expansionStorageKey);
    return stored is bool ? stored : null;
  }

  void _handleExpansionChanged(bool expanded) {
    setState(() => _isExpanded = expanded);
    PageStorage.maybeOf(context)
        ?.writeState(context, expanded, identifier: widget.expansionStorageKey);
  }

  @override
  Widget build(BuildContext context) {
    final showsExpandedBorder =
        _isExpanded && Theme.of(context).brightness == Brightness.light;
    return Card(
      clipBehavior: Clip.antiAlias,
      shape: showsExpandedBorder
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(
                color: AppTheme.lightCardBorderColor,
                width: 1,
              ),
            )
          : null,
      child: ExpansionTile(
        title: widget.title,
        subtitle: widget.subtitle,
        initiallyExpanded: _isExpanded,
        onExpansionChanged: _handleExpansionChanged,
        shape: const Border(),
        collapsedShape: const Border(),
        childrenPadding: widget.childrenPadding,
        children: widget.children,
      ),
    );
  }
}

/// 可折叠区段（单行标题 + 展开后的灰色内容区）
class _CollapsibleSection extends StatelessWidget {
  final String title;
  final bool initiallyExpanded;
  final List<Widget> children;
  final String expansionStorageKey;

  const _CollapsibleSection({
    required this.title,
    required this.initiallyExpanded,
    required this.children,
    required this.expansionStorageKey,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _ExpansionCard(
      title: Text(title, style: theme.textTheme.titleSmall),
      subtitle: null,
      initiallyExpanded: initiallyExpanded,
      expansionStorageKey: expansionStorageKey,
      // 内边距由 _buildExpandedArea 提供，便于灰色底铺满整行宽度。
      childrenPadding: EdgeInsets.zero,
      children: [_buildExpandedArea(context, children)],
    );
  }
}

// ============================================================
// Enhanced Task Card
// ============================================================

/// 增强版任务卡片
///
/// 左侧色条指示任务类型，显示子阶段、进度条、细化按钮文案、逾期视觉强调。
class _TaskCard extends ConsumerWidget {
  final StudyTask task;
  final AppLocalizations l10n;
  final DateTime now;

  /// 待解锁区段的角标（解锁倒计时）放在副标题行末尾。
  final bool isBadgeInSubtitle;

  const _TaskCard({
    required this.task,
    required this.l10n,
    required this.now,
    this.isBadgeInSubtitle = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final stageLabel = _stageSubStageLabel(l10n, task.stage, task.subStage);
    final statusText = _statusText(context, l10n, task, now);
    final showsStatusBadge =
        statusText.isNotEmpty && statusText != l10n.learningInProgress;
    final isOverdue = task.isOverdue;

    // 获取进度数据
    final progressState = ref.watch(learningProgressProvider);
    final progress = progressState.progressMap[task.audioId];
    final plan = ref.watch(learningPlanForAudioProvider(task.audioId));
    final completedKeys = progressState.completionsFor(task.audioId);
    final progressPercent =
        progress?.progressPercent(plan, completedKeys) ?? 0.0;

    return _StudyMaterialCard(
      title: task.audioName,
      leading: AudioItemArtwork(
        audioId: task.audioId,
        size: _kStudyCardIconSize,
      ),
      subtitle: Text(
        stageLabel,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      // 学习中由进度条右侧的百分比表达，不再显示徽章。
      statusBadge: showsStatusBadge
          ? _StatusBadge(text: statusText, isOverdue: isOverdue)
          : null,
      isBadgeInSubtitle: isBadgeInSubtitle,
      progress: progress,
      progressPercent: progressPercent,
      onTap: () async {
        ref
            .read(usageTrackerProvider)
            .record(
              UsageEvent.studyTaskTapped,
              analyticsParams: {
                EventParams.audioId: task.audioId,
                EventParams.audioName: task.audioName,
                EventParams.taskType: task.type.name.toLowerCase(),
                EventParams.stage: task.stage.name,
                EventParams.subStage: task.subStage.name,
                EventParams.isOverdue: task.isOverdue ? 1 : 0,
              },
            );
        if (!context.mounted) return;
        context.push(AppRoutes.audioLearningPlan(task.audioId));
      },
    );
  }
}

/// 从 LearningProgressState 获取任务进度百分比的闭包
// ============================================================
// Completed Section
// ============================================================

/// 已完成音频折叠区
class _CompletedSection extends StatelessWidget {
  final List<AudioItem> completedAudios;

  const _CompletedSection({required this.completedAudios});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    return _ExpansionCard(
      title: Text(
        l10n.completedSection(completedAudios.length),
        style: theme.textTheme.titleSmall,
      ),
      subtitle: null,
      initiallyExpanded: false,
      expansionStorageKey: 'study-completed-section',
      // 内边距由 _buildExpandedArea 提供，与其他折叠区保持一致的灰色底与间距。
      childrenPadding: EdgeInsets.zero,
      // 复用合集详情页的列表项，只读展示，不需要菜单按钮。
      // 列表项外侧间距由本区段统一提供，故传 zero 让条目占满宽度。
      children: [
        _buildExpandedArea(
          context,
          completedAudios
              .map(
                (audio) => AudioListTile(
                  audioItem: audio,
                  showMenu: false,
                  showTranscriptBadge: false,
                  titleMaxLines: 1,
                  outerPadding: EdgeInsets.zero,
                ),
              )
              .toList(),
        ),
      ],
    );
  }
}

// ============================================================
// Recent Completions Section
// ============================================================

/// 最近完成折叠区（过去 24 小时的子步骤完成记录）
class _RecentCompletionsSection extends StatelessWidget {
  final List<RecentCompletion> completions;
  final AppLocalizations l10n;
  final DateTime now;

  const _RecentCompletionsSection({
    required this.completions,
    required this.l10n,
    required this.now,
  });

  @override
  Widget build(BuildContext context) {
    return _CollapsibleSection(
      title: l10n.recentCompletions(completions.length),
      initiallyExpanded: false,
      expansionStorageKey: 'study-recent-completions',
      children: completions
          .map(
            (c) => _RecentCompletionTile(completion: c, l10n: l10n, now: now),
          )
          .toList(),
    );
  }
}

/// 单条最近完成记录卡片
class _RecentCompletionTile extends ConsumerWidget {
  final RecentCompletion completion;
  final AppLocalizations l10n;
  final DateTime now;

  const _RecentCompletionTile({
    required this.completion,
    required this.l10n,
    required this.now,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final stage = LearningStage.fromKey(completion.stage);
    final subStage = SubStageType.fromKey(completion.subStage);
    final stageLabel = _stageSubStageLabel(l10n, stage, subStage);
    final timeAgo = _timeAgo(l10n, now, completion.completedAt);

    // 与任务卡一致：展示进度条与百分比
    final progressState = ref.watch(learningProgressProvider);
    final progress = progressState.progressMap[completion.audioId];
    final plan = ref.watch(learningPlanForAudioProvider(completion.audioId));
    final completedKeys = progressState.completionsFor(completion.audioId);
    final progressPercent =
        progress?.progressPercent(plan, completedKeys) ?? 0.0;

    return _StudyMaterialCard(
      title: completion.audioName,
      leading: SizedBox(
        key: const ValueKey('recent_completion_media_icon'),
        width: _kStudyCardIconSize,
        height: _kStudyCardIconSize,
        child: AudioItemArtwork(
          audioId: completion.audioId,
          size: _kStudyCardIconSize,
        ),
      ),
      subtitle: Text(
        stageLabel,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      // 完成时间放在第二行末尾，避免挤占标题行的音频名称。
      statusBadge: _StatusBadge(text: timeAgo, isOverdue: false),
      isBadgeInSubtitle: true,
      progress: progress,
      progressPercent: progressPercent,
      onTap: () {
        context.push(AppRoutes.audioLearningPlan(completion.audioId));
      },
    );
  }
}

/// 相对时间文案（刚刚 / X分钟前 / X小时前）
String _timeAgo(AppLocalizations l10n, DateTime now, DateTime completedAt) {
  final diff = now.difference(completedAt);
  if (diff.inMinutes < 1) return l10n.timeAgoJustNow;
  if (diff.inHours < 1) return l10n.timeAgoMinutes(diff.inMinutes);
  return l10n.timeAgoHours(diff.inHours);
}

// ============================================================
// Community Invite Card
// ============================================================

/// 学习页横幅根据当前配置和本机关闭记录显示。
class _StudyTabBannerSlot extends ConsumerWidget {
  const _StudyTabBannerSlot();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banners = ref.watch(
      remoteConfigProvider.select((config) => config.studyTabBanners),
    );
    final canSubscribe = ref.watch(subscriptionAvailabilityProvider);
    for (final banner in banners) {
      // 不支持订阅的平台打不开订阅页，跳过订阅类横幅。
      if (banner.action == StudyTabBannerAction.openPaywall && !canSubscribe) {
        continue;
      }
      final dismissal = studyTabBannerDismissalsProvider(banner.id);
      if (banner.forceShow || !ref.watch(dismissal)) {
        return _buildBanner(context, ref, banner);
      }
    }
    return const SizedBox.shrink();
  }

  Widget _buildBanner(
    BuildContext context,
    WidgetRef ref,
    StudyTabBanner banner,
  ) {
    final id = banner.id;
    final l10n = AppLocalizations.of(context)!;
    final translation = banner.translationFor(
      Localizations.localeOf(context),
      View.of(context).platformDispatcher.locale,
    );
    final path = translation.path;

    return Padding(
      padding: const EdgeInsets.only(bottom: AppSpacing.s),
      child: _StudyTabBannerCard(
        title: translation.title,
        subtitle: translation.subtitle,
        onOpen: () async {
          if (banner.action == StudyTabBannerAction.openPaywall) {
            await openPaywall(context, ref);
            return;
          }
          if (path == null || !isValidStudyTabBannerPath(path)) return;
          final uri = runtimeEndpointRouter.apiUri(path);
          if (uri.origin !=
              Uri.parse(runtimeEndpointRouter.apiBaseUrl).origin) {
            return;
          }
          if (id == StudyTabBanner.joinCommunityId) {
            ref
                .read(analyticsServiceProvider)
                .track(Events.communityInviteTapped);
          }
          await launchUrl(uri);
        },
        onClose: banner.forceShow
            ? null
            : () async {
                try {
                  await ref
                      .read(studyTabBannerDismissalsProvider(id).notifier)
                      .dismiss();
                } on Exception catch (error) {
                  if (context.mounted) _showSaveFailure(context, l10n, error);
                } on StateError catch (error) {
                  if (context.mounted) _showSaveFailure(context, l10n, error);
                }
              },
      ),
    );
  }

  void _showSaveFailure(
    BuildContext context,
    AppLocalizations l10n,
    Object error,
  ) {
    AppLogger.log('StudyTabBanner', '保存横幅关闭记录失败：${error.runtimeType}');
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(l10n.collectionSaveFailed)));
  }
}

class _StudyTabBannerCard extends StatelessWidget {
  const _StudyTabBannerCard({
    required this.title,
    required this.subtitle,
    required this.onOpen,
    required this.onClose,
  });

  final String title;
  final String? subtitle;
  final VoidCallback onOpen;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = _StudyTabBannerPalette.resolve(theme.brightness);
    const radius = BorderRadius.all(Radius.circular(12));

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: palette.border),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.backgroundStart, palette.backgroundEnd],
        ),
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Material(
          color: Colors.transparent,
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  splashColor: palette.inkSplash,
                  highlightColor: palette.inkHighlight,
                  onTap: onOpen,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: LayoutBuilder(
                      builder: (context, constraints) => Row(
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: subtitle == null
                                  ? constraints.maxWidth
                                  : ((constraints.maxWidth - 8) / 2).clamp(
                                      0.0,
                                      double.infinity,
                                    ),
                            ),
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: palette.title,
                              ),
                            ),
                          ),
                          if (subtitle case final text?) ...[
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                text,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: palette.subtitle,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (onClose != null)
                IconButton(
                  key: const ValueKey('closeStudyTabBanner'),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: onClose,
                  style: IconButton.styleFrom(
                    fixedSize: const Size.square(32),
                    minimumSize: const Size.square(32),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  icon: Icon(
                    Icons.close_rounded,
                    size: 16,
                    color: palette.closeIcon,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StudyTabBannerPalette {
  final Color backgroundStart;
  final Color backgroundEnd;
  final Color border;
  final Color title;
  final Color subtitle;
  final Color closeIcon;
  final Color inkSplash;
  final Color inkHighlight;

  const _StudyTabBannerPalette({
    required this.backgroundStart,
    required this.backgroundEnd,
    required this.border,
    required this.title,
    required this.subtitle,
    required this.closeIcon,
    required this.inkSplash,
    required this.inkHighlight,
  });

  static _StudyTabBannerPalette resolve(Brightness brightness) {
    if (brightness == Brightness.dark) {
      return _StudyTabBannerPalette(
        backgroundStart: const Color(0xFF102A36),
        backgroundEnd: const Color(0xFF172D46),
        border: const Color(0x4072C7D6),
        title: const Color(0xFFE7F4F8),
        subtitle: const Color(0xFFB8CBD4),
        closeIcon: const Color(0x8079D6E6),
        inkSplash: const Color(0x3379D6E6),
        inkHighlight: const Color(0x1A79D6E6),
      );
    }

    return _StudyTabBannerPalette(
      backgroundStart: const Color(0xFFEAF8FA),
      backgroundEnd: const Color(0xFFDDEFFA),
      border: const Color(0xFFC6E3EB),
      title: const Color(0xFF17384A),
      subtitle: const Color(0xFF587080),
      closeIcon: const Color(0x803B7F94),
      inkSplash: const Color(0x26256B86),
      inkHighlight: const Color(0x14256B86),
    );
  }
}

// ============================================================
// Empty States
// ============================================================

enum _EmptyStateType { noTasks, allDone }

/// 空状态组件
class _EmptyState extends StatelessWidget {
  final _EmptyStateType type;

  const _EmptyState({required this.type});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isNoTasks = type == _EmptyStateType.noTasks;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpacing.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 图标容器
            Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: (isNoTasks ? theme.colorScheme.primary : Colors.amber)
                    .withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(24),
              ),
              child: Icon(
                isNoTasks
                    ? Icons.library_music_outlined
                    : Icons.celebration_outlined,
                size: 40,
                color: isNoTasks
                    ? theme.colorScheme.primary
                    : Colors.amber.shade700,
              ),
            ),
            const SizedBox(height: AppSpacing.m),
            Text(
              isNoTasks ? l10n.noStudyTasks : l10n.allDoneTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: AppSpacing.s),
            Text(
              isNoTasks ? l10n.noStudyTasksHint : l10n.allDoneHint,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            if (isNoTasks) ...[
              const SizedBox(height: AppSpacing.l),
              FilledButton.tonal(
                onPressed: () {
                  final shell = StatefulNavigationShell.of(context);
                  shell.goBranch(0);
                },
                child: Text(l10n.goToLibrary),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 学习页冷启动骨架屏。
///
/// 与正式页面结构保持近似，只表达"学习数据正在加载"，避免误闪"暂无任务"空态。
class _StudyLoadingSkeleton extends StatelessWidget {
  const _StudyLoadingSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.m,
        vertical: AppSpacing.s,
      ),
      children: const [
        _SkeletonBlock(height: 72, radius: 24),
        SizedBox(height: AppSpacing.s),
        _SkeletonBlock(height: 164, radius: 28),
        SizedBox(height: AppSpacing.l),
        _SkeletonRow(widthFactors: [0.18, 0.28]),
        SizedBox(height: AppSpacing.m),
        _SkeletonTaskCard(),
        SizedBox(height: AppSpacing.m),
        _SkeletonTaskCard(),
      ],
    );
  }
}

class _SkeletonTaskCard extends StatelessWidget {
  const _SkeletonTaskCard();

  @override
  Widget build(BuildContext context) {
    return const _SkeletonBlock(height: 156, radius: 28);
  }
}

class _SkeletonRow extends StatelessWidget {
  final List<double> widthFactors;

  const _SkeletonRow({required this.widthFactors});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return Row(
          children: [
            for (var i = 0; i < widthFactors.length; i++) ...[
              _SkeletonBlock(
                width: constraints.maxWidth * widthFactors[i],
                height: 18,
                radius: 999,
              ),
              if (i != widthFactors.length - 1)
                const SizedBox(width: AppSpacing.s),
            ],
          ],
        );
      },
    );
  }
}

class _SkeletonBlock extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;

  const _SkeletonBlock({
    this.width,
    required this.height,
    required this.radius,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.7),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}

// ============================================================
// Helper functions
// ============================================================

/// 生成阶段+子阶段的组合标签
String _stageSubStageLabel(
  AppLocalizations l10n,
  LearningStage stage,
  SubStageType subStage,
) {
  final subStageName = _subStageName(l10n, subStage);
  if (stage == LearningStage.firstLearn) {
    return l10n.subStageLabelFirstLearn(subStageName);
  }
  final stageName = _stageName(l10n, stage);
  return l10n.subStageLabelReview(stageName, subStageName);
}

/// 子步骤本地化名称
String _subStageName(AppLocalizations l10n, SubStageType subStage) {
  return switch (subStage) {
    SubStageType.blindListen => l10n.stepBlindListening,
    SubStageType.intensiveListen => l10n.stepIntensiveListening,
    SubStageType.listenAndRepeat => l10n.stepShadowing,
    SubStageType.retell => l10n.stepRetelling,
    SubStageType.reviewDifficultPractice => l10n.reviewDifficultPracticeTitle,
    SubStageType.reviewRetellParagraph => l10n.stepRetelling,
    SubStageType.reviewRetellSummary => l10n.stepRetelling,
  };
}

/// 阶段本地化名称
String _stageName(AppLocalizations l10n, LearningStage stage) {
  return switch (stage) {
    LearningStage.firstLearn => l10n.firstStudy,
    LearningStage.review0 => l10n.reviewRound0,
    LearningStage.review1 => l10n.reviewRound1,
    LearningStage.review2 => l10n.reviewRound2,
    LearningStage.review4 => l10n.reviewRound4,
    LearningStage.review7 => l10n.reviewRound7,
    LearningStage.review14 => l10n.reviewRound14,
    LearningStage.review28 => l10n.reviewRound28,
    LearningStage.completed => l10n.learningCompleted,
  };
}

/// 状态标签（学习中 / 逾期 / 倒计时等）
///
/// "学习中"始终使用中性色，逾期使用 error 色，其余使用 surface 色。
class _StatusBadge extends StatelessWidget {
  final String text;
  final bool isOverdue;

  const _StatusBadge({required this.text, required this.isOverdue});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final useErrorStyle = isOverdue;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: useErrorStyle
            ? theme.colorScheme.error.withValues(alpha: 0.1)
            : theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        text,
        style: theme.textTheme.labelSmall?.copyWith(
          fontSize: 10,
          color: useErrorStyle
              ? theme.colorScheme.error
              : theme.colorScheme.onSurfaceVariant,
          fontWeight: useErrorStyle ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
    );
  }
}

/// 状态文案（逾期、距离可复习时间等）
///
/// 本轮已有真实完成记录（[StudyTask.hasRoundProgress]）→ "学习中"
/// 逾期分级：无时长/>7天→"待复习"，≤7天→"待复习 · X天前到期"，<1天→"待复习 · X小时前到期"
String _statusText(
  BuildContext context,
  AppLocalizations l10n,
  StudyTask task,
  DateTime now,
) {
  // 本轮已有真实完成记录 → 显示"学习中"（基于 stage_completions 历史，
  // 而非 subStage 位置推导——待解锁任务本轮未解锁、无完成记录，永不命中）
  if (task.hasRoundProgress) {
    return l10n.learningInProgress;
  }
  if (task.isOverdue) {
    final overdue = task.overdueDuration;
    if (overdue == null || overdue.inDays > 7) return l10n.reviewDue;
    if (overdue.inDays > 0) return l10n.overdueDays(overdue.inDays);
    final hours = overdue.inHours.clamp(1, 999);
    return l10n.overdueHours(hours);
  }
  if (task.type == StudyTaskType.reviewUpcoming) {
    final nextAt = task.nextReviewAt;
    if (nextAt == null) return '';
    final diff = nextAt.difference(now);
    if (diff.inDays > 0) return l10n.availableInDays(diff.inDays);
    final hours = diff.inHours.clamp(1, 999);
    return l10n.availableInHours(hours);
  }
  return '';
}
