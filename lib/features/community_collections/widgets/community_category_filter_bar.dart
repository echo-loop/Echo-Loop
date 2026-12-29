import 'package:flutter/material.dart';

import '../../../widgets/common/filter_chip_bar.dart';
import '../models/community_collection_category.dart';

/// 发现页的类别筛选栏，单选；选择后自动收起。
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
    final languageTag = Localizations.localeOf(context).toLanguageTag();
    return FilterChipBar(
      totalCount: categories.totalCollectionCount,
      options: [
        for (final category in categories.items)
          (
            id: category.id,
            name: category.nameFor(languageTag),
            count: category.collectionCount,
          ),
      ],
      selectedIds: {?selectedCategoryId},
      chipKeyPrefix: 'community-category',
      onTap: (categoryId) {
        // 重复选择当前类别时不重新加载。
        if (categoryId != selectedCategoryId) onSelected(categoryId);
      },
    );
  }
}
