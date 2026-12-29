import '../../../utils/localized_text.dart';

/// 社区素材的一条关键词汇：单词、词组或习语及其释义。
class KeyVocabulary {
  final String text;

  /// 以语言标签为键的释义，可能为空。
  final Map<String, String> definitions;

  const KeyVocabulary({required this.text, required this.definitions});

  factory KeyVocabulary.fromJson(Map<String, Object?> json) {
    final text = json['text'];
    if (text is! String || text.isEmpty) {
      throw const FormatException('Invalid key vocabulary');
    }
    return KeyVocabulary(
      text: text,
      definitions: readTranslations(json['translations'], 'definition'),
    );
  }

  /// 解析词汇列表；字段缺失视为没有关键词汇。
  static List<KeyVocabulary> listFromJson(Object? value) {
    if (value == null) return const [];
    if (value is! List) throw const FormatException('Invalid key vocabulary');
    return value
        .map((item) {
          if (item is! Map) {
            throw const FormatException('Invalid key vocabulary');
          }
          return KeyVocabulary.fromJson(Map<String, Object?>.from(item));
        })
        .toList(growable: false);
  }

  String? definitionFor(String languageTag) =>
      resolveTranslation(definitions, languageTag);

  Map<String, Object?> toJson() => {
    'text': text,
    'translations': writeTranslations(definitions, 'definition'),
  };
}
