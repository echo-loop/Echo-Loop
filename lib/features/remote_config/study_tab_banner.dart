import 'dart:ui' show Locale;

/// 点击横幅后执行的 App 内动作。
enum StudyTabBannerAction {
  openPaywall('open_paywall');

  const StudyTabBannerAction(this.wireName);
  final String wireName;

  static StudyTabBannerAction? parse(Object? value) {
    for (final action in values) {
      if (action.wireName == value) return action;
    }
    return null;
  }
}

class StudyTabBannerTranslation {
  const StudyTabBannerTranslation(this.title, this.path, this.subtitle);
  final String title;

  /// 点击后打开的网页相对路径；执行 App 内动作的横幅没有路径。
  final String? path;
  final String? subtitle;

  static StudyTabBannerTranslation? parse(Object? value) {
    if (value is! Map) return null;
    final title = value['title'];
    final path = value['path'];
    final subtitle = value['subtitle'];
    if (title is! String ||
        title.trim().isEmpty ||
        (path != null &&
            (path is! String || !isValidStudyTabBannerPath(path))) ||
        (subtitle != null && subtitle is! String)) {
      return null;
    }
    return StudyTabBannerTranslation(
      title,
      path as String?,
      subtitle as String?,
    );
  }

  Map<String, Object?> toJson() => {
    'title': title,
    if (path != null) 'path': path,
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
  const StudyTabBanner(
    this.id,
    this.forceShow,
    this.zhCn,
    this.zhTw,
    this.en, {
    this.action,
  });
  static const joinCommunityId = 'join-community-v1';
  final String id;
  final bool forceShow;

  /// 为空时点击打开当前语言的网页路径。
  final StudyTabBannerAction? action;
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
    final rawAction = value['action'];
    final action = StudyTabBannerAction.parse(rawAction);
    final translations = value['translations'];
    if (id is! String ||
        !RegExp(r'^[a-z0-9-]+$').hasMatch(id) ||
        forceShow is! bool ||
        // 当前版本不认识的动作无法执行，不显示这条横幅。
        (rawAction != null && action == null) ||
        translations is! Map) {
      return null;
    }
    final zhCn = StudyTabBannerTranslation.parse(translations['zh-CN']);
    final zhTw = StudyTabBannerTranslation.parse(translations['zh-TW']);
    final en = StudyTabBannerTranslation.parse(translations['en']);
    if (zhCn == null || zhTw == null || en == null) return null;
    if (action == null &&
        (zhCn.path == null || zhTw.path == null || en.path == null)) {
      return null;
    }
    return StudyTabBanner(id, forceShow, zhCn, zhTw, en, action: action);
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'forceShow': forceShow,
    if (action case final action?) 'action': action.wireName,
    'translations': {
      'zh-CN': zhCn.toJson(),
      'zh-TW': zhTw.toJson(),
      'en': en.toJson(),
    },
  };
}
