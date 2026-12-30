import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../models/dictionary/dictionary_settings.dart';
import '../../../models/favorite_review_settings.dart';
import '../../../models/subtitle_text_prefs.dart';
import '../../../models/reminder_settings.dart';
import '../../../providers/learning_settings_provider.dart';
import '../../../providers/sense_group_playback_speed_provider.dart'
    show senseGroupPlaybackSpeedKey;
import '../../../providers/subtitle_text_prefs_provider.dart'
    show subtitleFontSizePercentKey, subtitleFontWeightPercentKey;
import '../../../utils/playback_speed.dart';
import '../../guided_lesson/data/guided_lesson_store.dart';
import '../../manual_order/collection_list_preferences.dart';
import '../domain/user_preferences_document.dart';

/// 将当前仍使用的用户偏好映射到同步文档；设备/开发状态不在此白名单中。
///
/// 一次性提示标记也在白名单内（放在 `learning` 域），让多设备只展示一次。
/// 新手引导的已看与跳过状态只保存在本机，不同步。
/// 设备级状态（权限、版本忽略、评分弹窗时间）也不同步。
class LocalUserPreferencesStore {
  LocalUserPreferencesStore(this._preferences);

  final SharedPreferences _preferences;

  static const syncMetadataKey = 'user_preferences_sync_state_v1';
  static const dailyShareDateField = 'dailyCheckInShareShownDate';

  static const dailyShareDateKey = 'daily_check_in_share_shown_date';

  /// 一次性提示标记。写回时只做「未展示 → 已展示」，云端 false 或缺失都不清除
  /// 本地已展示状态，否则旧客户端或新设备首次同步会让提示再次弹出。
  static const _promptMarkerFieldNames = <String, String>{
    LearningSettingsKeys.retellAutoPlaybackPromptShown:
        'retellAutoPlaybackPromptShown',
    LearningSettingsKeys.listenAndRepeatAutoPlaybackPromptShown:
        'listenAndRepeatAutoPlaybackPromptShown',
    LearningSettingsKeys.pdfExportReminderShown: 'pdfExportReminderShown',
    LearningSettingsKeys.unclearAutoSaveReminderShown:
        'unclearAutoSaveReminderShown',
    LearningSettingsKeys.podcastTranscriptReminderShown:
        'podcastTranscriptReminderShown',
  };

  /// 是否体验过精听引导。只写出已有的记录：引导完成后为 true，开发者重置后为 false；
  /// 没有记录的新设备不写出，避免覆盖云端的已体验状态。
  static const _guidedLessonCompletedField = 'guidedLessonCompleted';

  /// 播放间隔设置：快照字段名 -> SharedPreferences 键。
  ///
  /// 快照只写出用户显式设置过的值，默认值不写入：基线里没有该字段时，若快照带默认值，
  /// 合并会把「基线缺失」误判为本机修改，较晚升级的设备会用默认值覆盖另一台设备的选择。
  /// 应用云端时缺失或非法则删除本机键（回到默认值），与账号切换清回默认的语义一致。
  static const _playGapBoolKeys = <String, String>{
    'playGapEnabled': 'play_gap_enabled',
    'playGapVideoEnabled': 'play_gap_video_enabled',
    'playGapAudioEnabled': 'play_gap_audio_enabled',
  };

  /// 意群试听速度在 playback 组中的字段名，缺失语义与播放间隔一致。
  static const _senseGroupPlaybackSpeedField = 'senseGroupPlaybackSpeed';

  static const _practiceKeys = <String, String>{
    'intensiveListen': 'intensive_listen_prefs_v2',
    'blindListen': 'blind_listen_prefs_v1',
    'retell': 'retell_prefs_v1',
    'difficultPractice': 'difficult_practice_prefs_v1',
  };

  static const _learningDefaults = <String, bool>{
    LearningSettingsKeys.autoSkipRetell: false,
    LearningSettingsKeys.autoExpandCachedAnnotation: true,
    LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: false,
    LearningSettingsKeys.showWeeklyStudyChart: true,
    LearningSettingsKeys.showPlaybackSpeedButton: true,
  };

  /// 只在用户显式设置过时才写出的学习设置，缺失语义与播放间隔一致。
  ///
  /// 默认值一旦写入快照就会被当成用户的选择，会覆盖其他设备上的选择；对默认值可由
  /// 远程配置调整的选项，之后的远程调整也不再对该账号生效。
  static const _explicitOnlyLearningKeys = <String>[
    LearningSettingsKeys.autoShowAiExplanation,
    LearningSettingsKeys.autoShowAiAnalysis,
    LearningSettingsKeys.autoShowAiTranslation,
    LearningSettingsKeys.autoShowAiSenseGroups,
    LearningSettingsKeys.autoSaveOnUnclear,
    LearningSettingsKeys.showStudyRecommendation,
    LearningSettingsKeys.autoShowDailyShare,
    LearningSettingsKeys.autoPlayListenAndRepeatRecording,
  ];

