import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../analytics/analytics_providers.dart';
import '../analytics/audio_event_params.dart';
import '../analytics/models/event_names.dart';
import '../features/usage/usage_event.dart';
import '../features/user_sync/providers/audio_progress_sync_providers.dart';
import '../features/usage/usage_providers.dart';
import '../database/enums.dart';
import '../database/providers.dart';
import '../database/app_database.dart' as db;
import '../models/learning_plan.dart';
import '../models/learning_progress.dart';
import '../models/sentence.dart';
import '../services/app_logger.dart';
import '../services/source_sentence_anchor.dart';
import '../utils/difficulty_from_ratio.dart';
import 'learning_plan_provider.dart';
import 'learning_settings_provider.dart';
import 'notification_permission_provider.dart';
import 'time_provider.dart';

part 'learning_progress_provider.g.dart';

/// 学习进度状态
///
/// 使用 Map 存储所有音频的学习进度，支持 O(1) 查找。
class LearningProgressState {
  /// 按音频 ID 索引的进度 Map
  final Map<String, LearningProgress> progressMap;

  /// 每个音频已完成的子步骤集合（key 格式 `'stage.key:subStage.key'`）。
  ///
  /// 真实「完成」事实的内存索引（启动时从 `stage_completions` 表加载，
  /// `completeCurrentSubStage` 同步更新）。UI 和进度计算用此判定子步骤
  /// 是否真做过，而不是用 `stage.index < currentStage.index` 推导。
  /// 跳过的子步骤永远不会出现在此集合内。
  final Map<String, Set<String>> completionsByAudio;

  /// 是否正在加载
  final bool isLoading;

  const LearningProgressState({
    this.progressMap = const {},
    this.completionsByAudio = const {},
    this.isLoading = false,
  });

  LearningProgressState copyWith({
    Map<String, LearningProgress>? progressMap,
    Map<String, Set<String>>? completionsByAudio,
    bool? isLoading,
  }) {
    return LearningProgressState(
      progressMap: progressMap ?? this.progressMap,
      completionsByAudio: completionsByAudio ?? this.completionsByAudio,
      isLoading: isLoading ?? this.isLoading,
    );
  }

  /// 指定音频的完成集合（不存在返回空集合）。
  Set<String> completionsFor(String audioItemId) =>
      completionsByAudio[audioItemId] ?? const {};

  /// 指定音频是否已开始学习。
  ///
  /// 大阶段内可乱序完成：先做完后续步骤时 currentSubStage 会回指入口步骤，
  /// 仅看进度行会误判为「未开始」，因此同时参考真实完成记录。
  bool isStarted(String audioItemId) {
    final progress = progressMap[audioItemId];
    if (progress == null) return false;
    return progress.isStarted || completionsFor(audioItemId).isNotEmpty;
  }
}

/// 学习进度管理 Provider
///
/// 管理所有音频的学习进度，提供加载、创建、推进、设置难度等操作。
/// 推进子步骤时同时写入 stage_completions 历史记录。
@Riverpod(keepAlive: true)
class LearningProgressNotifier extends _$LearningProgressNotifier {
  @override
  LearningProgressState build() {
    // 监听设置变化：自动跳过复述 false→true 时，对所有进度跑一次自动跳过扫描。
    // plan 现在是静态的，本身不会变；唯一的"reconcile"触发点是 autoSkipRetell。
    ref.listen<LearningSettings>(learningSettingsProvider, (prev, next) {
      final prevOn = prev?.autoSkipRetell ?? false;
      if (!prevOn && next.autoSkipRetell) {
        unawaited(_autoSkipScanAllProgress());
      }
    });

    // 初始态标记为 loading：用于区分"尚未加载"与"加载完为空"。
    // loadAll() 读完 DB 后会把 isLoading 置回 false，此后才可用于判断
    // "用户真的没有学习进度"（例如新装首启的引导 gate）。
    return const LearningProgressState(isLoading: true);
  }

  /// 显式触发对所有进度的自动跳过扫描。
  ///
  /// 设计：内部 `ref.listen<LearningSettings>` 已在 false→true 时自动触发，
  /// 但部分边缘场景（启动期 race、外部直接 setState 等）可能错过监听窗口。
  /// 设置页 UI 在 toggle ON 之后显式调一次本方法做兜底；幂等无副作用。
  Future<void> triggerAutoSkipScan() => _autoSkipScanAllProgress();

  /// 自动跳过复述全局开关 false→true 时，对所有进度跑一次扫描，
  /// 把当前停在复述子阶段的位置批量推进（与用户在每条音频上手动跳过同效）。
  Future<void> _autoSkipScanAllProgress() async {
    final ids = state.progressMap.keys.toList(growable: false);
    for (final id in ids) {
      try {
        await _autoSkipRetellIfEnabled(id);
      } catch (e) {
        AppLogger.log('LearningProgress', 'auto-skip scan failed for $id: $e');
      }
    }
  }

  /// 自动跳过复述钩子：推进结束后调用，自动连续跳过复述类子阶段。
  ///
  /// 设计：完成 / 手动跳过结束后调一次；若 [autoSkipRetell] 开启且新位置仍
  /// 是复述类，则循环调内部 `_doSkipCore` 直到跳出复述区或进度完成。
  /// 循环以 substage 数为上界，先写 skippedSubStageKeys 再推进位置，
  /// 无死循环风险。
  Future<void> _autoSkipRetellIfEnabled(String audioItemId) async {
    final settings = ref.read(learningSettingsProvider);
    final current = state.progressMap[audioItemId];
    if (!settings.autoSkipRetell) {
      if (current != null && isRetellSubStage(current.currentSubStage)) {
        AppLogger.log(
          'LearningProgress',
          '自动跳过复述未执行 audio=$audioItemId reason=setting_disabled '
              'stage=${current.currentStage.key} '
              'subStage=${current.currentSubStage.key}',
        );
      }
      return;
    }
    var safety = 0;
    while (safety++ < 100) {
      final p = state.progressMap[audioItemId];
      if (p == null || p.isCompleted) return;
      if (!isRetellSubStage(p.currentSubStage)) return;
      final from = '${p.currentStage.key}:${p.currentSubStage.key}';
      final ok = await _doSkipCore(audioItemId, source: 'auto');
      if (!ok) {
        final locked = p.isReviewLockedAt(ref.read(nowProvider)());
        final key = '${p.currentStage.key}:${p.currentSubStage.key}';
        final completed =
            state.completionsByAudio[audioItemId]?.contains(key) ?? false;
        AppLogger.log(
          'LearningProgress',
          '自动跳过复述被拦截 audio=$audioItemId stage=${p.currentStage.key} '
              'subStage=${p.currentSubStage.key} reviewLocked=$locked '
              'completedKey=$completed '
              'skippedKey=${p.skippedSubStageKeys.contains(key)}',
        );
        return;
      }
      final updated = state.progressMap[audioItemId];
      final to = updated == null
          ? 'unknown'
          : '${updated.currentStage.key}:${updated.currentSubStage.key}';
      AppLogger.log(
        'LearningProgress',
        '自动跳过复述推进 audio=$audioItemId from=$from to=$to '
            'completed=${updated?.isCompleted ?? false}',
      );
    }
    AppLogger.log(
      'LearningProgress',
      '_autoSkipRetellIfEnabled safety break for $audioItemId',
    );
  }

