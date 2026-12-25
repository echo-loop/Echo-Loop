/// 发现页的合集类别筛选项。
class CommunityCollectionCategory {
  /// 稳定标识，名称修改后保持不变；用于请求该类别的合集。
  final String id;

  /// 以语言标签（如 `en`、`zh-CN`）为键的名称，至少包含一项。
  final Map<String, String> names;

  /// 该类别下的公开合集数量。
  final int collectionCount;

  const CommunityCollectionCategory({
    required this.id,
    required this.names,
    required this.collectionCount,
  });

  factory CommunityCollectionCategory.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final translations = json['translations'];
    if (id is! String || id.isEmpty || translations is! Map) {
      throw const FormatException('Invalid community collection category');
    }
    final names = <String, String>{};
    for (final MapEntry(key: locale, value: translation)
        in translations.entries) {
      final name = translation is Map ? translation['name'] : null;
      if (locale is String && name is String && name.isNotEmpty) {
        names[locale] = name;
      }
    }
    if (names.isEmpty) {
      throw const FormatException('Missing community category name');
    }
    return CommunityCollectionCategory(
      id: id,
      names: names,
      collectionCount: _readCount(json, 'collectionCount'),
    );
  }

  /// 按「完整语言标签 → 同语言的其他地区 → 英文 → 任意名称」选择显示名称。
  String nameFor(String languageTag) {
    final language = languageTag.split('-').first;
    final sameLanguageTag = names.keys
        .where((tag) => tag.split('-').first == language)
        .firstOrNull;
    return names[languageTag] ??
        names[sameLanguageTag] ??
        names['en'] ??
        names.values.first;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'translations': names.map((tag, name) => MapEntry(tag, {'name': name})),
    'collectionCount': collectionCount,
  };
}

/// 全部类别筛选项，顺序由服务端决定。
class CommunityCollectionCategoryList {
  /// 全部公开合集数量，包含未设置类别的合集。
  final int totalCollectionCount;
  final List<CommunityCollectionCategory> items;

  const CommunityCollectionCategoryList({
    required this.totalCollectionCount,
    required this.items,
  });

  factory CommunityCollectionCategoryList.fromJson(Map<String, Object?> json) {
    final items = json['items'];
    if (items is! List) {
      throw const FormatException('Missing or invalid items');
    }
    return CommunityCollectionCategoryList(
      totalCollectionCount: _readCount(json, 'totalCollectionCount'),
      items: items
          .map((item) {
            if (item is! Map) {
              throw const FormatException('Expected JSON object');
            }
            return CommunityCollectionCategory.fromJson(
              Map<String, Object?>.from(item),
            );
          })
          .toList(growable: false),
    );
  }

  Map<String, Object?> toJson() => {
    'totalCollectionCount': totalCollectionCount,
    'items': items.map((item) => item.toJson()).toList(growable: false),
  };
}

int _readCount(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is num) return value.toInt();
  throw FormatException('Missing or invalid $key');
}
