/// 解析服务端的多语言字段：`{"zh-CN": {"name": "科学探索"}}` → `{"zh-CN": "科学探索"}`。
///
/// 只保留 [field] 为非空字符串的语言；结构不符时返回空 Map，由调用方决定是否允许为空。
Map<String, String> readTranslations(Object? translations, String field) {
  if (translations is! Map) return const {};
  final texts = <String, String>{};
  for (final MapEntry(key: locale, value: translation)
      in translations.entries) {
    final text = translation is Map ? translation[field] : null;
    if (locale is String && text is String && text.isNotEmpty) {
      texts[locale] = text;
    }
  }
  return texts;
}

/// [readTranslations] 的逆操作，用于写入本地缓存。
Map<String, Object?> writeTranslations(
  Map<String, String> texts,
  String field,
) => texts.map((tag, text) => MapEntry(tag, {field: text}));

/// 按「完整语言标签 → 同语言的其他地区 → 英文 → 任意语言」选择显示文本；没有任何文本时返回 null。
String? resolveTranslation(Map<String, String> texts, String languageTag) {
  final language = languageTag.split('-').first;
  final sameLanguageTag = texts.keys
      .where((tag) => tag.split('-').first == language)
      .firstOrNull;
  return texts[languageTag] ??
      texts[sameLanguageTag] ??
      texts['en'] ??
      texts.values.firstOrNull;
}
