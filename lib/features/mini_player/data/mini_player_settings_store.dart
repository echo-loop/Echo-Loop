import 'package:shared_preferences/shared_preferences.dart';

import '../domain/mini_player_settings.dart';

/// 小窗外观设置的本机存储；与本机桌面环境相关，不参与账号偏好同步。
class MiniPlayerSettingsStore {
  const MiniPlayerSettingsStore(this._prefs);

  static const _showsSubtitleKey = 'mini_player_shows_subtitle';
  static const _showsVideoKey = 'mini_player_shows_video';
  static const _opacityKey = 'mini_player_opacity';
  static const _subtitleFontSizeKey = 'mini_player_subtitle_font_size';

  static const _styleKey = 'mini_player_style';
  static const _subtitleColorKey = 'mini_player_subtitle_color';

  final SharedPreferences _prefs;

  MiniPlayerSettings read() {
    const defaults = MiniPlayerSettings();
    return MiniPlayerSettings(
      // 认不出的名称（如降级安装后）回到默认值。
      style:
          MiniPlayerStyle.values.asNameMap()[_prefs.getString(_styleKey)] ??
          defaults.style,
      subtitleColor:
          MiniSubtitleColor.values.asNameMap()[_prefs.getString(
            _subtitleColorKey,
          )] ??
          defaults.subtitleColor,
      showsSubtitle:
          _prefs.getBool(_showsSubtitleKey) ?? defaults.showsSubtitle,
      showsVideo: _prefs.getBool(_showsVideoKey) ?? defaults.showsVideo,
      opacity: (_prefs.getDouble(_opacityKey) ?? defaults.opacity).clamp(
        MiniPlayerSettings.minimumOpacity,
        1.0,
      ),
      subtitleFontSize: _prefs
          .getDouble(_subtitleFontSizeKey)
          ?.clamp(
            MiniPlayerSettings.minimumSubtitleFontSize,
            MiniPlayerSettings.maximumSubtitleFontSize,
          ),
    );
  }

  Future<bool> write(MiniPlayerSettings settings) async {
    final fontSize = settings.subtitleFontSize;
    final results = await Future.wait([
      _prefs.setString(_styleKey, settings.style.name),
      _prefs.setString(_subtitleColorKey, settings.subtitleColor.name),
      _prefs.setBool(_showsSubtitleKey, settings.showsSubtitle),
      _prefs.setBool(_showsVideoKey, settings.showsVideo),
      _prefs.setDouble(_opacityKey, settings.opacity),
      fontSize == null
          ? _prefs.remove(_subtitleFontSizeKey)
          : _prefs.setDouble(_subtitleFontSizeKey, fontSize),
    ]);
    return results.every((isSaved) => isSaved);
  }
}
