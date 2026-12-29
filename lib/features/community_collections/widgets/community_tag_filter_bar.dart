import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../l10n/app_localizations.dart';
import '../../../widgets/common/filter_chip_bar.dart';
import '../../../widgets/common/settings_sheet_scaffold.dart';
import '../providers/community_tag_filter_provider.dart';

const _chipKeyPrefix = 'community-tag';

/// 合集内的标签筛选栏，支持多选；取消最后一个标签即回到「全部」。
///
/// 一行放不下时点击箭头，用底部弹窗查看全部标签；选择即时生效，可连续多选。
class CommunityTagFilterBar extends ConsumerWidget {
  final String collectionId;

  /// 合集的素材总数。
  final int totalCount;
  final List<CommunityTagCount> tags;

  const CommunityTagFilterBar({
    super.key,
    required this.collectionId,
    required this.totalCount,
    required this.tags,
  });

  void _showAllTags(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) => SettingsSheetScaffold(
        title: AppLocalizations.of(context)!.communityTagFilterTitle,
        child: _AllTags(
          collectionId: collectionId,
          totalCount: totalCount,
          tags: tags,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilterChipBar(
      totalCount: totalCount,
      options: _optionsOf(context, tags),
      selectedIds: activeCommunityTagIds(
        ref.watch(communityTagFilterProvider(collectionId)),
        tags,
      ),
      chipKeyPrefix: _chipKeyPrefix,
      // 与下方素材卡片左右对齐。
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      onTap: (tagId) => _toggleTag(ref, collectionId, tags, tagId),
      onExpand: () => _showAllTags(context),
    );
  }
}

/// 弹窗内的全部标签；自行订阅选择，弹窗打开期间保持更新。
class _AllTags extends ConsumerWidget {
  final String collectionId;
  final int totalCount;
  final List<CommunityTagCount> tags;

  const _AllTags({
    required this.collectionId,
    required this.totalCount,
    required this.tags,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FilterChipWrap(
      totalCount: totalCount,
      options: _optionsOf(context, tags),
      selectedIds: activeCommunityTagIds(
        ref.watch(communityTagFilterProvider(collectionId)),
        tags,
      ),
      chipKeyPrefix: '$_chipKeyPrefix-all-tags',
      // 半透明叠加，在弹窗底色上及深色模式下都能看清边界。
      unselectedColor: Theme.of(context).colorScheme.onSurface
          .withValues(alpha: 0.08),
      onTap: (tagId) => _toggleTag(ref, collectionId, tags, tagId),
    );
  }
}

List<FilterChipOption> _optionsOf(
  BuildContext context,
  List<CommunityTagCount> tags,
) {
  final languageTag = Localizations.localeOf(context).toLanguageTag();
  return [
    for (final (:tag, :count) in tags)
      (id: tag.id, name: tag.nameFor(languageTag), count: count),
  ];
}

/// 切换一个标签；[tagId] 为 null 时恢复「全部」。
void _toggleTag(
  WidgetRef ref,
  String collectionId,
  List<CommunityTagCount> tags,
  String? tagId,
) {
  final provider = communityTagFilterProvider(collectionId);
  final selected = activeCommunityTagIds(ref.read(provider), tags);
  ref.read(provider.notifier).select(switch (tagId) {
    null => const {},
    final id when selected.contains(id) => selected.difference({id}),
    final id => {...selected, id},
  });
}
