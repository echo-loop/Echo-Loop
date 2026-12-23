/// 学习设置 Provider
///
/// 全局控制学习流程偏好，包括自动跳过复述、缓存讲解展开，以及复述完成
/// 后是否自动播放本次录音、是否计算复述评级。
///
/// 采用手动 Notifier 模式（不走 riverpod_generator），对齐
/// [lib/features/onboarding_survey/providers/onboarding_survey_provider.dart]。
/// `build()` 从 [initialLearningSettingsProvider] 同步读 SP 注入的快照，
/// 避免 router redirect / 学习计划页 initState 在异步加载完成前拿不到状态。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../utils/provider_override_error.dart';

import 'package:shared_preferences/shared_preferences.dart';

import '../features/onboarding_survey/data/onboarding_survey_storage.dart'
    show OnboardingSurveyKeys;
import '../features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../features/remote_config/remote_config_providers.dart'
    show remoteLearningDefaultsProvider;
import '../features/remote_config/remote_default_settings.dart';
import '../services/app_logger.dart';
import '../features/user_preferences/domain/user_preferences_sync_events.dart';

export '../features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;

/// 同步从 SP 预读的学习设置初值，由 main() 通过 override 注入。
///
/// 未 override 时抛出，强制启动期显式注入。
final initialLearningSettingsProvider = Provider<LearningSettings>((ref) {
  throw UnimplementedError(
    'initialLearningSettingsProvider must be overridden in main()',
  );
});

/// 学习设置 SP key 常量。
abstract final class LearningSettingsKeys {
  static const autoSkipRetell = 'learning_auto_skip_retell';
  static const autoExpandCachedAnnotation =
      'learning_auto_expand_cached_annotation';
  static const autoShowAiExplanation = 'learning_auto_show_ai_explanation';
  static const autoShowAiAnalysis = 'learning_auto_show_ai_analysis';
  static const autoShowAiTranslation = 'learning_auto_show_ai_translation';
  static const autoShowAiSenseGroups = 'learning_auto_show_ai_sense_groups';
  static const autoPlayRetellRecordingAfterCompletion =
      'learning_auto_play_retell_recording_after_completion';
  static const retellAutoPlaybackPromptShown =
      'learning_retell_auto_playback_prompt_shown';
  static const autoPlayListenAndRepeatRecording =
      'learning_auto_play_listen_and_repeat_recording';
  static const listenAndRepeatAutoPlaybackPromptShown =
      'learning_listen_and_repeat_auto_playback_prompt_shown';
  static const pdfExportReminderShown = 'learning_pdf_export_reminder_shown';
  static const showStudyRecommendation = 'learning_show_study_recommendation';
  static const showWeeklyStudyChart = 'learning_show_weekly_study_chart';
  static const showPlaybackSpeedButton = 'learning_show_playback_speed_button';
  static const autoSaveOnUnclear = 'learning_auto_favorite_on_cant_understand';
  static const unclearAutoSaveReminderShown =
      'learning_unclear_auto_save_reminder_shown';
  static const podcastTranscriptReminderShown =
      'learning_podcast_transcript_reminder_shown';
  static const dailyGoalMinutes = 'learning_daily_goal_minutes';
  static const autoShowDailyShare = 'learning_auto_show_daily_share';

  /// 历史 SP key，启动期会被清理。
  static const legacyOfflineAsrEnabled = 'offline_asr_enabled';
  static const legacyRetellEnabled = 'learning_retell_enabled';
  static const legacySetupChoiceMadeAtMs = 'retell_setup_choice_at_ms';
}

/// 学习设置不可变值对象。
class LearningSettings {
  /// 每日学习目标的默认分钟数。老用户未答过引导页 Q2 时使用，
  /// 也是打卡首次成功时用户感知到该功能的初始值。
  static const defaultDailyGoalMinutes = 10;

  /// 设置页可选的每日目标档位（分钟）。
  static const dailyGoalMinutesOptions = [5, 10, 15, 20, 30, 45, 60, 90, 120];

  /// 云端或本地读到的目标分钟数允许范围。比设置页档位更宽，
  /// 以便未来新增档位时旧客户端不会把新值误判为非法而回退默认值。
  static const dailyGoalMinutesMin = 1;
  static const dailyGoalMinutesMax = 720;