  static const _bookmarkReviewKey = 'bookmark_review_settings_v1';

  UserPreferencesDocument capture() {
    final shareDate = _preferences.getString(dailyShareDateKey);
    final subtitleText = SubtitleTextPrefs.fromStored(
      fontSizePercent: _preferences.getInt(subtitleFontSizePercentKey),
      fontWeightPercent: _preferences.getInt(subtitleFontWeightPercentKey),
    );
    final appearance = <String, Object?>{
      'themeMode': _preferences.getString('theme_mode') ?? 'system',
      'locale': _preferences.getString('locale') ?? 'system',
      'nativeLanguage': _preferences.getString('native_language') ?? 'zh-CN',
      'subtitleFontSizePercent': subtitleText.fontSizePercent,
      'subtitleFontWeightPercent': subtitleText.fontWeightPercent,
    };
    final learning = <String, Object?>{
      if (shareDate != null) dailyShareDateField: shareDate,
      'dailyGoalMinutes': LearningSettings.resolveDailyGoalMinutes(
        _preferences,
      ),
      for (final entry in _learningDefaults.entries)
        _learningFieldName(entry.key):
            _preferences.getBool(entry.key) ?? entry.value,
      for (final entry in _promptMarkerFieldNames.entries)
        entry.value: _preferences.getBool(entry.key) ?? false,
    };
    for (final key in _explicitOnlyLearningKeys) {
      final stored = _preferences.getBool(key);
      if (stored != null) learning[_learningFieldName(key)] = stored;
    }
    final guidedLesson = _preferences.getBool(GuidedLessonStore.completedKey);
    if (guidedLesson != null) {
      learning[_guidedLessonCompletedField] = guidedLesson;
    }
    final storedThreshold = _preferences.getInt('silence_threshold_seconds');
    final playback = <String, Object?>{
      'skipSilenceEnabled':
          _preferences.getBool('skip_silence_enabled') ?? true,
      'silenceThresholdSeconds': (storedThreshold ?? 2).clamp(1, 10),
      'wordHighlightEnabled':
          _preferences.getBool('word_highlight_enabled') ?? true,
      'resumeFromSentenceStartEnabled':
          _preferences.getBool('resume_from_sentence_start_enabled') ?? false,
      'aiTranscriptionAutoMergeEnabled':
          _preferences.getBool('ai_transcription_auto_merge_enabled') ?? false,
    };

    for (final entry in _playGapBoolKeys.entries) {
      final stored = _preferences.getBool(entry.value);
      if (stored != null) playback[entry.key] = stored;
    }
    // 与播放间隔同理：只写出用户显式设置过的速度。
    final senseGroupSpeed = _preferences.getDouble(senseGroupPlaybackSpeedKey);
    if (senseGroupSpeed != null) {
      playback[_senseGroupPlaybackSpeedField] = senseGroupSpeed;
    }

    final practice = <String, Object?>{
      for (final entry in _practiceKeys.entries)
        entry.key: _readJsonObject(_preferences.getString(entry.value)),
    };
    final bookmarkReview = _preferences.getString(_bookmarkReviewKey);
    final review = <String, Object?>{
      // 其中的 AI 展示选项默认值可远程调整，没有设置过时不写出。
      if (bookmarkReview != null) 'bookmark': _readJsonObject(bookmarkReview),
      'favorites': _readJsonObject(
        _preferences.getString('favorite_review_settings_v1') ??
            bookmarkReview ??
            _preferences.getString('favorite_vocabulary_review_settings_v1'),
        fallback: const FavoriteReviewSettings().toJson(),
      ),
    };
    final dictionary = _readJsonObject(
      _preferences.getString('dictionary_settings'),
      fallback: DictionarySettings().toJson(),
    );
    final reminders = _readJsonObject(
      _preferences.getString('reminder_settings'),
      fallback: const ReminderSettings().toJson(),
    );
    final lists = <String, Object?>{
      'audioSortType':
          _preferences.getString('audio_list_sort_type') ?? 'dateDesc',
      ...CollectionListPreferences(_preferences).captureForSync(),
    };

    return UserPreferencesDocument({
      'appearance': appearance,
      'learning': learning,
      'playback': playback,
      'practice': practice,
      'review': review,
      'dictionary': dictionary,
      'reminders': reminders,
      'lists': lists,
    });
  }

