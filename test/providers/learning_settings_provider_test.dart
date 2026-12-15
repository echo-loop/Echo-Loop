/// LearningSettings Provider 单元测试
///
/// 覆盖：
/// - 默认值（autoSkipRetell=false，自动回听=false，复述评级=true，首次提示=false）
/// - SP 同步预读注入正确
/// - setAutoSkipRetell 写 SP + 状态更新
/// - cleanupLegacyLearningSettingsKeys 清理旧 SP key
/// - copyWith / == / hashCode
library;

import 'package:echo_loop/features/onboarding_survey/data/onboarding_survey_storage.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  ProviderContainer makeContainer(SharedPreferences prefs) {
    return ProviderContainer(
      overrides: dedupeOverrides([
        sharedPreferencesProvider.overrideWithValue(prefs),
        initialLearningSettingsProvider.overrideWithValue(
          LearningSettings.fromPrefsSync(prefs),
        ),
      ]),
    );
  }

  test('今日一刻默认开启，关闭后跨容器恢复且复制保留设置', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final container = makeContainer(prefs);
    addTearDown(container.dispose);
    expect(container.read(learningSettingsProvider).autoShowDailyShare, isTrue);
    await container
        .read(learningSettingsProvider.notifier)
        .setAutoShowDailyShare(false);
    expect(prefs.getBool(LearningSettingsKeys.autoShowDailyShare), isFalse);
    final restarted = makeContainer(prefs);
    addTearDown(restarted.dispose);
    final settings = restarted.read(learningSettingsProvider);
    expect(settings.autoShowDailyShare, isFalse);
    expect(settings.copyWith(dailyGoalMinutes: 20).autoShowDailyShare, isFalse);
    expect(settings, isNot(settings.copyWith(autoShowDailyShare: true)));
    await restarted
        .read(learningSettingsProvider.notifier)
        .setAutoShowDailyShare(true);
    expect(prefs.getBool(LearningSettingsKeys.autoShowDailyShare), isTrue);
  });

  group('LearningSettings.fromPrefsSync', () {
    test('SP 缺失时返回默认值', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final settings = LearningSettings.fromPrefsSync(prefs);
      expect(settings.autoSkipRetell, isFalse);
      expect(settings.autoShowAiExplanation, isTrue);
      expect(settings.autoShowAiAnalysis, isFalse);
      expect(settings.autoShowAiTranslation, isTrue);
      expect(settings.autoShowAiSenseGroups, isFalse);
      expect(settings.autoPlayRetellRecordingAfterCompletion, isFalse);
      expect(settings.listenAndRepeatRatingEnabled, isTrue);
      expect(settings.retellRatingEnabled, isTrue);
      expect(settings.retellAutoPlaybackPromptShown, isFalse);
      expect(settings.pdfExportReminderShown, isFalse);
    });

    test('SP 已写入时同步返回保存值', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.autoSkipRetell: true,
        LearningSettingsKeys.autoShowAiExplanation: false,
        LearningSettingsKeys.autoShowAiAnalysis: false,
        LearningSettingsKeys.autoShowAiTranslation: false,
        LearningSettingsKeys.autoShowAiSenseGroups: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
        LearningSettingsKeys.listenAndRepeatRatingEnabled: false,
        LearningSettingsKeys.retellRatingEnabled: false,
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.pdfExportReminderShown: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final settings = LearningSettings.fromPrefsSync(prefs);
      expect(settings.autoSkipRetell, isTrue);
      expect(settings.autoShowAiExplanation, isFalse);
      expect(settings.autoShowAiAnalysis, isFalse);
      expect(settings.autoShowAiTranslation, isFalse);
      expect(settings.autoShowAiSenseGroups, isTrue);
      expect(settings.autoPlayRetellRecordingAfterCompletion, isTrue);
      expect(settings.listenAndRepeatRatingEnabled, isFalse);
      expect(settings.retellRatingEnabled, isFalse);
      expect(settings.retellAutoPlaybackPromptShown, isTrue);
      expect(settings.pdfExportReminderShown, isTrue);
    });
  });

  group('每日学习目标', () {
    test('无任何来源时默认 10 分钟', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(LearningSettings.resolveDailyGoalMinutes(prefs), 10);
    });

    test('学习设置 key 缺失时继承引导页 Q2 答案', () async {
      SharedPreferences.setMockInitialValues({
        OnboardingSurveyKeys.dailyMinutes: '20',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(LearningSettings.resolveDailyGoalMinutes(prefs), 20);
    });

    test('学习设置 key 优先于引导页答案', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.dailyGoalMinutes: 45,
        OnboardingSurveyKeys.dailyMinutes: '20',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(LearningSettings.resolveDailyGoalMinutes(prefs), 45);
    });

    test('历史「不固定」答案与越界值回退默认 10 分钟', () async {
      SharedPreferences.setMockInitialValues({
        OnboardingSurveyKeys.dailyMinutes: 'flexible',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(LearningSettings.resolveDailyGoalMinutes(prefs), 10);

      await prefs.setInt(LearningSettingsKeys.dailyGoalMinutes, 0);
      expect(LearningSettings.resolveDailyGoalMinutes(prefs), 10);
    });

    test('setDailyGoalMinutes 写 SP 并更新 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      await container
          .read(learningSettingsProvider.notifier)
          .setDailyGoalMinutes(60);

      expect(container.read(learningSettingsProvider).dailyGoalMinutes, 60);
      expect(prefs.getInt(LearningSettingsKeys.dailyGoalMinutes), 60);
    });

    test('引导页答案回退生效时，相同值仍会固化写入 SP', () async {
      SharedPreferences.setMockInitialValues({
        OnboardingSurveyKeys.dailyMinutes: '20',
      });
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      expect(container.read(learningSettingsProvider).dailyGoalMinutes, 20);
      await container
          .read(learningSettingsProvider.notifier)
          .setDailyGoalMinutes(20);

      expect(prefs.getInt(LearningSettingsKeys.dailyGoalMinutes), 20);
    });

    test('setDailyGoalMinutes 拒绝设置页档位之外的值', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      await expectLater(
        container
            .read(learningSettingsProvider.notifier)
            .setDailyGoalMinutes(7),
        throwsArgumentError,
      );
      expect(prefs.containsKey(LearningSettingsKeys.dailyGoalMinutes), isFalse);
    });
  });

  group('LearningSettingsNotifier', () {
    test('build 返回 initialLearningSettingsProvider 注入值', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.autoSkipRetell: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final settings = container.read(learningSettingsProvider);
      expect(settings.autoSkipRetell, isTrue);
    });

    test('setAutoSkipRetell(true) 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoSkipRetell(true);

      expect(container.read(learningSettingsProvider).autoSkipRetell, isTrue);
      expect(prefs.getBool(LearningSettingsKeys.autoSkipRetell), isTrue);
    });

    test('setAutoSkipRetell(false) 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.autoSkipRetell: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoSkipRetell(false);

      expect(container.read(learningSettingsProvider).autoSkipRetell, isFalse);
      expect(prefs.getBool(LearningSettingsKeys.autoSkipRetell), isFalse);
    });

    test('setAutoSkipRetell 重复设同值不写 SP', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoSkipRetell(false); // 与默认一致
      expect(prefs.containsKey(LearningSettingsKeys.autoSkipRetell), isFalse);
    });

    test('setAutoShowAiExplanation 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoShowAiExplanation(false);

      expect(
        container.read(learningSettingsProvider).autoShowAiExplanation,
        isFalse,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.autoShowAiExplanation),
        isFalse,
      );
    });

    test('setAutoShowAiAnalysis 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.autoShowAiAnalysis: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoShowAiAnalysis(false);

      expect(
        container.read(learningSettingsProvider).autoShowAiAnalysis,
        isFalse,
      );
      expect(prefs.getBool(LearningSettingsKeys.autoShowAiAnalysis), isFalse);
    });

    test('setAutoShowAiTranslation 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoShowAiTranslation(false);

      expect(
        container.read(learningSettingsProvider).autoShowAiTranslation,
        isFalse,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.autoShowAiTranslation),
        isFalse,
      );
    });

    test('setAutoShowAiSenseGroups 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoShowAiSenseGroups(true);

      expect(
        container.read(learningSettingsProvider).autoShowAiSenseGroups,
        isTrue,
      );
      expect(prefs.getBool(LearningSettingsKeys.autoShowAiSenseGroups), isTrue);
    });

    test('setAutoPlayRetellRecordingAfterCompletion 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setAutoPlayRetellRecordingAfterCompletion(true);

      expect(
        container
            .read(learningSettingsProvider)
            .autoPlayRetellRecordingAfterCompletion,
        isTrue,
      );
      expect(
        prefs.getBool(
          LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion,
        ),
        isTrue,
      );
    });

    test('setRetellRatingEnabled 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setRetellRatingEnabled(false);

      expect(
        container.read(learningSettingsProvider).retellRatingEnabled,
        isFalse,
      );
      expect(prefs.getBool(LearningSettingsKeys.retellRatingEnabled), isFalse);
    });

    test('setAutoSaveOnUnclear(false) 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      expect(
        container.read(learningSettingsProvider).autoSaveOnUnclear,
        isTrue,
      );
      await container
          .read(learningSettingsProvider.notifier)
          .setAutoSaveOnUnclear(false);

      expect(
        container.read(learningSettingsProvider).autoSaveOnUnclear,
        isFalse,
      );
      expect(prefs.getBool(LearningSettingsKeys.autoSaveOnUnclear), isFalse);
    });

    test('SP 缺失时听不懂自动收藏默认开启，已关闭时启动读取为 false', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(LearningSettings.fromPrefsSync(prefs).autoSaveOnUnclear, isTrue);

      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.autoSaveOnUnclear: false,
      });
      final closedPrefs = await SharedPreferences.getInstance();
      expect(
        LearningSettings.fromPrefsSync(closedPrefs).autoSaveOnUnclear,
        isFalse,
      );
    });

    test('setShowStudyRecommendation(false) 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setShowStudyRecommendation(false);

      expect(
        container.read(learningSettingsProvider).showStudyRecommendation,
        isFalse,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.showStudyRecommendation),
        isFalse,
      );
    });

    test('SP 缺失时推荐卡默认显示，已关闭时启动读取为 false', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(
        LearningSettings.fromPrefsSync(prefs).showStudyRecommendation,
        isTrue,
      );

      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.showStudyRecommendation: false,
      });
      final closedPrefs = await SharedPreferences.getInstance();
      expect(
        LearningSettings.fromPrefsSync(closedPrefs).showStudyRecommendation,
        isFalse,
      );
    });

    test('setShowWeeklyStudyChart(false) 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setShowWeeklyStudyChart(false);

      expect(
        container.read(learningSettingsProvider).showWeeklyStudyChart,
        isFalse,
      );
      expect(prefs.getBool(LearningSettingsKeys.showWeeklyStudyChart), isFalse);
    });

    test('SP 缺失时倍速调节按钮默认显示，关闭后写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      expect(
        container.read(learningSettingsProvider).showPlaybackSpeedButton,
        isTrue,
      );
      await container
          .read(learningSettingsProvider.notifier)
          .setShowPlaybackSpeedButton(false);

      expect(
        container.read(learningSettingsProvider).showPlaybackSpeedButton,
        isFalse,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.showPlaybackSpeedButton),
        isFalse,
      );
    });

    test('SP 缺失时周学习时长图默认显示，已关闭时启动读取为 false', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      expect(
        LearningSettings.fromPrefsSync(prefs).showWeeklyStudyChart,
        isTrue,
      );

      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.showWeeklyStudyChart: false,
      });
      final closedPrefs = await SharedPreferences.getInstance();
      expect(
        LearningSettings.fromPrefsSync(closedPrefs).showWeeklyStudyChart,
        isFalse,
      );
    });

    test('setListenAndRepeatRatingEnabled 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.setListenAndRepeatRatingEnabled(false);

      expect(
        container.read(learningSettingsProvider).listenAndRepeatRatingEnabled,
        isFalse,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.listenAndRepeatRatingEnabled),
        isFalse,
      );
    });

    test('markRetellAutoPlaybackPromptShown 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.markRetellAutoPlaybackPromptShown();

      expect(
        container.read(learningSettingsProvider).retellAutoPlaybackPromptShown,
        isTrue,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.retellAutoPlaybackPromptShown),
        isTrue,
      );
    });
    test('markPdfExportReminderShown 写 SP + 翻转 state', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      await notifier.markPdfExportReminderShown();

      expect(
        container.read(learningSettingsProvider).pdfExportReminderShown,
        isTrue,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.pdfExportReminderShown),
        isTrue,
      );
    });

    test('markPodcastTranscriptReminderShown 写 SP + 翻转 state，重复调用幂等', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      expect(
        container.read(learningSettingsProvider).podcastTranscriptReminderShown,
        isFalse,
      );

      await notifier.markPodcastTranscriptReminderShown();
      await notifier.markPodcastTranscriptReminderShown();

      expect(
        container.read(learningSettingsProvider).podcastTranscriptReminderShown,
        isTrue,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.podcastTranscriptReminderShown),
        isTrue,
      );
    });

    test('markUnclearAutoSaveReminderShown 写 SP + 翻转 state，重复调用幂等', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      expect(
        container.read(learningSettingsProvider).unclearAutoSaveReminderShown,
        isFalse,
      );

      await notifier.markUnclearAutoSaveReminderShown();
      await notifier.markUnclearAutoSaveReminderShown();

      expect(
        container.read(learningSettingsProvider).unclearAutoSaveReminderShown,
        isTrue,
      );
      expect(
        prefs.getBool(LearningSettingsKeys.unclearAutoSaveReminderShown),
        isTrue,
      );
    });

    test('reloadFromPrefs 回灌外部删除的 SP（首次提示标记复位）', () async {
      // 初始：已提示过 + 功能已开。
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.retellAutoPlaybackPromptShown: true,
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final container = makeContainer(prefs);
      addTearDown(container.dispose);

      final notifier = container.read(learningSettingsProvider.notifier);
      expect(
        container.read(learningSettingsProvider).retellAutoPlaybackPromptShown,
        isTrue,
      );

      // 模拟开发者偏好设置页直接删 SP（绕过 Notifier）。
      await prefs.remove(LearningSettingsKeys.retellAutoPlaybackPromptShown);
      await prefs.remove(
        LearningSettingsKeys.autoPlayRetellRecordingAfterCompletion,
      );

      // 重载前内存仍是旧值。
      expect(
        container.read(learningSettingsProvider).retellAutoPlaybackPromptShown,
        isTrue,
      );

      notifier.reloadFromPrefs();

      // 重载后回到默认关闭，首次提示可再次触发。
      final reloaded = container.read(learningSettingsProvider);
      expect(reloaded.retellAutoPlaybackPromptShown, isFalse);
      expect(reloaded.autoPlayRetellRecordingAfterCompletion, isFalse);
    });
  });

  group('migrateLegacyOfflineAsrEnabledToRatingSettings', () {
    test('旧 ASR 关闭且无新 key 时迁移为关闭两个评分', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.legacyOfflineAsrEnabled: false,
      });
      final prefs = await SharedPreferences.getInstance();

      await migrateLegacyOfflineAsrEnabledToRatingSettings(prefs);

      expect(
        prefs.getBool(LearningSettingsKeys.listenAndRepeatRatingEnabled),
        isFalse,
      );
      expect(prefs.getBool(LearningSettingsKeys.retellRatingEnabled), isFalse);
      expect(
        prefs.containsKey(LearningSettingsKeys.legacyOfflineAsrEnabled),
        isFalse,
      );
    });

    test('旧 ASR 开启或缺失时不写新评分 key，默认保持 true', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.legacyOfflineAsrEnabled: true,
      });
      final prefs = await SharedPreferences.getInstance();

      await migrateLegacyOfflineAsrEnabledToRatingSettings(prefs);
      final settings = LearningSettings.fromPrefsSync(prefs);

      expect(settings.listenAndRepeatRatingEnabled, isTrue);
      expect(settings.retellRatingEnabled, isTrue);
      expect(
        prefs.containsKey(LearningSettingsKeys.listenAndRepeatRatingEnabled),
        isFalse,
      );
      expect(
        prefs.containsKey(LearningSettingsKeys.retellRatingEnabled),
        isFalse,
      );
    });

    test('旧 ASR 关闭不覆盖已有新评分 key', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.legacyOfflineAsrEnabled: false,
        LearningSettingsKeys.retellRatingEnabled: true,
      });
      final prefs = await SharedPreferences.getInstance();

      await migrateLegacyOfflineAsrEnabledToRatingSettings(prefs);

      expect(
        prefs.getBool(LearningSettingsKeys.listenAndRepeatRatingEnabled),
        isFalse,
      );
      expect(prefs.getBool(LearningSettingsKeys.retellRatingEnabled), isTrue);
    });
  });

  group('cleanupLegacyLearningSettingsKeys', () {
    test('清除老 SP key（retell_enabled / setup_choice_at_ms）', () async {
      SharedPreferences.setMockInitialValues({
        LearningSettingsKeys.legacyRetellEnabled: true,
        LearningSettingsKeys.legacySetupChoiceMadeAtMs: 1700000000000,
        LearningSettingsKeys.autoSkipRetell: true, // 新 key 不动
      });
      final prefs = await SharedPreferences.getInstance();
      await cleanupLegacyLearningSettingsKeys(prefs);
      expect(
        prefs.containsKey(LearningSettingsKeys.legacyRetellEnabled),
        isFalse,
      );
      expect(
        prefs.containsKey(LearningSettingsKeys.legacySetupChoiceMadeAtMs),
        isFalse,
      );
      expect(prefs.containsKey(LearningSettingsKeys.autoSkipRetell), isTrue);
    });

    test('老 key 不存在时幂等不报错', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await cleanupLegacyLearningSettingsKeys(prefs);
    });
  });

  group('LearningSettings model', () {
    test('copyWith 修改 autoSkipRetell', () {
      const settings = LearningSettings(autoSkipRetell: true);
      final copied = settings.copyWith(
        autoSkipRetell: false,
        autoPlayRetellRecordingAfterCompletion: true,
        listenAndRepeatRatingEnabled: false,
        retellRatingEnabled: false,
        retellAutoPlaybackPromptShown: true,
      );
      expect(copied.autoSkipRetell, isFalse);
      expect(copied.autoPlayRetellRecordingAfterCompletion, isTrue);
      expect(copied.listenAndRepeatRatingEnabled, isFalse);
      expect(copied.retellRatingEnabled, isFalse);
      expect(copied.retellAutoPlaybackPromptShown, isTrue);
    });

    test('== 和 hashCode 正确', () {
      const a = LearningSettings(
        autoSkipRetell: true,
        autoPlayRetellRecordingAfterCompletion: true,
        listenAndRepeatRatingEnabled: false,
        retellRatingEnabled: false,
      );
      const b = LearningSettings(
        autoSkipRetell: true,
        autoPlayRetellRecordingAfterCompletion: true,
        listenAndRepeatRatingEnabled: false,
        retellRatingEnabled: false,
      );
      const c = LearningSettings(autoSkipRetell: false);
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });
}