  /// 每日学习目标分钟数（参与跨设备同步）。
  final int dailyGoalMinutes;

  /// 是否自动显示今日一刻（默认开启，仅保存于当前设备）。
  final bool autoShowDailyShare;

  /// 是否自动跳过复述（默认 false）。
  final bool autoSkipRetell;

  /// 是否自动展开缓存的解析/翻译/意群（默认 true）。
  final bool autoExpandCachedAnnotation;

  /// 是否自动显示 AI 讲解（默认 true）。
  final bool autoShowAiExplanation;

  /// 是否自动显示句子解析（默认 false）。
  final bool autoShowAiAnalysis;

  /// 是否自动显示句子翻译（默认 true）。
  final bool autoShowAiTranslation;

  /// 是否自动显示意群分割（默认 false）。
  final bool autoShowAiSenseGroups;

  /// 复述完成后是否自动播放用户录音（默认 false）。
  final bool autoPlayRetellRecordingAfterCompletion;

  /// 是否已经展示过复述录音自动回放的首次提示（默认 false）。
  final bool retellAutoPlaybackPromptShown;

  /// 跟读完成后是否自动播放用户录音（默认 false）。
  final bool autoPlayListenAndRepeatRecording;

  /// 是否已经展示过跟读录音自动回放的首次提示（默认 false）。
  final bool listenAndRepeatAutoPlaybackPromptShown;

  /// 是否已经展示过首次导出 PDF 的补充复习材料提醒（默认 false）。
  final bool pdfExportReminderShown;

  /// 是否在学习页展示「为你推荐」卡片（默认 true）。
  final bool showStudyRecommendation;

  /// 是否在学习页展示本周学习时长柱状图（默认 true）。
  final bool showWeeklyStudyChart;

  /// 是否在学习任务的播放控制区显示倍速调节按钮（默认 true）。
  final bool showPlaybackSpeedButton;

  /// 精听点击「听不太懂」时是否自动收藏当前句（默认 true）。
  final bool autoSaveOnUnclear;

  /// 是否已弹过「听不太懂自动收藏」说明弹窗（默认 false，参与跨设备同步）。
  final bool unclearAutoSaveReminderShown;

  /// 是否已弹过「播客字幕可能不准确」提醒（默认 false，参与跨设备同步）。
  final bool podcastTranscriptReminderShown;

  const LearningSettings({
    this.dailyGoalMinutes = defaultDailyGoalMinutes,
    this.autoShowDailyShare = true,
    this.autoSkipRetell = false,
    this.autoExpandCachedAnnotation = true,
    this.autoShowAiExplanation = true,
    this.autoShowAiAnalysis = false,
    this.autoShowAiTranslation = true,
    this.autoShowAiSenseGroups = false,
    this.autoPlayRetellRecordingAfterCompletion = false,
    this.retellAutoPlaybackPromptShown = false,
    this.autoPlayListenAndRepeatRecording = false,
    this.listenAndRepeatAutoPlaybackPromptShown = false,
    this.pdfExportReminderShown = false,
    this.showStudyRecommendation = true,
    this.showWeeklyStudyChart = true,
    this.showPlaybackSpeedButton = true,
    this.autoSaveOnUnclear = true,
    this.unclearAutoSaveReminderShown = false,
    this.podcastTranscriptReminderShown = false,
  });