  /// 启动时加载所有学习进度
  ///
  /// 失败时会：
  ///   1. 记录日志；
  ///   2. 把 `isLoading` 重置为 false，避免永久卡在加载态；
  ///   3. rethrow，让上层调用方（有 BuildContext）负责给用户反馈（snackbar 等）。
  ///
  /// 加载后若 `autoSkipRetell` 已开启，跑 [_autoSkipScanAllProgress] 把停在
  /// 复述位置的进度推进。
  Future<void> loadAll() async {
    state = state.copyWith(isLoading: true);
    try {
      final dao = ref.read(learningProgressDaoProvider);
      final stageCompletionDao = ref.read(stageCompletionDaoProvider);
      final rows = await dao.getAll();
      final completions = await stageCompletionDao.getCompletionKeysByAudio();

      final map = <String, LearningProgress>{
        for (final row in rows) row.audioItemId: _fromDbRow(row),
      };

      state = LearningProgressState(
        progressMap: map,
        completionsByAudio: completions,
        isLoading: false,
      );
    } catch (e, st) {
      AppLogger.log('LearningProgress', 'loadAll failed: $e\n$st');
      state = state.copyWith(isLoading: false);
      rethrow;
    }

    // 启动期自动跳过补扫：若 autoSkipRetell 已开启，把停在复述位置的进度推进。
    final settings = ref.read(learningSettingsProvider);
    if (settings.autoSkipRetell) {
      await _autoSkipScanAllProgress();
    }
  }

  /// O(1) 查找指定音频的学习进度
  LearningProgress? getByAudioId(String audioItemId) {
    return state.progressMap[audioItemId];
  }

  /// 获取指定音频的最新学习进度
  ///
  /// 优先返回数据库中的最新记录，并在内存态缺失或落后时回填 state。
  Future<LearningProgress?> getLatestByAudioId(String audioItemId) async {
    final dao = ref.read(learningProgressDaoProvider);
    final row = await dao.getByAudioId(audioItemId);
    if (row == null) {
      if (state.progressMap.containsKey(audioItemId) ||
          state.completionsByAudio.containsKey(audioItemId)) {
        final newMap = Map<String, LearningProgress>.from(state.progressMap);
        newMap.remove(audioItemId);
        final newCompletions = Map<String, Set<String>>.from(
          state.completionsByAudio,
        );
        newCompletions.remove(audioItemId);
        state = state.copyWith(
          progressMap: newMap,
          completionsByAudio: newCompletions,
        );
      }
      return null;
    }

    final latest = _fromDbRow(row);
    final current = state.progressMap[audioItemId];
    if (current != latest) {
      final newMap = Map<String, LearningProgress>.from(state.progressMap);
      newMap[audioItemId] = latest;
      state = state.copyWith(progressMap: newMap);
    }
    return latest;
  }

  /// 获取指定音频的最新学习进度；若不存在则创建默认进度。
  ///
  /// 进入播放器前统一调用该方法，避免命中陈旧内存态。
  Future<LearningProgress> getLatestOrEnsureProgress(String audioItemId) async {
    final latest = await getLatestByAudioId(audioItemId);
    if (latest != null) return latest;
    return ensureProgress(audioItemId);
  }

  /// 确保音频有学习进度记录（首次打开时自动创建）
  Future<LearningProgress> ensureProgress(String audioItemId) async {
    final existing = state.progressMap[audioItemId];
    if (existing != null) return existing;

    final dao = ref.read(learningProgressDaoProvider);
    final row = await dao.getByAudioId(audioItemId);
    if (row != null) {
      final persisted = _fromDbRow(row);
      final newMap = Map<String, LearningProgress>.from(state.progressMap);
      newMap[audioItemId] = persisted;
      state = state.copyWith(progressMap: newMap);
      return persisted;
    }

    // 持久化时间始终用真实时间
    final now = DateTime.now();
    // 新建 progress 时 stamp kLatestPlanVersions（dense baseline）→
    // 该 audio 的 plan 版本被永久锁定。未来 v3 上线时存量自动保留旧版本。
    // 入口子步骤按当前计划派生：v2 首次学习从「逐句精听」开始，而非硬编码盲听。
    final entrySubStage = LearningPlan.standard(
      stagePlanVersions: kLatestPlanVersions,
    ).subStagesFor(LearningStage.firstLearn).first;
    final progress = LearningProgress(
      audioItemId: audioItemId,
      currentSubStage: entrySubStage,
      currentStageStartedAt: now,
      updatedAt: now,
      planVersionsByStage: Map.unmodifiable(kLatestPlanVersions),
    );

    await dao.upsert(
      db.LearningProgressesCompanion(
        audioItemId: Value(audioItemId),
        currentStage: Value(LearningStage.firstLearn.key),
        currentSubStage: Value(entrySubStage.key),
        difficulty: const Value(2),
        firstLearnCompletedAt: const Value(null),
        lastStageCompletedAt: const Value(null),
        currentStageStartedAt: Value(now),
        totalStudyDurationMs: const Value(0),
        updatedAt: Value(now),
        planVersionsJson: Value(
          _encodePlanVersions(progress.planVersionsByStage),
        ),
      ),
    );
    AppLogger.log(
      'LearningProgress',
      'ensureProgress: new audio=$audioItemId stamped planVersions='
          '${_encodePlanVersions(progress.planVersionsByStage)}',
    );

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = progress;
    state = state.copyWith(progressMap: newMap);

    return progress;
  }

