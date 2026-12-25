import 'package:flutter/material.dart';

import '../../../l10n/app_localizations.dart';
import '../models/community_collection_category.dart';

/// 发现页顶部的类别筛选栏，单选，横向滚动。
class CommunityCategoryFilterBar extends StatelessWidget {
  final CommunityCollectionCategoryList categories;

  /// 当前类别；null 表示「全部」。
  final String? selectedCategoryId;
  final ValueChanged<String?> onSelected;

  const CommunityCategoryFilterBar({
    super.key,
    required this.categories,
    required this.selectedCategoryId,
    required this.onSelected,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final languageTag = Localizations.localeOf(context).toLanguageTag();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          _buildChip(
            id: null,
            name: l10n.discoverCategoryAll,
            count: categories.totalCollectionCount,
          ),
          for (final category in categories.items)
            _buildChip(
              id: category.id,
              name: category.nameFor(languageTag),
              count: category.collectionCount,
            ),
        ],
      ),
    );
  }

  Widget _buildChip({
    required String? id,
    required String name,
    required int count,
  }) {
    return ChoiceChip(
      key: ValueKey('community-category-${id ?? 'all'}'),
      showCheckmark: false,
      label: Text('$name $count'),
      selected: id == selectedCategoryId,
      // 单选且不可取消；点击已选中的类别不重复加载。
      onSelected: (selected) {
        if (selected) onSelected(id);
      },
    );
  }
}