  /// 同步从 [SharedPreferences] 派生当前状态，用于启动期 override 注入。
  ///
  /// 用户没有主动设置过的选项使用 [defaults]（远程配置下发的默认值）。
  factory LearningSettings.fromPrefsSync(
    SharedPreferences prefs, {
    RemoteLearningDefaults defaults = RemoteLearningDefaults.builtIn,
  }) {
    return LearningSettings(
      dailyGoalMinutes: resolveDailyGoalMinutes(prefs),
      autoShowDailyShare:
          prefs.getBool(LearningSettingsKeys.autoShowDailyShare) ??
          defaults.autoShowDailyShare,
      autoSkipRetell:
          prefs.getBool(LearningSettingsKeys.autoSkipRetell) ?? false,
      autoExpandCachedAnnotation:
          prefs.getBool(LearningSettingsKeys.autoExpandCachedAnnotation) ??
          true,
      autoShowAiExplanation:
          prefs.getBool(LearningSettingsKeys.autoShowAiExplanation) ??
          defaults.autoShowAiExplanation,
      autoShowAiAnalysis:
          prefs.getBool(LearningSettingsKeys.autoShowAiAnalysis) ??
          defaults.autoShowAiAnalysis,
      autoShowAiTranslation:
          prefs.getBool(LearningSettingsKeys.autoShowAiTranslation) ??
          defaults.autoShowAiTranslation,
      autoShowAiSenseGroups:
          prefs.getBool(LearningSettingsKeys.autoShowAiSenseGroups) ??
          defaults.autoShowAiSenseGroups,
      autoPlayRetellRecordingAfterCompletion:
          prefs.getBool(
            LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion,
          ) ??
          false,
      retellAutoPlaybackPromptShown:
          prefs.getBool(LearningSettingsKeys.retellAutoPlaybackPromptShown) ??
          false,
      autoPlayListenAndRepeatRecording:
          prefs.getBool(
            LearningSettingsKeys.autoPlayListenAndRepeatRecording,
          ) ??
          false,
      listenAndRepeatAutoPlaybackPromptShown:
          prefs.getBool(
            LearningSettingsKeys.listenAndRepeatAutoPlaybackPromptShown,
          ) ??
          false,
      pdfExportReminderShown:
          prefs.getBool(LearningSettingsKeys.pdfExportReminderShown) ?? false,
      showStudyRecommendation:
          prefs.getBool(LearningSettingsKeys.showStudyRecommendation) ??
          defaults.showStudyRecommendation,
      showWeeklyStudyChart:
          prefs.getBool(LearningSettingsKeys.showWeeklyStudyChart) ?? true,
      showPlaybackSpeedButton:
          prefs.getBool(LearningSettingsKeys.showPlaybackSpeedButton) ?? true,
      autoSaveOnUnclear:
          prefs.getBool(LearningSettingsKeys.autoSaveOnUnclear) ??
          defaults.autoSaveOnUnclear,
      unclearAutoSaveReminderShown:
          prefs.getBool(LearningSettingsKeys.unclearAutoSaveReminderShown) ??
          false,
      podcastTranscriptReminderShown:
          prefs.getBool(LearningSettingsKeys.podcastTranscriptReminderShown) ??
          false,
    );
  }

  /// 读取每日目标分钟数。
  ///
  /// 优先取本功能自己的 key；没有时继承引导页 Q2 答案（`5/10/20/30`，
  /// 「不固定」等非数字答案忽略），让已答过问卷的用户保持其选择。
  /// 两者都没有时返回 [defaultDailyGoalMinutes]。
  static int resolveDailyGoalMinutes(SharedPreferences prefs) {
    final stored = prefs.getInt(LearningSettingsKeys.dailyGoalMinutes);
    if (_isValidDailyGoalMinutes(stored)) return stored!;

    final onboardingRaw = prefs.getString(OnboardingSurveyKeys.dailyMinutes);
    final onboardingMinutes = onboardingRaw == null
        ? null
        : int.tryParse(onboardingRaw);
    if (_isValidDailyGoalMinutes(onboardingMinutes)) return onboardingMinutes!;

    return defaultDailyGoalMinutes;
  }

  /// 跟读录音完成后是否需要先回听：已开启自动回放，或尚未询问过用户。
  bool get shouldReviewListenAndRepeatRecording =>
      autoPlayListenAndRepeatRecording || !listenAndRepeatAutoPlaybackPromptShown;

  static bool _isValidDailyGoalMinutes(int? minutes) =>
      minutes != null &&
      minutes >= dailyGoalMinutesMin &&
      minutes <= dailyGoalMinutesMax;