  /// 完成当前子步骤，自动推进到下一步
  ///
  /// 通过 [learningPlanForAudioProvider] 按 audio 的 `planVersionsByStage`
  /// 读取计划。大阶段内可乱序完成：同阶段仍有未处理（未完成且未跳过）的
  /// 子步骤时，指向按计划顺序第一个未处理项；全部处理后进入下一大阶段，
  /// 并跳过 planned 为空的阶段。
  ///
  /// 写入 stage_completions（真实完成事件，用户已做完此步）+ 累加耗时。
  Future<void> completeCurrentSubStage(String audioItemId) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null || progress.isCompleted) {
      AppLogger.log(
        'LearningProgress',
        '完成子步骤被忽略 audio=$audioItemId '
            'reason=${progress == null ? 'no_progress' : 'already_completed'}',
      );
      return;
    }
    final checkNow = ref.read(nowProvider)();
    if (progress.isReviewLockedAt(checkNow)) {
      AppLogger.log(
        'LearningProgress',
        '完成子步骤被拦截 audio=$audioItemId reason=review_locked '
            'at=${progress.currentStage.key}:${progress.currentSubStage.key}',
      );
      return;
    }

    // 持久化时间始终用真实时间，避免 debug 偏移导致复习链断裂
    final now = DateTime.now();

    final plan = _planFor(progress);
    final stage = progress.currentStage;

    final durationMs = progress.currentStageStartedAt != null
        ? now.difference(progress.currentStageStartedAt!).inMilliseconds
        : 0;

    // 写入 stage_completions（用户真做完此步）
    final stageCompletionDao = ref.read(stageCompletionDaoProvider);
    await stageCompletionDao.insertRecord(
      db.StageCompletionsCompanion(
        audioItemId: Value(audioItemId),
        stage: Value(progress.currentStage.key),
        subStage: Value(progress.currentSubStage.key),
        completedAt: Value(now),
        durationMs: Value(durationMs),
      ),
    );

    // 同步更新内存完成集合（真实历史）
    final completionKey =
        '${progress.currentStage.key}:${progress.currentSubStage.key}';
    final updatedCompletions = Map<String, Set<String>>.from(
      state.completionsByAudio,
    );
    updatedCompletions[audioItemId] = {
      ...?updatedCompletions[audioItemId],
      completionKey,
    };
    state = state.copyWith(completionsByAudio: updatedCompletions);

    final newTotalDuration = progress.totalStudyDurationMs + durationMs;

    // 完成当前子步骤时，清除该步骤对应的断点索引
    final completedSubStage = progress.currentSubStage;
    final clearBlindListen = completedSubStage == SubStageType.blindListen;
    final clearIntensive = completedSubStage == SubStageType.intensiveListen;
    final clearShadowing = completedSubStage == SubStageType.listenAndRepeat;
    final clearDifficult =
        completedSubStage == SubStageType.reviewDifficultPractice;
    final clearRetell = isRetellSubStage(completedSubStage);

    LearningProgress updated;
    bool advancedToNextStage;

    // 互斥：写 completion 时清除 skippedSubStageKeys 中对应 key（若存在）。
    // 用户先跳过、后又从自由练习真做完同一子步骤时，状态从「跳过」回收为 ✅。
    final Set<String>? clearedSkippedKeys =
        progress.skippedSubStageKeys.contains(completionKey)
        ? (progress.skippedSubStageKeys.toSet()..remove(completionKey))
        : null;

    final nextSubStage = progress
        .copyWith(skippedSubStageKeys: clearedSkippedKeys)
        .firstUnhandledSubStage(plan, updatedCompletions[audioItemId]!);

    if (nextSubStage != null) {
      // 同阶段仍有未处理子步骤：指向按计划顺序第一个未处理项
      updated = progress.copyWith(
        currentSubStage: nextSubStage,
        currentStageStartedAt: now,
        totalStudyDurationMs: newTotalDuration,
        updatedAt: now,
        clearBlindListenSentenceIndex: clearBlindListen,
        clearIntensiveListenSentenceIndex: clearIntensive,
        clearShadowingSentenceIndex: clearShadowing,
        clearDifficultPracticeSentenceIndex: clearDifficult,
        clearRetellSentenceIndex: clearRetell,
        skippedSubStageKeys: clearedSkippedKeys,
      );
      advancedToNextStage = false;
    } else {
      // 进入下一个大阶段：planned 为空的阶段直接跳过
      var nextStage = LearningStage.values[stage.index + 1];
      while (nextStage != LearningStage.completed &&
          plan.subStagesFor(nextStage).isEmpty) {
        nextStage = LearningStage.values[nextStage.index + 1];
      }
      final nextPlanned = plan.subStagesFor(nextStage);
      updated = progress.copyWith(
        currentStage: nextStage,
        currentSubStage: nextPlanned.isNotEmpty
            ? nextPlanned.first
            : SubStageType.blindListen,
        lastStageCompletedAt: now,
        currentStageStartedAt: now,
        totalStudyDurationMs: newTotalDuration,
        updatedAt: now,
        firstLearnCompletedAt: stage == LearningStage.firstLearn
            ? now
            : progress.firstLearnCompletedAt,
        clearBlindListenSentenceIndex: clearBlindListen,
        clearIntensiveListenSentenceIndex: clearIntensive,
        clearShadowingSentenceIndex: clearShadowing,
        clearDifficultPracticeSentenceIndex: clearDifficult,
        clearRetellSentenceIndex: clearRetell,
        // 跨 stage 推进：清除手动解锁标记，下一轮恢复正常时间锁
        clearManualUnlockAt: true,
        skippedSubStageKeys: clearedSkippedKeys,
      );
      advancedToNextStage = true;
    }

    await _persistProgress(updated);

    AppLogger.log(
      'LearningProgress',
      'completeCurrentSubStage audio=$audioItemId '
          'from=${stage.key}:${progress.currentSubStage.key} → '
          'to=${updated.currentStage.key}:${updated.currentSubStage.key} '
          '(advancedToNextStage=$advancedToNextStage) '
          'stageStatus=[${_stageStatusForLog(progress.copyWith(skippedSubStageKeys: clearedSkippedKeys), updatedCompletions[audioItemId]!)}]',
    );

    // 埋点：阶段推进（最后一个子步骤完成时触发）
    if (advancedToNextStage) {
      final nextStage = updated.currentStage;
      final audioParams = ref.audioEventParams(audioItemId);
      ref
          .read(usageTrackerProvider)
          .record(
            UsageEvent.subStageCompleted,
            analyticsParams: {
              ...audioParams,
              EventParams.fromStage: stage.name,
              EventParams.toStage: nextStage.name,
            },
          );
      if (stage == LearningStage.firstLearn) {
        AppLogger.log(
          'NotifPerm',
          'LearningProgress firstLearn completed -> maybeTriggerPrompt',
        );
        unawaited(
          ref.read(notificationPermissionServiceProvider).maybeTriggerPrompt(),
        );
        ref
            .read(usageTrackerProvider)
            .record(
              UsageEvent.firstLearnCompleted,
              analyticsParams: {
                ...audioParams,
                EventParams.totalDurationMs: newTotalDuration,
              },
            );
      }
    }

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);

    // 完成后若新位置仍是复述类 + 自动跳过开启 → 连续推进
    await _autoSkipRetellIfEnabled(audioItemId);
  }

  /// 完成逐句精听，并在没有收藏句时自动完成随后的难句跟读。
  ///
  /// 仅供精听完成流程调用，避免普通步骤推进意外改变跟读断点或进度语义。
  Future<void> completeIntensiveListenAndAutoCompleteShadowingIfNoDifficult(
    String audioItemId,
  ) async {
    await completeCurrentSubStage(audioItemId);
    await _autoCompleteShadowingIfNoDifficult(audioItemId);
  }

  /// 当前步骤为难句跟读且没有收藏句时，写入真实完成记录并推进。
  ///
  /// 这与手动跳过不同：用户已经完成精听，跟读只是因没有内容而自动完成。
  Future<void> _autoCompleteShadowingIfNoDifficult(String audioItemId) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null || progress.isCompleted) return;
    if (progress.currentSubStage != SubStageType.listenAndRepeat) return;
    final bookmarks = await ref
        .read(bookmarkDaoProvider)
        .getBookmarkedIndices(audioItemId);
    if (bookmarks.isNotEmpty) return;
    AppLogger.log('LearningProgress', '精听完成后无难句，自动完成难句跟读 audio=$audioItemId');
    await completeCurrentSubStage(audioItemId);
  }

  /// 用户在计划页点选当前大阶段内某个未处理的子步骤，作为本次正式学习任务。
  ///
  /// 大阶段内子步骤可任意顺序完成：把 currentSubStage 指向所选步骤，后续播放器
  /// 的完成 / 跳过流程沿用 [completeCurrentSubStage] / [skipCurrentSubStage]。
  /// 返回 false 表示该步骤当前不可开始（不在当前大阶段、已处理、复习未解锁等）。
  Future<bool> selectSubStage(
    String audioItemId,
    LearningStage stage,
    SubStageType subStage,
  ) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null) return false;
    final canStart = progress.canStartSubStage(
      stage,
      subStage,
      _planFor(progress),
      state.completionsFor(audioItemId),
      ref.read(nowProvider)(),
    );
    if (!canStart) {
      AppLogger.log(
        'LearningProgress',
        '选择子步骤被拦截 audio=$audioItemId '
            'target=${stage.key}:${subStage.key} '
            'current=${progress.currentStage.key}:${progress.currentSubStage.key} '
            'reviewLocked=${progress.isReviewLockedAt(ref.read(nowProvider)())} '
            'stageStatus=[${_stageStatusForLog(progress, state.completionsFor(audioItemId))}]',
      );
      return false;
    }
    if (progress.currentSubStage == subStage) return true;

    final now = DateTime.now();
    final updated = progress.copyWith(
      currentSubStage: subStage,
      // 耗时从选中该步骤起算
      currentStageStartedAt: now,
      updatedAt: now,
    );
    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);

    AppLogger.log(
      'LearningProgress',
      '选择子步骤 audio=$audioItemId stage=${stage.key} '
          'from=${progress.currentSubStage.key} to=${subStage.key} '
          'stageStatus=[${_stageStatusForLog(progress, state.completionsFor(audioItemId))}]',
    );
    return true;
  }

  /// 用户跳过当前子阶段（手动按钮 / 自动跳过策略）。
  ///
  /// - **不**写 stage_completions
  /// - 把 `'stage.key:subStage.key'` 加入 [LearningProgress.skippedSubStageKeys] 并持久化
  /// - 推进 currentSubStage（同阶段第一个未处理项 / 跨阶段跳空阶段，逻辑同 [completeCurrentSubStage]）
  /// - 清断点索引
  /// - 互斥：若该 key 已在 completed → 早返回（理论上不会触发）
  /// - 推进后调 [_autoSkipRetellIfEnabled]（连续吃掉相邻复述位置）
  Future<void> skipCurrentSubStage(String audioItemId) async {
    final ok = await _doSkipCore(audioItemId, source: 'manual');
    if (!ok) return;
    // 跳过精听等环节后落到「难句跟读」且无难句时，连带跳过（见下方钩子）
    await _autoSkipShadowingIfNoDifficult(audioItemId);
    await _autoSkipRetellIfEnabled(audioItemId);
  }

  /// 难句跟读连带跳过钩子：跳过推进后若新位置是「难句跟读」
  /// ([SubStageType.listenAndRepeat]) 且该音频没有任何难句书签，跟读无内容
  /// 可练，自动连带跳过。
  ///
  /// 典型场景：用户跳过逐句精听（标注难句的环节）后落到难句跟读，此时通常
  /// 没有难句，跟读应一并跳过，避免用户进入一个空任务。判定以真实书签数为准，
  /// 而非"精听是否被跳过"——书签也可能来自其它途径。
  Future<void> _autoSkipShadowingIfNoDifficult(String audioItemId) async {
    final p = state.progressMap[audioItemId];
    if (p == null || p.isCompleted) return;
    if (p.currentSubStage != SubStageType.listenAndRepeat) return;
    final bookmarks = await ref
        .read(bookmarkDaoProvider)
        .getBookmarkedIndices(audioItemId);
    if (bookmarks.isNotEmpty) return;
    AppLogger.log('LearningProgress', '跳过后落到难句跟读且无难句，连带跳过 audio=$audioItemId');
    await _doSkipCore(audioItemId, source: 'auto_no_difficult');
  }

  /// [skipCurrentSubStage] / [_autoSkipRetellIfEnabled] 共用的 skip 实现内核。
  /// 返回 true 表示成功跳过并推进；false 表示因 guard（如 reviewLock / 已完成
  /// / 已跳过该 key）早返回。
  Future<bool> _doSkipCore(String audioItemId, {required String source}) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null || progress.isCompleted) return false;
    final checkNow = ref.read(nowProvider)();
    if (progress.isReviewLockedAt(checkNow)) {
      AppLogger.log(
        'LearningProgress',
        '跳过子步骤被拦截 audio=$audioItemId source=$source reason=review_locked '
            'at=${progress.currentStage.key}:${progress.currentSubStage.key}',
      );
      return false;
    }

    final stage = progress.currentStage;
    final subStage = progress.currentSubStage;
    final key = '${stage.key}:${subStage.key}';

    // 互斥：已完成的子步骤不再标记为跳过
    final completedSet = state.completionsByAudio[audioItemId] ?? const {};
    if (completedSet.contains(key)) return false;

    // 已在跳过集合且推进位置一致 → 已经处理过，幂等返回
    if (progress.skippedSubStageKeys.contains(key)) return false;

    final now = DateTime.now();
    final plan = _planFor(progress);

    // 断点清除：跳过时同样要清断点，避免残留状态指向已离开的子阶段
    final clearBlindListen = subStage == SubStageType.blindListen;
    final clearIntensive = subStage == SubStageType.intensiveListen;
    final clearShadowing = subStage == SubStageType.listenAndRepeat;
    final clearDifficult = subStage == SubStageType.reviewDifficultPractice;
    final clearRetell = isRetellSubStage(subStage);

    final newSkipped = {...progress.skippedSubStageKeys, key};
    final nextSubStage = progress
        .copyWith(skippedSubStageKeys: newSkipped)
        .firstUnhandledSubStage(plan, completedSet);

    LearningProgress updated;
    if (nextSubStage != null) {
      // 同阶段仍有未处理子步骤：指向按计划顺序第一个未处理项
      updated = progress.copyWith(
        currentSubStage: nextSubStage,
        currentStageStartedAt: now,
        updatedAt: now,
        clearBlindListenSentenceIndex: clearBlindListen,
        clearIntensiveListenSentenceIndex: clearIntensive,
        clearShadowingSentenceIndex: clearShadowing,
        clearDifficultPracticeSentenceIndex: clearDifficult,
        clearRetellSentenceIndex: clearRetell,
        skippedSubStageKeys: newSkipped,
      );
    } else {
      // 跨阶段：跳到下一个非空 planned 阶段
      var nextStage = LearningStage.values[stage.index + 1];
      while (nextStage != LearningStage.completed &&
          plan.subStagesFor(nextStage).isEmpty) {
        nextStage = LearningStage.values[nextStage.index + 1];
      }
      final nextPlanned = plan.subStagesFor(nextStage);
      updated = progress.copyWith(
        currentStage: nextStage,
        currentSubStage: nextPlanned.isNotEmpty
            ? nextPlanned.first
            : SubStageType.blindListen,
        lastStageCompletedAt: now,
        currentStageStartedAt: now,
        updatedAt: now,
        firstLearnCompletedAt: stage == LearningStage.firstLearn
            ? now
            : progress.firstLearnCompletedAt,
        clearBlindListenSentenceIndex: clearBlindListen,
        clearIntensiveListenSentenceIndex: clearIntensive,
        clearShadowingSentenceIndex: clearShadowing,
        clearDifficultPracticeSentenceIndex: clearDifficult,
        clearRetellSentenceIndex: clearRetell,
        // 跨 stage 推进：清除手动解锁标记，下一轮恢复正常时间锁
        clearManualUnlockAt: true,
        skippedSubStageKeys: newSkipped,
      );
    }

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);

    AppLogger.log(
      'LearningProgress',
      '跳过子步骤 audio=$audioItemId source=$source '
          'from=$key → '
          'to=${updated.currentStage.key}:${updated.currentSubStage.key} '
          '(advancedToNextStage=${updated.currentStage != stage}) '
          'stageStatus=[${_stageStatusForLog(progress.copyWith(skippedSubStageKeys: newSkipped), completedSet)}]',
    );

    ref.read(analyticsServiceProvider).track(Events.retellSkipped, {
      EventParams.audioId: audioItemId,
      EventParams.stage: stage.name,
      EventParams.subStage: subStage.name,
      EventParams.source: source,
    });
    return true;
  }

  /// 设置难度等级
  Future<void> setDifficulty(
    String audioItemId,
    DifficultyLevel difficulty,
  ) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null) return;

    final updated = progress.copyWith(
      difficulty: difficulty,
      updatedAt: DateTime.now(),
    );

    await _persistProgress(updated);

    ref.read(analyticsServiceProvider).track(Events.blindListenDifficultySet, {
      ...ref.audioEventParams(audioItemId),
      EventParams.difficulty: difficulty.name,
    });

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 按当前难句书签数实时重算难度并静默落库（不发埋点）。
  ///
  /// 与精听完成时的一次性判定（[setDifficulty] + [difficultyFromDifficultRatio]）
  /// 同源，只是把判定时机从「精听完成」扩展到「每次进入练习入口」：难句熟练后
  /// 用户取消收藏 → 难句比例下降 → 难度随之降低 → 后续步骤 / 复习轮次的默认
  /// 播放速度据此回升（见 [defaultPlaybackSpeedFor]），不再被历史难度绑定。
  ///
  /// 静默更新（不上报 analytics）以区分用户显式定级；难度无变化时跳过写库。
  /// 返回重算后的难度（无 progress 时返回 [DifficultyLevel.medium]）。
  Future<DifficultyLevel> refreshDifficultyFromBookmarks(
    String audioItemId,
    int totalSentences,
  ) async {
    final progress = state.progressMap[audioItemId];
    // 字幕未加载（totalSentences<=0）时不重算，避免把难度误清成 veryEasy
    if (totalSentences <= 0) {
      return progress?.difficulty ?? DifficultyLevel.medium;
    }

    final bookmarks = await ref
        .read(bookmarkDaoProvider)
        .getBookmarkedIndices(audioItemId);
    final difficulty = difficultyFromDifficultRatio(
      totalSentences,
      bookmarks.length,
    );

    if (progress == null) return DifficultyLevel.medium;
    if (progress.difficulty == difficulty) return difficulty;

    final updated = progress.copyWith(
      difficulty: difficulty,
      updatedAt: DateTime.now(),
    );
    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
    return difficulty;
  }

  /// 增加盲听完成遍数并持久化
  Future<void> incrementBlindListenPassCount(String audioItemId) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null) return;

    final updated = progress.copyWith(
      blindListenPassCount: progress.blindListenPassCount + 1,
      updatedAt: DateTime.now(),
    );

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 精听完成时递增总遍数（+1）
  Future<void> incrementIntensiveListenPassCount(String audioItemId) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null) return;

    final updated = progress.copyWith(
      intensiveListenPassCount: (progress.intensiveListenPassCount ?? 0) + 1,
      updatedAt: DateTime.now(),
    );

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 跟读完成时递增总遍数（+1）
  Future<void> incrementShadowingPassCount(String audioItemId) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null) return;

    final updated = progress.copyWith(
      shadowingPassCount: (progress.shadowingPassCount ?? 0) + 1,
      updatedAt: DateTime.now(),
    );

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 幂等记录一次「子步骤完成」事件。
  ///
  /// 用途：用户从过去阶段的「跳过」复述卡片进入自由练习并完成时，把该
  /// (stage, subStage) 写入 `stage_completions` 表 + 同步更新
  /// [LearningProgressState.completionsByAudio]，让 UI 把卡片从「灰色未完成」
  /// 切到 ✅。已记录过的子步骤直接跳过（不重复写表、不增加分子）。
  ///
  /// 不推进 `currentStage` / `currentSubStage`，与 [completeCurrentSubStage]
  /// 路径互补：自由练习的"补做"语义不应影响线性学习流程。
  Future<void> recordCompletionIfNew(
    String audioItemId,
    LearningStage stage,
    SubStageType subStage,
  ) async {
    final key = '${stage.key}:${subStage.key}';
    final currentSet = state.completionsByAudio[audioItemId] ?? const {};
    if (currentSet.contains(key)) return;

    final stageCompletionDao = ref.read(stageCompletionDaoProvider);
    await stageCompletionDao.insertRecord(
      db.StageCompletionsCompanion(
        audioItemId: Value(audioItemId),
        stage: Value(stage.key),
        subStage: Value(subStage.key),
        completedAt: Value(DateTime.now()),
        durationMs: const Value(0), // 自由练习"补做"不计入耗时
      ),
    );

    final updated = Map<String, Set<String>>.from(state.completionsByAudio);
    updated[audioItemId] = {...currentSet, key};
    state = state.copyWith(completionsByAudio: updated);

    // 互斥：若该 (stage, subStage) 之前被标记为跳过，回收为已完成。
    // 触发场景：用户在简报弹窗点了跳过，之后从自由练习入口又做完了这一步。
    final progress = state.progressMap[audioItemId];
    if (progress != null && progress.skippedSubStageKeys.contains(key)) {
      final newSkipped = progress.skippedSubStageKeys.toSet()..remove(key);
      final updatedProgress = progress.copyWith(
        skippedSubStageKeys: newSkipped,
        updatedAt: DateTime.now(),
      );
      await _persistProgress(updatedProgress);
      final newMap = Map<String, LearningProgress>.from(state.progressMap);
      newMap[audioItemId] = updatedProgress;
      state = state.copyWith(progressMap: newMap);
    }
  }

  /// 暂停音频学习：写 is_paused=true，停止参与复习调度。
  ///
  /// 学习进度数据完整保留，恢复后按 [LearningProgress.nextReviewAt] 原地继续。
  /// 仅对已有 learning_progresses 行的音频生效（未开始学习的音频不应进入此入口）。
  Future<void> pauseProgress(String audioItemId) async {
    await _setPaused(audioItemId, true);
  }

  /// 恢复音频学习：写 is_paused=false，重新参与复习调度。
  Future<void> resumeProgress(String audioItemId) async {
    await _setPaused(audioItemId, false);
  }

  /// 立即解锁当前复习轮（学习计划页「立即解锁」按钮）。
  ///
  /// 写 [LearningProgress.manualUnlockAt]，不篡改 lastStageCompletedAt——
  /// 后续轮次仍按本轮实际完成时间顺延。跨 stage 推进时该字段被清除
  /// （见 [completeCurrentSubStage] / [_doSkipCore]）。
  /// 非复习阶段或当前未锁定时幂等返回。
  Future<void> unlockCurrentReview(String audioItemId) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null || !progress.isInReviewStage) return;
    final checkNow = ref.read(nowProvider)();
    if (!progress.isReviewLockedAt(checkNow)) return;

    // 持久化时间始终用真实时间，避免 debug 偏移导致复习链断裂
    final now = DateTime.now();
    final updated = progress.copyWith(manualUnlockAt: now, updatedAt: now);
    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);

    AppLogger.log(
      'LearningProgress',
      'unlockCurrentReview audio=$audioItemId '
          'stage=${progress.currentStage.key} unlockAt=$now',
    );

    ref.read(analyticsServiceProvider).track(Events.reviewUnlockEarly, {
      ...ref.audioEventParams(audioItemId),
      EventParams.stage: progress.currentStage.name,
    });
  }

  Future<void> _setPaused(String audioItemId, bool paused) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null) return;
    if (progress.isPaused == paused) return;
    final dao = ref.read(learningProgressDaoProvider);
    await dao.setPaused(audioItemId, paused);
    final updated = progress.copyWith(
      isPaused: paused,
      updatedAt: DateTime.now(),
    );
    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 删除指定音频的学习进度（音频删除 / 重置学习进度时调用）
  ///
  /// stage_completions 的外键关联的是 AudioItems（音频删除时才触发级联），
  /// 所以"重置进度"场景下必须显式删除，否则子步骤完成态会残留在 UI 上。
  Future<void> deleteProgress(String audioItemId) async {
    await deleteProgressMany({audioItemId});
  }

  /// 重置学习进度并立即创建当前计划的首步进度。
  ///
  /// 用户停留在学习计划页时，必须同步回填内存状态，避免页面暂时回退到
  /// 空进度的默认分发，从而错误打开非首个子步骤。
  Future<LearningProgress> resetProgress(String audioItemId) async {
    await deleteProgress(audioItemId);
    return ensureProgress(audioItemId);
  }

  /// 批量删除指定音频的学习进度。
  ///
  /// [deleteFromDb] 为 true 时显式删除数据库行，用于"重置进度"这类不删除
  /// audio_items 的场景；删除音频条目时由 `audio_items` 的 FK 级联清理这两张
  /// 子表，调用方应传 false 只同步内存状态，避免重复发 DELETE。
  Future<void> deleteProgressMany(
    Set<String> audioItemIds, {
    bool deleteFromDb = true,
  }) async {
    if (audioItemIds.isEmpty) return;
    if (deleteFromDb) {
      final progressDao = ref.read(learningProgressDaoProvider);
      final completionDao = ref.read(stageCompletionDaoProvider);
      final clear = ref.read(clearSyncedAudioProgressProvider);
      for (final audioItemId in audioItemIds) {
        await clear(audioItemId, () async {
          await progressDao.deleteByAudioId(audioItemId);
          await completionDao.deleteByAudioId(audioItemId);
        });
      }
    }

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    for (final audioItemId in audioItemIds) {
      newMap.remove(audioItemId);
    }
    final newCompletions = Map<String, Set<String>>.from(
      state.completionsByAudio,
    );
    for (final audioItemId in audioItemIds) {
      newCompletions.remove(audioItemId);
    }
    state = state.copyWith(
      progressMap: newMap,
      completionsByAudio: newCompletions,
    );
  }

  /// 字幕变更后换算断点句子索引。
  ///
  /// 阶段、遍数、复习时间、学习时长与句子无关，保持不变。盲听 / 精听 / 复述
  /// 断点是全文句子索引，按时间换算到新字幕；难句跟读 / 难句补练断点是难句
  /// 列表内的位置，句子结构变化后无法可靠换算，清除后从头开始该环节。
  Future<void> remapSentenceBreakpoints(
    String audioItemId, {
    required List<Sentence> oldSentences,
    required List<Sentence> newSentences,
  }) async {
    if (hasSameSentenceStructure(oldSentences, newSentences)) {
      AppLogger.log(
        'LearningProgress',
        'event=breakpoints-unchanged audioItemId=$audioItemId reason=same-structure',
      );
      return;
    }
    final progress = await getLatestByAudioId(audioItemId);
    if (progress == null) {
      AppLogger.log(
        'LearningProgress',
        'event=breakpoints-unchanged audioItemId=$audioItemId reason=no-progress',
      );
      return;
    }

    int? remap(int? index) => index == null
        ? null
        : remapSentenceIndex(index, oldSentences, newSentences);
    final blind = remap(progress.blindListenSentenceIndex);
    final freeBlind = remap(progress.freePlayBlindListenSentenceIndex);
    final intensive = remap(progress.intensiveListenSentenceIndex);
    final freeIntensive = remap(progress.freePlayIntensiveListenSentenceIndex);
    final retell = remap(progress.retellSentenceIndex);
    final freeRetell = remap(progress.freePlayRetellSentenceIndex);

    final updated = progress.copyWith(
      blindListenSentenceIndex: blind,
      clearBlindListenSentenceIndex: blind == null,
      freePlayBlindListenSentenceIndex: freeBlind,
      clearFreePlayBlindListenSentenceIndex: freeBlind == null,
      intensiveListenSentenceIndex: intensive,
      clearIntensiveListenSentenceIndex: intensive == null,
      freePlayIntensiveListenSentenceIndex: freeIntensive,
      clearFreePlayIntensiveListenSentenceIndex: freeIntensive == null,
      retellSentenceIndex: retell,
      clearRetellSentenceIndex: retell == null,
      freePlayRetellSentenceIndex: freeRetell,
      clearFreePlayRetellSentenceIndex: freeRetell == null,
      clearShadowingSentenceIndex: true,
      clearFreePlayShadowingSentenceIndex: true,
      clearDifficultPracticeSentenceIndex: true,
      clearFreePlayDifficultPracticeSentenceIndex: true,
      updatedAt: DateTime.now(),
    );
    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
    AppLogger.log(
      'LearningProgress',
      'event=breakpoints-remapped audioItemId=$audioItemId '
          'sentences=${oldSentences.length}->${newSentences.length} '
          'blind=${progress.blindListenSentenceIndex}->$blind '
          'intensive=${progress.intensiveListenSentenceIndex}->$intensive '
          'retell=${progress.retellSentenceIndex}->$retell',
    );
  }

  /// 保存跟读断点句子索引
  Future<void> saveShadowingSentenceIndex(
    String audioItemId,
    int? sentenceIndex, {
    required bool isFreePlay,
  }) async {
    final progress = await ensureProgress(audioItemId);
    final now = DateTime.now();

    LearningProgress updated;
    if (isFreePlay) {
      updated = progress.copyWith(
        freePlayShadowingSentenceIndex: sentenceIndex,
        clearFreePlayShadowingSentenceIndex: sentenceIndex == null,
        freePlayBreakpointSavedAt: now,
        updatedAt: now,
      );
    } else {
      updated = progress.copyWith(
        shadowingSentenceIndex: sentenceIndex,
        clearShadowingSentenceIndex: sentenceIndex == null,
        newLearningBreakpointSavedAt: now,
        updatedAt: now,
      );
    }

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 保存难句补练断点句子索引
  Future<void> saveDifficultPracticeSentenceIndex(
    String audioItemId,
    int? sentenceIndex, {
    required bool isFreePlay,
  }) async {
    final progress = await ensureProgress(audioItemId);
    final now = DateTime.now();

    LearningProgress updated;
    if (isFreePlay) {
      updated = progress.copyWith(
        freePlayDifficultPracticeSentenceIndex: sentenceIndex,
        clearFreePlayDifficultPracticeSentenceIndex: sentenceIndex == null,
        freePlayBreakpointSavedAt: now,
        updatedAt: now,
      );
    } else {
      updated = progress.copyWith(
        difficultPracticeSentenceIndex: sentenceIndex,
        clearDifficultPracticeSentenceIndex: sentenceIndex == null,
        newLearningBreakpointSavedAt: now,
        updatedAt: now,
      );
    }

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 保存盲听断点句子索引（双轨：新学习 / 自由练习）
  ///
  /// [sentenceIndex] 当前播放句子的全局 index；null 表示清除断点。
  Future<void> saveBlindListenSentenceIndex(
    String audioItemId,
    int? sentenceIndex, {
    required bool isFreePlay,
  }) async {
    final progress = await ensureProgress(audioItemId);
    final now = DateTime.now();

    LearningProgress updated;
    if (isFreePlay) {
      updated = progress.copyWith(
        freePlayBlindListenSentenceIndex: sentenceIndex,
        clearFreePlayBlindListenSentenceIndex: sentenceIndex == null,
        freePlayBreakpointSavedAt: now,
        updatedAt: now,
      );
    } else {
      updated = progress.copyWith(
        blindListenSentenceIndex: sentenceIndex,
        clearBlindListenSentenceIndex: sentenceIndex == null,
        newLearningBreakpointSavedAt: now,
        updatedAt: now,
      );
    }

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 保存复述断点句子索引（双轨：新学习 / 自由练习）
  ///
  /// [sentenceIndex] 当前播放句子的全局 index；null 表示清除断点。
  Future<void> saveRetellSentenceIndex(
    String audioItemId,
    int? sentenceIndex, {
    required bool isFreePlay,
  }) async {
    final progress = await ensureProgress(audioItemId);
    final now = DateTime.now();

    LearningProgress updated;
    if (isFreePlay) {
      updated = progress.copyWith(
        freePlayRetellSentenceIndex: sentenceIndex,
        clearFreePlayRetellSentenceIndex: sentenceIndex == null,
        freePlayBreakpointSavedAt: now,
        updatedAt: now,
      );
    } else {
      updated = progress.copyWith(
        retellSentenceIndex: sentenceIndex,
        clearRetellSentenceIndex: sentenceIndex == null,
        newLearningBreakpointSavedAt: now,
        updatedAt: now,
      );
    }

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 复述完成时递增总遍数（+1）
  Future<void> incrementRetellPassCount(String audioItemId) async {
    final progress = state.progressMap[audioItemId];
    if (progress == null) return;

    final updated = progress.copyWith(
      retellPassCount: (progress.retellPassCount ?? 0) + 1,
      updatedAt: DateTime.now(),
    );

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 保存精听断点句子索引
  Future<void> saveIntensiveListenSentenceIndex(
    String audioItemId,
    int? sentenceIndex, {
    required bool isFreePlay,
  }) async {
    final progress = await ensureProgress(audioItemId);
    final now = DateTime.now();

    LearningProgress updated;
    if (isFreePlay) {
      updated = progress.copyWith(
        freePlayIntensiveListenSentenceIndex: sentenceIndex,
        clearFreePlayIntensiveListenSentenceIndex: sentenceIndex == null,
        freePlayBreakpointSavedAt: now,
        updatedAt: now,
      );
    } else {
      updated = progress.copyWith(
        intensiveListenSentenceIndex: sentenceIndex,
        clearIntensiveListenSentenceIndex: sentenceIndex == null,
        newLearningBreakpointSavedAt: now,
        updatedAt: now,
      );
    }

    await _persistProgress(updated);

    final newMap = Map<String, LearningProgress>.from(state.progressMap);
    newMap[audioItemId] = updated;
    state = state.copyWith(progressMap: newMap);
  }

  /// 将进度持久化到数据库
  Future<void> _persistProgress(LearningProgress progress) async {
    final dao = ref.read(learningProgressDaoProvider);
    await dao.upsert(
      db.LearningProgressesCompanion(
        audioItemId: Value(progress.audioItemId),
        currentStage: Value(progress.currentStage.key),
        currentSubStage: Value(progress.currentSubStage.key),
        difficulty: Value(progress.difficulty.value),
        firstLearnCompletedAt: Value(progress.firstLearnCompletedAt),
        lastStageCompletedAt: Value(progress.lastStageCompletedAt),
        currentStageStartedAt: Value(progress.currentStageStartedAt),
        totalStudyDurationMs: Value(progress.totalStudyDurationMs),
        blindListenPassCount: Value(progress.blindListenPassCount),
        intensiveListenDifficultCount: Value(
          progress.intensiveListenDifficultCount,
        ),
        intensiveListenPassCount: Value(progress.intensiveListenPassCount),
        shadowingPassCount: Value(progress.shadowingPassCount),
        blindListenSentenceIndex: Value(progress.blindListenSentenceIndex),
        freePlayBlindListenSentenceIndex: Value(
          progress.freePlayBlindListenSentenceIndex,
        ),
        intensiveListenSentenceIndex: Value(
          progress.intensiveListenSentenceIndex,
        ),
        shadowingSentenceIndex: Value(progress.shadowingSentenceIndex),
        difficultPracticeSentenceIndex: Value(
          progress.difficultPracticeSentenceIndex,
        ),
        retellSentenceIndex: Value(progress.retellSentenceIndex),
        retellPassCount: Value(progress.retellPassCount),
        freePlayIntensiveListenSentenceIndex: Value(
          progress.freePlayIntensiveListenSentenceIndex,
        ),
        freePlayShadowingSentenceIndex: Value(
          progress.freePlayShadowingSentenceIndex,
        ),
        freePlayDifficultPracticeSentenceIndex: Value(
          progress.freePlayDifficultPracticeSentenceIndex,
        ),
        freePlayRetellSentenceIndex: Value(
          progress.freePlayRetellSentenceIndex,
        ),
        newLearningBreakpointSavedAt: Value(
          progress.newLearningBreakpointSavedAt,
        ),
        freePlayBreakpointSavedAt: Value(progress.freePlayBreakpointSavedAt),
        updatedAt: Value(progress.updatedAt),
        skippedSubStages: Value(
          _encodeSkippedKeys(progress.skippedSubStageKeys),
        ),
        isPaused: Value(progress.isPaused),
        manualUnlockAt: Value(progress.manualUnlockAt),
        planVersionsJson: Value(
          _encodePlanVersions(progress.planVersionsByStage),
        ),
      ),
    );
  }

  /// notifier 内部专用：按 progress 派生 plan，避免 notifier→family→notifier
  /// 的循环依赖（family 内部 watch notifier state 会触发循环错误）。
  /// UI 侧仍走 [learningPlanForAudioProvider]。
  LearningPlan _planFor(LearningProgress progress) =>
      LearningPlan.standard(stagePlanVersions: progress.planVersionsByStage);

  /// 日志用：当前大阶段各计划子步骤的处理状态，格式 `sub=done|skip|todo`。
  ///
  /// 大阶段内可乱序完成，推进是否正确取决于各步骤状态，日志里一并输出便于核对。
  String _stageStatusForLog(
    LearningProgress progress,
    Set<String> completedKeys,
  ) {
    final stage = progress.currentStage;
    return _planFor(progress)
        .subStagesFor(stage)
        .map((sub) {
          final status = progress.isSubStageCompleted(stage, sub, completedKeys)
              ? 'done'
              : progress.isSubStageSkipped(stage, sub)
              ? 'skip'
              : 'todo';
          return '${sub.key}=$status';
        })
        .join(',');
  }

  /// 序列化跳过集合：以 ',' 拼接；空集合 → 空字符串。
  static String _encodeSkippedKeys(Set<String> keys) =>
      keys.isEmpty ? '' : keys.join(',');

  /// 反序列化跳过集合；兼容历史 NULL / 空串。
  static Set<String> _decodeSkippedKeys(String raw) {
    if (raw.isEmpty) return const {};
    return raw.split(',').where((e) => e.isNotEmpty).toSet();
  }

  /// 序列化 plan 版本 map：JSON object，key=stage.key、value=版本号。
  static String _encodePlanVersions(Map<LearningStage, int> map) =>
      jsonEncode({for (final e in map.entries) e.key.key: e.value});

  /// 反序列化 plan 版本 map；兼容空字符串 / `{}` / 损坏 JSON。
  ///
  /// 忽略：(a) 未知 stage key；(b) `completed` 这一项（completed 没有 plan，
  /// 历史 baseline 可能误存 `"completed":1`，下次 persist 时自然清理）。
  ///
  /// 损坏 JSON 会记日志（避免静默重置 snapshot），返回空 map 让上层走兜底。
  static Map<LearningStage, int> _decodePlanVersions(String raw) {
    if (raw.isEmpty || raw == '{}') return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) {
        AppLogger.log(
          'LearningProgress',
          'planVersionsJson decode: non-object value, ignoring: $raw',
        );
        return const {};
      }
      final stageByKey = {for (final s in LearningStage.values) s.key: s};
      final result = <LearningStage, int>{};
      decoded.forEach((k, v) {
        if (k is! String || v is! int) return;
        final stage = stageByKey[k];
        if (stage == null || stage == LearningStage.completed) return;
        result[stage] = v;
      });
      return result;
    } catch (e) {
      AppLogger.log(
        'LearningProgress',
        'planVersionsJson decode failed: $e, raw=$raw',
      );
      return const {};
    }
  }

  /// 从数据库行转换为模型
  LearningProgress _fromDbRow(db.LearningProgressesData row) {
    final stage = LearningStage.fromKey(row.currentStage);
    final normalizedSubStage = _normalizeSubStageForStage(
      stage: stage,
      rawSubStageKey: row.currentSubStage,
    );

    return LearningProgress(
      audioItemId: row.audioItemId,
      currentStage: stage,
      currentSubStage: normalizedSubStage,
      difficulty: DifficultyLevel.fromValue(row.difficulty),
      firstLearnCompletedAt: row.firstLearnCompletedAt,
      lastStageCompletedAt: row.lastStageCompletedAt,
      currentStageStartedAt: row.currentStageStartedAt,
      totalStudyDurationMs: row.totalStudyDurationMs,
      blindListenPassCount: row.blindListenPassCount,
      intensiveListenDifficultCount: row.intensiveListenDifficultCount,
      intensiveListenPassCount: row.intensiveListenPassCount,
      shadowingPassCount: row.shadowingPassCount,
      blindListenSentenceIndex: row.blindListenSentenceIndex,
      intensiveListenSentenceIndex: row.intensiveListenSentenceIndex,
      shadowingSentenceIndex: row.shadowingSentenceIndex,
      difficultPracticeSentenceIndex: row.difficultPracticeSentenceIndex,
      retellSentenceIndex: row.retellSentenceIndex,
      retellPassCount: row.retellPassCount,
      freePlayBlindListenSentenceIndex: row.freePlayBlindListenSentenceIndex,
      freePlayIntensiveListenSentenceIndex:
          row.freePlayIntensiveListenSentenceIndex,
      freePlayShadowingSentenceIndex: row.freePlayShadowingSentenceIndex,
      freePlayDifficultPracticeSentenceIndex:
          row.freePlayDifficultPracticeSentenceIndex,
      freePlayRetellSentenceIndex: row.freePlayRetellSentenceIndex,
      newLearningBreakpointSavedAt: row.newLearningBreakpointSavedAt,
      freePlayBreakpointSavedAt: row.freePlayBreakpointSavedAt,
      updatedAt: row.updatedAt,
      skippedSubStageKeys: _decodeSkippedKeys(row.skippedSubStages),
      isPaused: row.isPaused,
      manualUnlockAt: row.manualUnlockAt,
      planVersionsByStage: _decodePlanVersions(row.planVersionsJson),
    );
  }

  /// 复习阶段兼容旧子步骤键，避免枚举扩展后旧数据无法推进。
  ///
  /// 兼容规则：把数据库里的 raw key 归一为该 stage 在 v1 / v2 plan 中**合法**
  /// 的 substage（v1 ∪ v2 并集，与 `LearningStage.allSubStages` 一致）。
  /// 已合法的项原样保留；旧版废弃 key（如 `retell` / `listenAndRepeat`）映射
  /// 到该阶段最相近的合法项。
  ///
  /// - firstLearn / completed：保留原有子步骤
  /// - review0：合法 = {difficult, blindListen, reviewRetellParagraph}
  /// - review1-14：合法 = {blindListen, difficult, reviewRetellParagraph}
  /// - review28：合法 = {blindListen, difficult, reviewRetellSummary,
  ///   reviewRetellParagraph}（v1 用 summary，v2 用 paragraph）
  @visibleForTesting
  SubStageType normalizeSubStageForStageForTest({
    required LearningStage stage,
    required String rawSubStageKey,
  }) =>
      _normalizeSubStageForStage(stage: stage, rawSubStageKey: rawSubStageKey);

  SubStageType _normalizeSubStageForStage({
    required LearningStage stage,
    required String rawSubStageKey,
  }) {
    final raw = SubStageType.fromKey(rawSubStageKey);
    if (stage == LearningStage.firstLearn || stage == LearningStage.completed) {
      return raw;
    }

    if (stage == LearningStage.review0) {
      return switch (raw) {
        // 合法项原样保留
        SubStageType.reviewDifficultPractice =>
          SubStageType.reviewDifficultPractice,
        SubStageType.blindListen => SubStageType.blindListen,
        SubStageType.reviewRetellParagraph =>
          SubStageType.reviewRetellParagraph,
        // 废弃 key：映射到段落复述（v1 合法项）
        SubStageType.reviewRetellSummary => SubStageType.reviewRetellParagraph,
        SubStageType.retell => SubStageType.reviewRetellParagraph,
        _ => SubStageType.reviewDifficultPractice,
      };
    }

    if (stage == LearningStage.review28) {
      return switch (raw) {
        // 合法项原样保留：summary（v1）+ paragraph（v2）+ blindListen + difficult
        SubStageType.reviewDifficultPractice =>
          SubStageType.reviewDifficultPractice,
        SubStageType.blindListen => SubStageType.blindListen,
        SubStageType.reviewRetellSummary => SubStageType.reviewRetellSummary,
        SubStageType.reviewRetellParagraph =>
          SubStageType.reviewRetellParagraph,
        // 废弃 key
        SubStageType.listenAndRepeat => SubStageType.reviewDifficultPractice,
        SubStageType.retell => SubStageType.reviewRetellParagraph,
        _ => SubStageType.blindListen,
      };
    }

    // review1 / review2 / review4 / review7 / review14
    return switch (raw) {
      // 合法项原样保留：blindListen + difficult + paragraph
      SubStageType.blindListen => SubStageType.blindListen,
      SubStageType.reviewDifficultPractice =>
        SubStageType.reviewDifficultPractice,
      SubStageType.reviewRetellParagraph => SubStageType.reviewRetellParagraph,
      // 废弃 key
      SubStageType.reviewRetellSummary => SubStageType.reviewRetellParagraph,
      SubStageType.listenAndRepeat => SubStageType.reviewDifficultPractice,
      SubStageType.retell => SubStageType.reviewRetellParagraph,
      _ => SubStageType.blindListen,
    };
  }
}