  /// 把云端快照写回本地偏好存储。调用方随后刷新 Provider 内存状态。
  Future<void> apply(UserPreferencesDocument document) async {
    final groups = document.preferences;
    final appearance = _group(groups, 'appearance');
    await _writeString('theme_mode', appearance['themeMode'], 'system');
    await _writeString('locale', appearance['locale'], 'system');
    await _writeString(
      'native_language',
      appearance['nativeLanguage'],
      'zh-CN',
    );

    await _applySubtitleTextPrefs(appearance);

    final learning = _group(groups, 'learning');
    final shareDate = learning[dailyShareDateField];
    if (shareDate is String && isValidPreferenceDate(shareDate)) {
      await _preferences.setString(dailyShareDateKey, shareDate);
    } else {
      await _preferences.remove(dailyShareDateKey);
    }
    // 云端缺失或非法时回退到本地解析结果（含引导页答案），而不是写死默认值，
    // 避免老版本文档同步时覆盖用户已在引导页选过的目标。
    final dailyGoalMinutes = learning['dailyGoalMinutes'];
    await _preferences.setInt(
      LearningSettingsKeys.dailyGoalMinutes,
      dailyGoalMinutes is int
          ? dailyGoalMinutes.clamp(
              LearningSettings.dailyGoalMinutesMin,
              LearningSettings.dailyGoalMinutesMax,
            )
          : LearningSettings.resolveDailyGoalMinutes(_preferences),
    );
    for (final entry in _learningDefaults.entries) {
      await _writeBool(
        entry.key,
        learning[_learningFieldName(entry.key)],
        entry.value,
      );
    }
    for (final key in _explicitOnlyLearningKeys) {
      final value = learning[_learningFieldName(key)];
      if (value is bool) {
        await _preferences.setBool(key, value);
      } else {
        await _preferences.remove(key);
      }
    }
    for (final entry in _promptMarkerFieldNames.entries) {
      await _markShownIfTrue(entry.key, learning[entry.value]);
    }
    // 云端没有记录时保留本机记录：登录前体验过的用户不需要再体验一次。
    final guidedLesson = learning[_guidedLessonCompletedField];
    if (guidedLesson is bool) {
      await _preferences.setBool(GuidedLessonStore.completedKey, guidedLesson);
    }

    final playback = _group(groups, 'playback');
    await _writeBool(
      'skip_silence_enabled',
      playback['skipSilenceEnabled'],
      true,
    );
    await _writeInt(
      'silence_threshold_seconds',
      playback['silenceThresholdSeconds'],
      2,
      minimum: 1,
      maximum: 10,
    );
    await _writeBool(
      'word_highlight_enabled',
      playback['wordHighlightEnabled'],
      true,
    );
    await _writeBool(
      'resume_from_sentence_start_enabled',
      playback['resumeFromSentenceStartEnabled'],
      false,
    );
    await _writeBool(
      'ai_transcription_auto_merge_enabled',
      playback['aiTranscriptionAutoMergeEnabled'],
      false,
    );

    for (final entry in _playGapBoolKeys.entries) {
      final value = playback[entry.key];
      if (value is bool) {
        await _preferences.setBool(entry.value, value);
      } else {
        await _preferences.remove(entry.value);
      }
    }
    final senseGroupSpeed = playback[_senseGroupPlaybackSpeedField];
    if (senseGroupSpeed is num) {
      await _preferences.setDouble(
        senseGroupPlaybackSpeedKey,
        snapSenseGroupPlaybackSpeed(senseGroupSpeed.toDouble()),
      );
    } else {
      await _preferences.remove(senseGroupPlaybackSpeedKey);
    }

    final practice = _group(groups, 'practice');
    for (final entry in _practiceKeys.entries) {
      await _writeJsonObject(entry.value, practice[entry.key]);
    }

    final review = _group(groups, 'review');
    final bookmarkReview = review['bookmark'];
    if (bookmarkReview is Map) {
      await _writeJsonObject(_bookmarkReviewKey, bookmarkReview);
    } else {
      await _preferences.remove(_bookmarkReviewKey);
    }
    await _writeJsonObject(
      'favorite_review_settings_v1',
      review['favorites'],
      fallback: const FavoriteReviewSettings().toJson(),
    );
    await _writeJsonObject(
      'dictionary_settings',
      groups['dictionary'],
      fallback: DictionarySettings().toJson(),
    );
    await _writeJsonObject(
      'reminder_settings',
      groups['reminders'],
      fallback: const ReminderSettings().toJson(),
    );
    final lists = _group(groups, 'lists');
    await _writeString(
      'audio_list_sort_type',
      lists['audioSortType'],
      'dateDesc',
    );
    await CollectionListPreferences(_preferences).applyFromSync(lists);
  }

