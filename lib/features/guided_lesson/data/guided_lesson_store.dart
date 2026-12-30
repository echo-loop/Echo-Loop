import 'package:shared_preferences/shared_preferences.dart';

import '../../user_preferences/domain/user_preferences_sync_events.dart';

/// 是否体验过引导的记录。
enum GuidedLessonRecord {
  /// 没有记录。
  none,

  /// 已体验过，不再出现。
  completed,

  /// 开发者选项中重置过：下次测评后一定出现，不再判断是否为新用户。
  reset,
}

/// 保存用户是否体验过引导，随用户偏好在各平台间同步。
class GuidedLessonStore {
  const GuidedLessonStore(this._preferences);

  final SharedPreferences _preferences;

  /// 没有记录时不写入，避免新设备用默认值覆盖云端的已体验状态。
  static const completedKey = 'guided_lesson_completed';

  GuidedLessonRecord read() => switch (_preferences.getBool(completedKey)) {
    null => GuidedLessonRecord.none,
    true => GuidedLessonRecord.completed,
    false => GuidedLessonRecord.reset,
  };

  Future<void> markCompleted() => _write(true);

  Future<void> reset() => _write(false);

  Future<void> _write(bool isCompleted) async {
    if (!await _preferences.setBool(completedKey, isCompleted)) {
      throw StateError('引导记录写入失败');
    }
    userPreferencesSyncEvents.notifyLocalChange();
  }
}
