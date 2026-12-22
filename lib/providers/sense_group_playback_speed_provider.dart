/// 意群试听速度：对所有材料、所有意群统一生效，并随用户偏好跨设备同步。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../features/user_preferences/domain/user_preferences_sync_events.dart';
import '../services/app_logger.dart';
import '../utils/playback_speed.dart';

/// 持久化 key（同时是云端偏好快照的写回入口，见 LocalUserPreferencesStore）。
const senseGroupPlaybackSpeedKey = 'sense_group_playback_speed';

class SenseGroupPlaybackSpeedNotifier extends Notifier<double> {
  @override
  double build() {
    final stored = ref
        .read(sharedPreferencesProvider)
        .getDouble(senseGroupPlaybackSpeedKey);
    return stored == null
        ? kDefaultSenseGroupPlaybackSpeed
        : snapSenseGroupPlaybackSpeed(stored);
  }

  /// 设置速度（吸附到最近档位），立即生效并持久化。
  Future<void> setSpeed(double speed) async {
    final snapped = snapSenseGroupPlaybackSpeed(speed);
    state = snapped;
    AppLogger.log('SenseGroupSpeed', 'event=setting-changed speed=$snapped');
    final saved = await ref
        .read(sharedPreferencesProvider)
        .setDouble(senseGroupPlaybackSpeedKey, snapped);
    if (!saved) {
      AppLogger.log('SenseGroupSpeed', '保存意群试听速度失败 speed=$snapped');
      return;
    }
    userPreferencesSyncEvents.notifyLocalChange();
  }
}

final senseGroupPlaybackSpeedProvider =
    NotifierProvider<SenseGroupPlaybackSpeedNotifier, double>(
      SenseGroupPlaybackSpeedNotifier.new,
    );