  static const _learningFieldNames = <String, String>{
    LearningSettingsKeys.autoSkipRetell: 'autoSkipRetell',
    LearningSettingsKeys.autoExpandCachedAnnotation:
        'autoExpandCachedAnnotation',
    LearningSettingsKeys.autoShowAiExplanation: 'autoShowAiExplanation',
    LearningSettingsKeys.autoShowAiAnalysis: 'autoShowAiAnalysis',
    LearningSettingsKeys.autoShowAiTranslation: 'autoShowAiTranslation',
    LearningSettingsKeys.autoShowAiSenseGroups: 'autoShowAiSenseGroups',
    LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion:
        'autoPlayRetellRecordingAfterCompletion',
    LearningSettingsKeys.autoPlayListenAndRepeatRecording:
        'autoPlayListenAndRepeatRecording',
    LearningSettingsKeys.showStudyRecommendation: 'showStudyRecommendation',
    LearningSettingsKeys.showWeeklyStudyChart: 'showWeeklyStudyChart',
    LearningSettingsKeys.showPlaybackSpeedButton: 'showPlaybackSpeedButton',
    LearningSettingsKeys.autoSaveOnUnclear: 'autoFavoriteOnCantUnderstand',
    LearningSettingsKeys.autoShowDailyShare: 'autoShowDailyShare',
  };

  static String _learningFieldName(String storageKey) =>
      _learningFieldNames[storageKey] ?? storageKey;

  static Map<String, Object?> _group(Map<String, Object?> groups, String name) {
    final value = groups[name];
    return value is Map ? _toStringObjectMap(value) : <String, Object?>{};
  }

  static Map<String, Object?> _readJsonObject(
    String? raw, {
    Map<String, Object?> fallback = const {},
  }) {
    if (raw == null) return Map<String, Object?>.from(fallback);
    try {
      final value = jsonDecode(raw);
      if (value is Map) return _toStringObjectMap(value);
    } on FormatException {
      // 损坏的单项偏好回退该项默认值，不影响其它设置同步。
    }
    return Map<String, Object?>.from(fallback);
  }

  static Map<String, Object?> _toStringObjectMap(Map source) {
    final result = <String, Object?>{};
    for (final entry in source.entries) {
      final key = entry.key;
      if (key is String) result[key] = entry.value;
    }
    return result;
  }

  /// 一次性标记只能单向前进：云端 true 才落盘，false 与缺失都不清除本地 true。
  Future<void> _markShownIfTrue(String key, Object? value) async {
    if (value != true) return;
    await _preferences.setBool(key, true);
  }

  Future<void> _writeString(String key, Object? value, String fallback) async {
    await _preferences.setString(key, value is String ? value : fallback);
  }

  Future<void> _writeBool(String key, Object? value, bool fallback) async {
    await _preferences.setBool(key, value is bool ? value : fallback);
  }

  Future<void> _writeInt(
    String key,
    Object? value,
    int fallback, {
    required int minimum,
    required int maximum,
  }) async {
    final number = value is int ? value : fallback;
    await _preferences.setInt(key, number.clamp(minimum, maximum));
  }

  /// 字号与粗细的云端值非法或缺失时保留本地值：老版本客户端不写这两个字段，
  /// 不能把用户已调好的字号重置为默认。合法值仍按档位吸附后写入。
  Future<void> _applySubtitleTextPrefs(Map<String, Object?> appearance) async {
    final fontSizePercent = appearance['subtitleFontSizePercent'];
    if (fontSizePercent is num) {
      await _preferences.setInt(
        subtitleFontSizePercentKey,
        snapSubtitleFontSizePercent(fontSizePercent.round()),
      );
    }
    final fontWeightPercent = appearance['subtitleFontWeightPercent'];
    if (fontWeightPercent is num) {
      await _preferences.setInt(
        subtitleFontWeightPercentKey,
        snapSubtitleFontWeightPercent(fontWeightPercent.round()),
      );
    }
  }

  Future<void> _writeJsonObject(
    String key,
    Object? value, {
    Map<String, Object?> fallback = const {},
  }) async {
    final object = value is Map ? _toStringObjectMap(value) : fallback;
    await _preferences.setString(key, jsonEncode(object));
  }
}