  LearningSettings copyWith({
    int? dailyGoalMinutes,
    bool? autoShowDailyShare,
    bool? autoSkipRetell,
    bool? autoExpandCachedAnnotation,
    bool? autoShowAiExplanation,
    bool? autoShowAiAnalysis,
    bool? autoShowAiTranslation,
    bool? autoShowAiSenseGroups,
    bool? autoPlayRetellRecordingAfterCompletion,
    bool? retellAutoPlaybackPromptShown,
    bool? autoPlayListenAndRepeatRecording,
    bool? listenAndRepeatAutoPlaybackPromptShown,
    bool? pdfExportReminderShown,
    bool? showStudyRecommendation,
    bool? showWeeklyStudyChart,
    bool? showPlaybackSpeedButton,
    bool? autoSaveOnUnclear,
    bool? unclearAutoSaveReminderShown,
    bool? podcastTranscriptReminderShown,
  }) {
    return LearningSettings(
      dailyGoalMinutes: dailyGoalMinutes ?? this.dailyGoalMinutes,
      autoShowDailyShare: autoShowDailyShare ?? this.autoShowDailyShare,
      autoSkipRetell: autoSkipRetell ?? this.autoSkipRetell,
      autoExpandCachedAnnotation:
          autoExpandCachedAnnotation ?? this.autoExpandCachedAnnotation,
      autoShowAiExplanation:
          autoShowAiExplanation ?? this.autoShowAiExplanation,
      autoShowAiAnalysis: autoShowAiAnalysis ?? this.autoShowAiAnalysis,
      autoShowAiTranslation:
          autoShowAiTranslation ?? this.autoShowAiTranslation,
      autoShowAiSenseGroups:
          autoShowAiSenseGroups ?? this.autoShowAiSenseGroups,
      autoPlayRetellRecordingAfterCompletion:
          autoPlayRetellRecordingAfterCompletion ??
          this.autoPlayRetellRecordingAfterCompletion,
      retellAutoPlaybackPromptShown:
          retellAutoPlaybackPromptShown ?? this.retellAutoPlaybackPromptShown,
      autoPlayListenAndRepeatRecording:
          autoPlayListenAndRepeatRecording ??
          this.autoPlayListenAndRepeatRecording,
      listenAndRepeatAutoPlaybackPromptShown:
          listenAndRepeatAutoPlaybackPromptShown ??
          this.listenAndRepeatAutoPlaybackPromptShown,
      pdfExportReminderShown:
          pdfExportReminderShown ?? this.pdfExportReminderShown,
      showStudyRecommendation:
          showStudyRecommendation ?? this.showStudyRecommendation,
      showWeeklyStudyChart: showWeeklyStudyChart ?? this.showWeeklyStudyChart,
      showPlaybackSpeedButton:
          showPlaybackSpeedButton ?? this.showPlaybackSpeedButton,
      autoSaveOnUnclear: autoSaveOnUnclear ?? this.autoSaveOnUnclear,
      unclearAutoSaveReminderShown:
          unclearAutoSaveReminderShown ?? this.unclearAutoSaveReminderShown,
      podcastTranscriptReminderShown:
          podcastTranscriptReminderShown ?? this.podcastTranscriptReminderShown,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LearningSettings &&
          runtimeType == other.runtimeType &&
          dailyGoalMinutes == other.dailyGoalMinutes &&
          autoShowDailyShare == other.autoShowDailyShare &&
          autoSkipRetell == other.autoSkipRetell &&
          autoExpandCachedAnnotation == other.autoExpandCachedAnnotation &&
          autoShowAiExplanation == other.autoShowAiExplanation &&
          autoShowAiAnalysis == other.autoShowAiAnalysis &&
          autoShowAiTranslation == other.autoShowAiTranslation &&
          autoShowAiSenseGroups == other.autoShowAiSenseGroups &&
          autoPlayRetellRecordingAfterCompletion ==
              other.autoPlayRetellRecordingAfterCompletion &&
          retellAutoPlaybackPromptShown ==
              other.retellAutoPlaybackPromptShown &&
          autoPlayListenAndRepeatRecording ==
              other.autoPlayListenAndRepeatRecording &&
          listenAndRepeatAutoPlaybackPromptShown ==
              other.listenAndRepeatAutoPlaybackPromptShown &&
          pdfExportReminderShown == other.pdfExportReminderShown &&
          showStudyRecommendation == other.showStudyRecommendation &&
          showWeeklyStudyChart == other.showWeeklyStudyChart &&
          showPlaybackSpeedButton == other.showPlaybackSpeedButton &&
          autoSaveOnUnclear == other.autoSaveOnUnclear &&
          unclearAutoSaveReminderShown == other.unclearAutoSaveReminderShown &&
          podcastTranscriptReminderShown ==
              other.podcastTranscriptReminderShown;

  @override
  int get hashCode => Object.hash(
    dailyGoalMinutes,
    autoShowDailyShare,
    autoSkipRetell,
    autoExpandCachedAnnotation,
    autoShowAiExplanation,
    autoShowAiAnalysis,
    autoShowAiTranslation,
    autoShowAiSenseGroups,
    autoPlayRetellRecordingAfterCompletion,
    retellAutoPlaybackPromptShown,
    autoPlayListenAndRepeatRecording,
    listenAndRepeatAutoPlaybackPromptShown,
    pdfExportReminderShown,
    showStudyRecommendation,
    showWeeklyStudyChart,
    showPlaybackSpeedButton,
    autoSaveOnUnclear,
    unclearAutoSaveReminderShown,
    podcastTranscriptReminderShown,
  );
}

/// 学习设置 Notifier。
///
/// 单向数据流：[setAutoSkipRetell] 仅写自己的 state + SP；progress 端通过
/// `ref.listen(learningSettingsProvider)` 监听变化触发 reconcile（包括
/// false→true 时对所有 progress 跑一次自动跳过扫描）。**不**在此 Notifier 内
/// 反向 read progress notifier 避免双向耦合。
class LearningSettingsNotifier extends Notifier<LearningSettings> {
  @override
  LearningSettings build() {
    // 远程默认值变化时从偏好重建：用户设置过的选项不变，其余采用新默认值。
    final defaults = ref.watch(remoteLearningDefaultsProvider);
    try {
      return LearningSettings.fromPrefsSync(
        ref.read(sharedPreferencesProvider),
        defaults: defaults,
      );
    } catch (error) {
      if (!isProviderNotOverriddenError(error)) rethrow;
      return ref.read(initialLearningSettingsProvider);
    }
  }

  /// 从当前 [SharedPreferences] 重新读取全部学习设置并刷新 state。
  ///
  /// 启动后 [build] 仅读一次冻结快照（[initialLearningSettingsProvider]），
  /// 此后只靠各 setter 维护内存状态。当外部直接改动了 SP（如开发者偏好设置页
  /// 删除/修改某个 key）时，需调用此方法回灌内存，否则运行中的状态会与持久化层
  /// 不一致。SP 为全局单例，外部改动已即时生效，这里直接重读即可。
  void reloadFromPrefs() {
    final prefs = ref.read(sharedPreferencesProvider);
    state = LearningSettings.fromPrefsSync(
      prefs,
      defaults: ref.read(remoteLearningDefaultsProvider),
    );
  }

  /// 切换 autoExpandCachedAnnotation，写 SP + 更新 state。
  Future<void> setAutoExpandCachedAnnotation(bool enabled) async {
    if (state.autoExpandCachedAnnotation == enabled) return;
    state = state.copyWith(autoExpandCachedAnnotation: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.autoExpandCachedAnnotation,
        enabled,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'setAutoExpandCachedAnnotation 写 SP 失败: $e',
      );
    }
  }

  /// 切换自动显示 AI 讲解总开关，写 SP + 更新 state。
  Future<void> setAutoShowAiExplanation(bool enabled) async {
    if (state.autoShowAiExplanation == enabled) return;
    state = state.copyWith(autoShowAiExplanation: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.autoShowAiExplanation, enabled);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setAutoShowAiExplanation 写 SP 失败: $e');
    }
  }

