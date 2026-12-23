/// 收藏复习共用设置面板。
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/app_localizations.dart';
import '../../models/favorite_review_settings.dart';
import '../../providers/bookmark_review_settings_provider.dart';
import '../../providers/favorite_review_settings_provider.dart';
import '../../theme/app_theme.dart';
import '../common/app_sliding_segmented_control.dart';
import '../common/settings_sheet_scaffold.dart';

enum FavoriteReviewSettingsTask { sentence, vocabulary, favorites }

/// 收藏复习设置面板。
///
/// 设置项直接监听全局 Provider，与其它学习任务设置弹窗保持一致，
/// 使每次更新都能立即反映到当前控件。
class BookmarkReviewSettingsSheet extends ConsumerStatefulWidget {
  const BookmarkReviewSettingsSheet({super.key, required this.task});

  final FavoriteReviewSettingsTask task;

  @override
  ConsumerState<BookmarkReviewSettingsSheet> createState() =>
      _BookmarkReviewSettingsSheetState();
}

class _BookmarkReviewSettingsSheetState
    extends ConsumerState<BookmarkReviewSettingsSheet> {
  /// 折叠区展开态本地跟踪，仅用于控制标题栏置灰，不涉及业务状态。
  late bool _sentenceExpanded =
      widget.task == FavoriteReviewSettingsTask.sentence;
  late bool _vocabularyExpanded =
      widget.task == FavoriteReviewSettingsTask.vocabulary;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final settings = ref.watch(favoriteReviewSettingsProvider);
    final notifier = ref.read(favoriteReviewSettingsProvider.notifier);
    final sentenceSettings = ref.watch(bookmarkReviewSettingsProvider);
    final sentenceNotifier = ref.read(bookmarkReviewSettingsProvider.notifier);
    return SettingsSheetScaffold(
      title: l10n.bookmarkReviewSettingsTitle,
      closeButtonKey: const Key('bookmark-review-settings-close'),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 设置主体由公共骨架负责滚动，避免标题和关闭按钮离开视口。
          _SettingsGroup(
            title: l10n.favoriteReviewAdvanceMode,
            child: AppSlidingSegmentedControl<FavoriteReviewAdvanceMode>(
              semanticsLabel: l10n.favoriteReviewAdvanceMode,
              segments: [
                AppSlidingSegment(
                  key: const Key('favorite-review-advance-mode-auto'),
                  value: FavoriteReviewAdvanceMode.auto,
                  label: l10n.favoriteReviewAdvanceModeAuto,
                  icon: Icons.bolt_rounded,
                ),
                AppSlidingSegment(
                  key: const Key('favorite-review-advance-mode-manual'),
                  value: FavoriteReviewAdvanceMode.manual,
                  label: l10n.favoriteReviewAdvanceModeManual,
                  icon: Icons.touch_app_rounded,
                ),
              ],
              selected: settings.advanceMode,
              onSelected: (mode) =>
                  notifier.update(settings.copyWith(advanceMode: mode)),
            ),
          ),
          if (settings.isAutoAdvance)
            _AutoAdvanceDelayTile(
              seconds: settings.autoAdvanceDelaySeconds,
              onChanged: (seconds) => notifier.update(
                settings.copyWith(autoAdvanceDelaySeconds: seconds),
              ),
            ),
          const SizedBox(height: AppSpacing.l),
          _SettingsGroup(
            title: l10n.bookmarkReviewOrder,
            child: AppSlidingSegmentedControl<FavoriteReviewOrder>(
              semanticsLabel: l10n.bookmarkReviewOrder,
              segments: [
                AppSlidingSegment(
                  key: const Key('bookmark-review-order-smart'),
                  value: FavoriteReviewOrder.smart,
                  label: l10n.bookmarkReviewOrderSmart,
                  icon: Icons.bolt_rounded,
                ),
                AppSlidingSegment(
                  key: const Key('bookmark-review-order-dueAt'),
                  value: FavoriteReviewOrder.dueAt,
                  label: l10n.bookmarkReviewOrderDueAt,
                  icon: Icons.schedule_rounded,
                ),
                AppSlidingSegment(
                  key: const Key('bookmark-review-order-random'),
                  value: FavoriteReviewOrder.random,
                  label: l10n.bookmarkReviewOrderRandom,
                  icon: Icons.shuffle_rounded,
                ),
              ],
              selected: settings.order,
              onSelected: (order) =>
                  notifier.update(settings.copyWith(order: order)),
            ),
          ),
          const SizedBox(height: AppSpacing.l),
          _SettingsGroup(
            child: Column(
              children: [
                _SettingsSwitch(
                  title: l10n.bookmarkReviewShowNextReviewTime,
                  value: settings.showNextReviewTime,
                  onChanged: (value) => notifier.update(
                    settings.copyWith(showNextReviewTime: value),
                  ),
                ),
                _SettingsSwitch(
                  title: l10n.favoriteReviewAutoPlayFront,
                  value: settings.autoPlayFront,
                  onChanged: (value) =>
                      notifier.update(settings.copyWith(autoPlayFront: value)),
                ),
                _SettingsSwitch(
                  title: l10n.favoriteReviewAutoPlayBack,
                  value: settings.autoPlayBack,
                  onChanged: (value) =>
                      notifier.update(settings.copyWith(autoPlayBack: value)),
                ),
                _LearnAheadTile(
                  minutes: settings.learnAheadMinutes,
                  onChanged: (minutes) => notifier.update(
                    settings.copyWith(learnAheadMinutes: minutes),
                  ),
                ),
                _StudyPageMinDueCountTile(
                  count: settings.studyPageMinDueCount,
                  onChanged: (count) => notifier.update(
                    settings.copyWith(studyPageMinDueCount: count),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.l),
          _ReviewDetailSection(
            key: const Key('favorite-review-settings-sentence-section'),
            title: l10n.favoriteReviewSentenceSettings,
            expanded: _sentenceExpanded,
            onExpansionChanged: (expanded) =>
                setState(() => _sentenceExpanded = expanded),
            children: [
              _SettingsSwitch(
                key: const Key('bookmark-review-show-video'),
                title: l10n.bookmarkReviewShowVideo,
                value: sentenceSettings.showVideo,
                onChanged: (value) => sentenceNotifier.update(
                  sentenceSettings.copyWith(showVideo: value),
                ),
              ),
              _SettingsSwitch(
                title: l10n.autoShowAiExplanationToggle,
                value: sentenceSettings.autoShowAiExplanation,
                onChanged: (value) => sentenceNotifier.update(
                  sentenceSettings.copyWith(autoShowAiExplanation: value),
                ),
              ),
              if (sentenceSettings.autoShowAiExplanation) ...[
                _AiExplanationSubSwitch(
                  title: l10n.autoShowAiAnalysisToggle,
                  value: sentenceSettings.autoShowAiAnalysis,
                  onChanged: (value) => sentenceNotifier.update(
                    sentenceSettings.copyWith(autoShowAiAnalysis: value),
                  ),
                ),
                _AiExplanationSubSwitch(
                  title: l10n.autoShowAiTranslationToggle,
                  value: sentenceSettings.autoShowAiTranslation,
                  onChanged: (value) => sentenceNotifier.update(
                    sentenceSettings.copyWith(autoShowAiTranslation: value),
                  ),
                ),
                _AiExplanationSubSwitch(
                  title: l10n.autoShowAiSenseGroupsToggle,
                  value: sentenceSettings.autoShowAiSenseGroups,
                  onChanged: (value) => sentenceNotifier.update(
                    sentenceSettings.copyWith(autoShowAiSenseGroups: value),
                  ),
                ),
              ],
            ],
          ),
          // 仅在两个不同复习类型之间保留轻分隔，避免无边界的连续列表。
          const Divider(height: AppSpacing.l),
          _ReviewDetailSection(
            key: const Key('favorite-review-settings-vocabulary-section'),
            title: l10n.favoriteReviewVocabularySettings,
            expanded: _vocabularyExpanded,
            onExpansionChanged: (expanded) =>
                setState(() => _vocabularyExpanded = expanded),
            children: [
              _SettingsSwitch(
                title: l10n.autoShowAiExplanationToggle,
                value: settings.autoShowAiLookup,
                onChanged: (value) =>
                    notifier.update(settings.copyWith(autoShowAiLookup: value)),
              ),
              _SettingsSwitch(
                key: const Key('favorite-review-show-vocabulary-on-front'),
                title: l10n.favoriteReviewShowVocabularyOnFront,
                value: settings.showVocabularyOnFront,
                onChanged: (value) => notifier.update(
                  settings.copyWith(showVocabularyOnFront: value),
                ),
              ),
              _SettingsSwitch(
                key: const Key('favorite-review-show-word-definition-on-front'),
                title: l10n.favoriteReviewShowWordDefinitionOnFront,
                subtitle: l10n.favoriteReviewShowWordDefinitionOnFrontHint,
                value: settings.showWordDefinitionOnFront,
                onChanged: (value) => notifier.update(
                  settings.copyWith(showWordDefinitionOnFront: value),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// 无卡片边框的紧凑设置区；可选标题按普通设置字段呈现。
class _SettingsGroup extends StatelessWidget {
  const _SettingsGroup({this.title, required this.child});

  final String? title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (title != null) ...[
          // 分段单选的分组标题降低视觉重量，让选项本身成为视觉焦点。
          Text(
            title!,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: AppSpacing.s),
        ],
        child,
      ],
    );
  }
}

/// 复习类型的专属设置使用原生 [ExpansionTile] 承载标题与内容，
/// 展开时不再依赖标题外的条件渲染，保持语义与可访问性一致。
class _ReviewDetailSection extends StatelessWidget {
  const _ReviewDetailSection({
    super.key,
    required this.title,
    required this.expanded,
    required this.onExpansionChanged,
    required this.children,
  });

  final String title;
  final bool expanded;
  final ValueChanged<bool> onExpansionChanged;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ExpansionTile(
      initiallyExpanded: expanded,
      onExpansionChanged: onExpansionChanged,
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      shape: const Border(),
      collapsedShape: const Border(),
      iconColor: theme.colorScheme.onSurfaceVariant,
      collapsedIconColor: theme.colorScheme.onSurfaceVariant,
      title: Text(title, style: AppTextStyles.sectionHeader(context)),
      children: children,
    );
  }
}

class _SettingsSwitch extends StatelessWidget {
  const _SettingsSwitch({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  /// 标题下方的补充说明，如适用范围；为空时不占位。
  final String? subtitle;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
    title: Text(title),
    subtitle: subtitle == null
        ? null
        : Text(
            subtitle!,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant
                  .withValues(alpha: 0.7),
            ),
          ),
    value: value,
    onChanged: onChanged,
  );
}

/// 自动模式的等待时长：播放结束后等待多久自动查看答案或选择「听懂了」。
class _AutoAdvanceDelayTile extends StatelessWidget {
  const _AutoAdvanceDelayTile({required this.seconds, required this.onChanged});

  final int seconds;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // 其它设备同步来的档位外合法值保留，以免下拉框无选中项。
    final options = {
      ...FavoriteReviewSettings.autoAdvanceDelaySecondsOptions,
      seconds,
    }.toList()..sort();
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      title: Text(l10n.favoriteReviewAutoAdvanceDelay),
      subtitle: Text(
        l10n.favoriteReviewAutoAdvanceDelayHint,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
      trailing: DropdownButton<int>(
        key: const Key('favorite-review-auto-advance-delay'),
        value: seconds,
        underline: const SizedBox.shrink(),
        items: [
          for (final option in options)
            DropdownMenuItem<int>(
              value: option,
              child: Text(l10n.favoriteReviewAutoAdvanceDelaySeconds(option)),
            ),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}

/// 提前学习时长选择；0 表示不提前，2 分钟为旧版固定窗口。
class _LearnAheadTile extends StatelessWidget {
  const _LearnAheadTile({required this.minutes, required this.onChanged});

  static const _minuteOptions = <int>[0, 2, 5, 10, 20, 30, 60];

  final int minutes;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // 其它设备或旧版本可能同步来档位外的值，保留它以免下拉框无选中项。
    final options = {..._minuteOptions, minutes}.toList()..sort();
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      title: Text(l10n.favoriteReviewLearnAhead),
      subtitle: Text(
        l10n.favoriteReviewLearnAheadHint,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
      trailing: DropdownButton<int>(
        key: const Key('favorite-review-learn-ahead'),
        value: minutes,
        underline: const SizedBox.shrink(),
        items: [
          for (final option in options)
            DropdownMenuItem<int>(
              value: option,
              child: Text(
                option == 0
                    ? l10n.favoriteReviewLearnAheadOff
                    : l10n.favoriteReviewLearnAheadMinutes(option),
              ),
            ),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}

/// 学习页显示收藏复习入口所需的到期数量，句子与词汇各自判断。
class _StudyPageMinDueCountTile extends StatelessWidget {
  const _StudyPageMinDueCountTile({
    required this.count,
    required this.onChanged,
  });

  final int count;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    // 其它设备同步来的档位外合法值保留，以免下拉框无选中项。
    final options = {
      ...FavoriteReviewSettings.studyPageMinDueCountOptions,
      count,
    }.toList()..sort();
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
      title: Text(l10n.favoriteReviewStudyPageMinDueCount),
      subtitle: Text(
        l10n.favoriteReviewStudyPageMinDueCountHint,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.7),
        ),
      ),
      trailing: DropdownButton<int>(
        key: const Key('favorite-review-study-page-min-due-count'),
        value: count,
        underline: const SizedBox.shrink(),
        items: [
          for (final option in options)
            DropdownMenuItem<int>(
              value: option,
              child: Text(l10n.favoriteReviewStudyPageMinDueCountValue(option)),
            ),
        ],
        onChanged: (value) {
          if (value != null) onChanged(value);
        },
      ),
    );
  }
}

class _AiExplanationSubSwitch extends StatelessWidget {
  const _AiExplanationSubSwitch({
    required this.title,
    required this.value,
    required this.onChanged,
  });

  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: const EdgeInsets.only(
      left: AppSpacing.l,
      right: AppSpacing.xs,
    ),
    title: Text(title),
    value: value,
    onChanged: onChanged,
  );
}
