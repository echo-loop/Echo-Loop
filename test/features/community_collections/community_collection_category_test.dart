import 'package:echo_loop/features/community_collections/models/community_collection_category.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('类别名称按语言标签、同语言、英文、任意名称依次回退', () {
    const category = CommunityCollectionCategory(
      id: 'daily_life',
      names: {'en': 'Daily Life', 'zh-CN': '日常生活'},
      collectionCount: 1,
    );
    expect(category.nameFor('zh-CN'), '日常生活');
    expect(category.nameFor('zh'), '日常生活');
    expect(category.nameFor('ja'), 'Daily Life');

    const chineseOnly = CommunityCollectionCategory(
      id: 'daily_life',
      names: {'zh-CN': '日常生活'},
      collectionCount: 1,
    );
    expect(chineseOnly.nameFor('en'), '日常生活');
  });

  test('缺少名称或数量的响应视为无效', () {
    Map<String, Object?> json(Object? translations, Object? count) => {
      'totalCollectionCount': 1,
      'items': [
        {
          'id': 'daily_life',
          'translations': translations,
          'collectionCount': count,
        },
      ],
    };
    const names = {
      'en': {'name': 'Daily Life'},
    };
    expect(
      CommunityCollectionCategoryList.fromJson(json(names, 2))
          .items
          .single
          .collectionCount,
      2,
    );
    for (final invalid in [json(const {}, 2), json(names, null)]) {
      expect(
        () => CommunityCollectionCategoryList.fromJson(invalid),
        throwsFormatException,
      );
    }
  });
}
