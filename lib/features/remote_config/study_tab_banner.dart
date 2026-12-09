import 'dart:ui' show Locale;

class StudyTabBannerTranslation {
  const StudyTabBannerTranslation(this.title, this.path, this.subtitle);
  final String title;
  final String path;
  final String? subtitle;

  static StudyTabBannerTranslation? parse(Object? value) {
    if (value is! Map) return null;
    final title = value['title'];
    final path = value['path'];
    final subtitle = value['subtitle'];
    if (title is! String ||
        title.trim().isEmpty ||
        path is! String ||
        !isValidStudyTabBannerPath(path) ||
        (subtitle != null && subtitle is! String)) {
      return null;
    }
    return StudyTabBannerTranslation(title, path, subtitle as String?);
  }

  Map<String, Object?> toJson() => {
    'title': title,
    'path': path,
    if (subtitle != null) 'subtitle': subtitle,
  };
}

bool isValidStudyTabBannerPath(String path) {
  if (!path.startsWith('/') ||
      path.startsWith('//') ||
      RegExp(r'[\\\s]').hasMatch(path)) {
    return false;
  }
  final relative = Uri.tryParse(path.substring(1));
  return relative != null && !relative.hasScheme && !relative.hasAuthority;
}

class StudyTabBanner {
  const StudyTabBanner(this.id, this.forceShow, this.zhCn, this.zhTw, this.en);
  static const joinCommunityId = 'join-community-v1';
  final String id;
  final bool forceShow;
  final StudyTabBannerTranslation zhCn;
  final StudyTabBannerTranslation zhTw;

  StudyTabBannerTranslation translationFor(
    Locale uiLocale,
    Locale systemLocale,
  ) {
    if (uiLocale.languageCode != 'zh') return en;
    bool isTraditional(Locale locale) =>
        locale.languageCode == 'zh' &&
        (locale.scriptCode == 'Hant' ||
            (locale.scriptCode != 'Hans' &&
                const {'TW', 'HK', 'MO'}.contains(locale.countryCode)));
    return isTraditional(uiLocale) || isTraditional(systemLocale) ? zhTw : zhCn;
  }

  final StudyTabBannerTranslation en;

  static List<StudyTabBanner> parseList(Object? value) {
    if (value is! List) return const [];
    final ids = <String>{};
    return List.unmodifiable(
      value
          .map(parse)
          .whereType<StudyTabBanner>()
          .where((banner) => ids.add(banner.id)),
    );
  }

  static StudyTabBanner? parse(Object? value) {
    if (value is! Map) return null;
    final id = value['id'];
    final forceShow = value['forceShow'] ?? false;
    final translations = value['translations'];
    if (id is! String ||
        !RegExp(r'^[a-z0-9-]+$').hasMatch(id) ||
        forceShow is! bool ||
        translations is! Map) {
      return null;
    }
    final zhCn = StudyTabBannerTranslation.parse(translations['zh-CN']);
    final zhTw = StudyTabBannerTranslation.parse(translations['zh-TW']);
    final en = StudyTabBannerTranslation.parse(translations['en']);
    return zhCn == null || zhTw == null || en == null
        ? null
        : StudyTabBanner(id, forceShow, zhCn, zhTw, en);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'forceShow': forceShow,
    'translations': {
      'zh-CN': zhCn.toJson(),
      'zh-TW': zhTw.toJson(),
      'en': en.toJson(),
    },
  };
}
