import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/audio_item.dart';
import '../../../models/media_tag.dart';
import '../../../providers/learning_settings_provider.dart'
    show sharedPreferencesProvider;

/// 合集内的一个标签及带有该标签的素材数量。
typedef CommunityTagCount = ({MediaTag tag, int count});

/// 汇总合集素材的标签，按素材数量从多到少排列，数量相同时保持首次出现的顺序。
List<CommunityTagCount> countCommunityTags(List<AudioItem> items) {
  final tags = <String, MediaTag>{};
  final counts = <String, int>{};
  for (final item in items) {
    for (final tag in item.communityTags) {
      tags.putIfAbsent(tag.id, () => tag);
      counts.update(tag.id, (count) => count + 1, ifAbsent: () => 1);
    }
  }
  final order = {for (final (index, id) in tags.keys.indexed) id: index};
  final ids = tags.keys.toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : order[a]!.compareTo(order[b]!);
    });
  return [for (final id in ids) (tag: tags[id]!, count: counts[id]!)];
}

/// 保存的选择中仍存在于合集的标签，避免已消失的标签把列表筛空。
Set<String> activeCommunityTagIds(
  Set<String> savedTagIds,
  List<CommunityTagCount> tags,
) => savedTagIds.intersection({for (final entry in tags) entry.tag.id});

/// 保留带有任一所选标签的素材；没有选择标签时返回全部。
List<AudioItem> filterItemsByCommunityTags(
  List<AudioItem> items,
  Set<String> tagIds,
) {
  if (tagIds.isEmpty) return items;
  return items
      .where((item) => item.communityTags.any((tag) => tagIds.contains(tag.id)))
      .toList();
}

/// 单个合集所选的标签 ID，按本地合集 ID 只保存在本机；空集合表示「全部」。
///
/// 保存的标签可能已从合集中消失，使用前需与当前标签求交集。
class CommunityTagFilter extends Notifier<Set<String>> {
  CommunityTagFilter(this.collectionId);

  static const storageKeyPrefix = 'community_collection_tag_filter_v1:';

  final String collectionId;

  String get _storageKey => '$storageKeyPrefix$collectionId';

  @override
  Set<String> build() =>
      ref.read(sharedPreferencesProvider).getStringList(_storageKey)?.toSet() ??
      const {};

  /// 替换所选标签并保存；传入空集合即恢复「全部」。
  void select(Set<String> tagIds) {
    state = Set.unmodifiable(tagIds);
    final preferences = ref.read(sharedPreferencesProvider);
    unawaited(
      tagIds.isEmpty
          ? preferences.remove(_storageKey)
          : preferences.setStringList(_storageKey, tagIds.toList()),
    );
  }
}

final communityTagFilterProvider = NotifierProvider.autoDispose
    .family<CommunityTagFilter, Set<String>, String>(CommunityTagFilter.new);
