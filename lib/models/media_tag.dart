import 'dart:convert';

import '../services/app_logger.dart';
import '../utils/localized_text.dart';

/// 社区素材由服务端维护的内容标签（如「科学探索」），与用户自建标签无关。
class MediaTag {
  /// 稳定标识，名称修改后保持不变；用于筛选与记住选择。
  final String id;

  /// 以语言标签（如 `en`、`zh-CN`）为键的名称，至少包含一项。
  final Map<String, String> names;

  const MediaTag({required this.id, required this.names});

  factory MediaTag.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    final names = readTranslations(json['translations'], 'name');
    if (id is! String || id.isEmpty || names.isEmpty) {
      throw const FormatException('Invalid media tag');
    }
    return MediaTag(id: id, names: names);
  }

  /// 解析标签列表；字段缺失（旧缓存或未打标签）视为没有标签。
  static List<MediaTag> listFromJson(Object? value) {
    if (value == null) return const [];
    if (value is! List) throw const FormatException('Invalid media tags');
    return value
        .map((item) {
          if (item is! Map) throw const FormatException('Invalid media tag');
          return MediaTag.fromJson(Map<String, Object?>.from(item));
        })
        .toList(growable: false);
  }

  /// 编码为数据库列；没有标签时为 null。
  static String? encodeForStorage(List<MediaTag> tags) =>
      tags.isEmpty ? null : jsonEncode(tags);

  /// 读取数据库列。内容损坏时记录日志并按没有标签处理，避免整个资源库无法加载；
  /// 下次完整同步会重新写入。
  static List<MediaTag> decodeFromStorage(String? raw) {
    if (raw == null) return const [];
    try {
      return listFromJson(jsonDecode(raw));
    } on FormatException catch (error) {
      AppLogger.log('MediaTag', '本地标签解析失败 event=decode_failed error=$error');
      return const [];
    }
  }

  String nameFor(String languageTag) =>
      resolveTranslation(names, languageTag) ?? id;

  Map<String, Object?> toJson() => {
    'id': id,
    'translations': writeTranslations(names, 'name'),
  };
}