  /// 切换自动显示解析，写 SP + 更新 state。
  Future<void> setAutoShowAiAnalysis(bool enabled) async {
    if (state.autoShowAiAnalysis == enabled) return;
    state = state.copyWith(autoShowAiAnalysis: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.autoShowAiAnalysis, enabled);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setAutoShowAiAnalysis 写 SP 失败: $e');
    }
  }

  /// 切换自动显示翻译，写 SP + 更新 state。
  Future<void> setAutoShowAiTranslation(bool enabled) async {
    if (state.autoShowAiTranslation == enabled) return;
    state = state.copyWith(autoShowAiTranslation: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.autoShowAiTranslation, enabled);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setAutoShowAiTranslation 写 SP 失败: $e');
    }
  }

  /// 切换自动显示意群分割，写 SP + 更新 state。
  Future<void> setAutoShowAiSenseGroups(bool enabled) async {
    if (state.autoShowAiSenseGroups == enabled) return;
    state = state.copyWith(autoShowAiSenseGroups: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.autoShowAiSenseGroups, enabled);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setAutoShowAiSenseGroups 写 SP 失败: $e');
    }
  }

  /// 切换复述完成后自动播放录音，写 SP + 更新 state。
  Future<void> setAutoPlayRetellRecordingAfterCompletion(bool enabled) async {
    if (state.autoPlayRetellRecordingAfterCompletion == enabled) return;
    state = state.copyWith(autoPlayRetellRecordingAfterCompletion: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion,
        enabled,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'setAutoPlayRetellRecordingAfterCompletion 写 SP 失败: $e',
      );
    }
  }

  /// 标记复述自动回放首次提示已展示。
  Future<void> markRetellAutoPlaybackPromptShown() async {
    if (state.retellAutoPlaybackPromptShown) return;
    state = state.copyWith(retellAutoPlaybackPromptShown: true);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.retellAutoPlaybackPromptShown,
        true,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'markRetellAutoPlaybackPromptShown 写 SP 失败: $e',
      );
    }
  }

  /// 切换跟读完成后自动播放录音，写 SP + 更新 state。
  Future<void> setAutoPlayListenAndRepeatRecording(bool enabled) async {
    if (state.autoPlayListenAndRepeatRecording == enabled) return;
    state = state.copyWith(autoPlayListenAndRepeatRecording: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.autoPlayListenAndRepeatRecording,
        enabled,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'setAutoPlayListenAndRepeatRecording 写 SP 失败: $e',
      );
    }
  }

  /// 标记跟读自动回放首次提示已展示。
  Future<void> markListenAndRepeatAutoPlaybackPromptShown() async {
    if (state.listenAndRepeatAutoPlaybackPromptShown) return;
    state = state.copyWith(listenAndRepeatAutoPlaybackPromptShown: true);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.listenAndRepeatAutoPlaybackPromptShown,
        true,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'markListenAndRepeatAutoPlaybackPromptShown 写 SP 失败: $e',
      );
    }
  }

  /// 标记首次导出 PDF 的补充复习材料提醒已展示。
  Future<void> markPdfExportReminderShown() async {
    if (state.pdfExportReminderShown) return;
    state = state.copyWith(pdfExportReminderShown: true);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.pdfExportReminderShown, true);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'markPdfExportReminderShown 写 SP 失败: $e',
      );
    }
  }

  /// 标记「听不太懂自动收藏」说明弹窗已展示。
  ///
  /// 参与跨设备同步，多设备上只提醒一次。
  Future<void> markUnclearAutoSaveReminderShown() async {
    if (state.unclearAutoSaveReminderShown) return;
    state = state.copyWith(unclearAutoSaveReminderShown: true);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.unclearAutoSaveReminderShown,
        true,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'markUnclearAutoSaveReminderShown 写 SP 失败: $e',
      );
    }
  }

  /// 标记「播客字幕可能不准确」提醒已展示。
  ///
  /// 参与跨设备同步，多设备上只提醒一次。
  Future<void> markPodcastTranscriptReminderShown() async {
    if (state.podcastTranscriptReminderShown) return;
    state = state.copyWith(podcastTranscriptReminderShown: true);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.podcastTranscriptReminderShown,
        true,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'markPodcastTranscriptReminderShown 写 SP 失败: $e',
      );
    }
  }

  /// 设置每日学习目标分钟数，写 SP + 更新 state。
  ///
  /// 只接受设置页档位；档位外的值属于调用方错误，直接抛出而非静默忽略。
  ///
  /// 不做「同值不写入」短路：state 可能已由引导页答案回退得到同一数值，
  /// 此时必须真正写入 SP，才能把引导页答案固化为学习设置自身的值。
  Future<void> setDailyGoalMinutes(int minutes) async {
    if (!LearningSettings.dailyGoalMinutesOptions.contains(minutes)) {
      throw ArgumentError.value(minutes, 'minutes', '必须是设置页提供的每日目标档位');
    }
    state = state.copyWith(dailyGoalMinutes: minutes);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setInt(LearningSettingsKeys.dailyGoalMinutes, minutes);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setDailyGoalMinutes 写 SP 失败: $e');
    }
  }

  /// 切换学习页「为你推荐」卡片显示，写 SP + 更新 state。
  Future<void> setShowStudyRecommendation(bool enabled) async {
    if (state.showStudyRecommendation == enabled) return;
    state = state.copyWith(showStudyRecommendation: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.showStudyRecommendation,
        enabled,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'setShowStudyRecommendation 写 SP 失败: $e',
      );
    }
  }

  /// 切换今日一刻自动弹出开关，参与跨设备同步。
  Future<void> setAutoShowDailyShare(bool enabled) async {
    if (state.autoShowDailyShare == enabled) return;
    final prefs = ref.read(sharedPreferencesProvider);
    final saved = await prefs.setBool(
      LearningSettingsKeys.autoShowDailyShare,
      enabled,
    );
    if (!saved) throw StateError('保存今日一刻自动显示设置失败');
    if (!ref.mounted) return;
    state = state.copyWith(autoShowDailyShare: enabled);
    userPreferencesSyncEvents.notifyLocalChange();
  }

  /// 切换学习页「本周学习时长」柱状图显示，写 SP + 更新 state。
  Future<void> setShowWeeklyStudyChart(bool enabled) async {
    if (state.showWeeklyStudyChart == enabled) return;
    state = state.copyWith(showWeeklyStudyChart: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.showWeeklyStudyChart, enabled);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setShowWeeklyStudyChart 写 SP 失败: $e');
    }
  }

  /// 切换精听播放按钮两侧的变速快捷按钮显示，写 SP + 更新 state。
  Future<void> setShowPlaybackSpeedButton(bool enabled) async {
    if (state.showPlaybackSpeedButton == enabled) return;
    state = state.copyWith(showPlaybackSpeedButton: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(
        LearningSettingsKeys.showPlaybackSpeedButton,
        enabled,
      );
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log(
        'LearningSettings',
        'setShowPlaybackSpeedButton 写 SP 失败: $e',
      );
    }
  }

  /// 切换精听「听不太懂」自动收藏，写 SP + 更新 state。
  Future<void> setAutoSaveOnUnclear(bool enabled) async {
    if (state.autoSaveOnUnclear == enabled) return;
    state = state.copyWith(autoSaveOnUnclear: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.autoSaveOnUnclear, enabled);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setAutoSaveOnUnclear 写 SP 失败: $e');
    }
  }

  /// 切换 autoSkipRetell，写 SP + 更新 state。
  ///
  /// 调用方负责埋点（不同 source 需要不同的 source 参数）。
  Future<void> setAutoSkipRetell(bool enabled) async {
    if (state.autoSkipRetell == enabled) return;
    state = state.copyWith(autoSkipRetell: enabled);
    try {
      final prefs = ref.read(sharedPreferencesProvider);
      await prefs.setBool(LearningSettingsKeys.autoSkipRetell, enabled);
      userPreferencesSyncEvents.notifyLocalChange();
    } catch (e) {
      AppLogger.log('LearningSettings', 'setAutoSkipRetell 写 SP 失败: $e');
    }
  }
}

/// 学习设置 Provider 入口。
final learningSettingsProvider =
    NotifierProvider<LearningSettingsNotifier, LearningSettings>(
      LearningSettingsNotifier.new,
    );

/// 启动期 best-effort 清理历史 SP key（开发期数据卫生）。
///
/// 老 key `offline_asr_enabled` / `learning_retell_enabled` /
/// `retell_setup_choice_at_ms` 已不再读，
/// 但仍可能残留在用户手机上。这里幂等地移除以避免长期垃圾。
Future<void> cleanupLegacyLearningSettingsKeys(SharedPreferences prefs) async {
  for (final key in [
    LearningSettingsKeys.legacyOfflineAsrEnabled,
    LearningSettingsKeys.legacyRetellEnabled,
    LearningSettingsKeys.legacySetupChoiceMadeAtMs,
  ]) {
    if (prefs.containsKey(key)) {
      try {
        await prefs.remove(key);
      } catch (e) {
        AppLogger.log('LearningSettings', 'cleanupLegacy 删 $key 失败: $e');
      }
    }
  }
}
