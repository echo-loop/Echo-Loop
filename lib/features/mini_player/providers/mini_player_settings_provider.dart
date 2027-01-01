import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../services/app_logger.dart';
import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../data/mini_player_settings_store.dart';
import '../domain/mini_player_settings.dart';

final miniPlayerSettingsProvider =
    NotifierProvider<MiniPlayerSettingsNotifier, MiniPlayerSettings>(
      MiniPlayerSettingsNotifier.new,
    );

/// 小窗外观设置的唯一修改入口；窗口形态由 `MiniPlayer` 监听后调整。
class MiniPlayerSettingsNotifier extends Notifier<MiniPlayerSettings> {
  late MiniPlayerSettingsStore _store;

  @override
  MiniPlayerSettings build() {
    _store = MiniPlayerSettingsStore(ref.watch(sharedPreferencesProvider));
    return _store.read();
  }

  void setShowsSubtitle(bool showsSubtitle) =>
      _update(state.copyWith(showsSubtitle: showsSubtitle));

  void setShowsVideo(bool showsVideo) =>
      _update(state.copyWith(showsVideo: showsVideo));

  void setStyle(MiniPlayerStyle style) => _update(state.copyWith(style: style));

  void setSubtitleColor(MiniSubtitleColor color) =>
      _update(state.copyWith(subtitleColor: color));

  void setOpacity(double opacity) => _update(
    state.copyWith(
      opacity: opacity.clamp(MiniPlayerSettings.minimumOpacity, 1.0),
    ),
  );

  /// 传 null 恢复随小窗尺寸自适应。
  void setSubtitleFontSize(double? fontSize) => _update(
    state.copyWith(
      subtitleFontSize: () => fontSize?.clamp(
        MiniPlayerSettings.minimumSubtitleFontSize,
        MiniPlayerSettings.maximumSubtitleFontSize,
      ),
    ),
  );

  void _update(MiniPlayerSettings settings) {
    state = settings;
    unawaited(_save(settings));
  }

  Future<void> _save(MiniPlayerSettings settings) async {
    if (!await _store.write(settings)) {
      AppLogger.log('MiniPlayer', '保存小窗设置失败');
    }
  }
}
