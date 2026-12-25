import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import 'app_database.dart';
import 'daos/audio_item_dao.dart';
import 'daos/collection_dao.dart';
import 'daos/bookmark_dao.dart';
import 'daos/playback_state_dao.dart';
import 'daos/video_subtitle_mask_dao.dart';
import 'daos/learning_progress_dao.dart';
import 'daos/stage_completion_dao.dart';
import 'daos/tag_dao.dart';
import 'daos/dictionary_cache_dao.dart';
import 'daos/lookup_history_dao.dart';
import 'daos/sentence_ai_cache_dao.dart';
import 'daos/saved_word_dao.dart';
import 'daos/saved_sense_group_dao.dart';
import 'daos/learned_word_form_dao.dart';
import 'daos/daily_study_record_dao.dart';
import 'daos/daily_stage_study_record_dao.dart';
import 'daos/study_statistics_dao.dart';
import 'daos/memory_schedule_dao.dart';
import 'daos/favorite_review_dao.dart';
import '../features/user_sync/providers/study_time_sync_providers.dart';
import '../services/study_time_service.dart';
import '../services/study_activity_gate.dart';
import '../services/app_logger.dart';
import '../providers/audio_library_provider.dart';
import '../providers/collection_provider.dart';
import '../providers/learning_progress_provider.dart';
import '../providers/saved_word_provider.dart';
import '../providers/saved_sense_group_provider.dart';
import '../providers/tag_provider.dart';
import '../providers/learning_session/bookmark_review_provider.dart';
import '../providers/learning_session/learning_session_provider.dart';
import '../providers/learning_session/blind_listen_player_provider.dart';
import '../providers/learning_session/intensive_listen_player_provider.dart';
import '../providers/learning_session/retell_player_provider.dart';
import '../providers/listen_and_repeat/listen_and_repeat_controller.dart';
import '../providers/learning_session/review_difficult_practice_provider.dart';
import '../providers/transcription_task_provider.dart';
import '../providers/study_stats_provider.dart';
import '../providers/study_duration_provider.dart';
import '../providers/study_task_provider.dart';
import '../providers/learned_vocabulary_tracker_provider.dart';
import '../providers/sentence_ai_provider.dart';
import '../providers/dictionary/dictionary_registry.dart';

/// 当前活跃的数据库实例（运行时可切换）。
///
/// 由 [initAppDatabase] 在启动时设置，由 [switchAppDatabase] 在演示模式
/// 切换时更新。Provider 读取此变量以获取当前数据库。
late AppDatabase _appDatabase;

/// 在应用启动时初始化数据库实例。
///
/// 必须在 `runApp()` 之前调用。
void initAppDatabase(AppDatabase db) {
  _appDatabase = db;
}

/// 关闭当前数据库连接。
///
/// 用于演示模式切换：先关闭旧连接，再创建新数据库实例，
/// 避免 Drift "multiple databases" 警告。
Future<void> closeCurrentDatabase({StudyTimeService? studyTimeService}) async {
  try {
    await studyTimeService?.flush();
  } catch (error, stackTrace) {
    AppLogger.log('Database', '关闭前统计 flush 失败，继续切库: $error\n$stackTrace');
  }
  final database = _appDatabase;
  // Drift 的 close() 会先等所有查询流结束，再关闭连接；Riverpod 会暂停没有监听者的
  // StreamProvider，被暂停的订阅收不到结束事件，等待会永久挂起。因此直接等连接关闭，
  // 流的收尾在切库 invalidate 取消这些订阅后自行完成。连接重复关闭是安全的。
  unawaited(
    database.close().then(
      (_) {},
      onError: (Object error, StackTrace stackTrace) {
        AppLogger.log(
          'Database',
          '旧数据库查询流收尾失败 event=database_close_failed errorType=${error.runtimeType}\n$stackTrace',
        );
      },
    ),
  );
  await database.executor.close();
}

/// 运行时切换数据库（如演示模式切换）。
///
/// 设置新实例并显式 invalidate 全部数据相关 Provider。
/// keepAlive 提供者内部使用 `ref.read()` 获取 DAO，不会自动级联，
/// 因此必须在此逐一 invalidate。
///
/// [invalidate] 由调用方传入（通常为 `(p) => ref.invalidate(p)`），
/// 使该函数不依赖 Riverpod 的 Ref / WidgetRef 具体类型（二者均为 sealed，无法在测试中替身）。
///
/// 调用前必须先通过 [closeCurrentDatabase] 关闭旧连接。
void switchAppDatabase(
  AppDatabase newDb,
  void Function(ProviderOrFamily provider) invalidate,
) {
  _appDatabase = newDb;

  // 1. Invalidate 核心数据库提供者
  invalidate(appDatabaseProvider);
  invalidate(studyStatisticsDaoProvider);
  invalidate(studyTimeServiceProvider);

  // 2. 显式 invalidate 所有 keepAlive 数据提供者
  //    （它们用 ref.read() 而非 ref.watch()，不会自动级联）
  invalidate(audioLibraryProvider);
  invalidate(collectionListProvider);
  invalidate(learningProgressProvider);
  invalidate(savedWordListProvider);
  invalidate(savedWordTextsProvider);
  invalidate(savedSenseGroupListProvider);
  invalidate(savedSenseGroupTextsProvider);
  invalidate(tagListProvider);
  invalidate(bookmarkReviewProvider);
  invalidate(learningSessionProvider);
  invalidate(blindListenPlayerProvider);
  invalidate(intensiveListenPlayerProvider);
  invalidate(listenAndRepeatControllerProvider);
  invalidate(retellPlayerProvider);
  invalidate(reviewDifficultPracticeProvider);
  invalidate(transcriptionTaskManagerProvider);

  invalidate(bookmarkListProvider);

  // 3. Invalidate 非 keepAlive 但依赖 DB 的提供者
  invalidate(studyStatsProvider);
  invalidate(studyDurationRecordsProvider);
  invalidate(studyTaskProvider);
  invalidate(learnedVocabularyTrackerProvider);

  // 4. Invalidate AI 缓存提供者（依赖 sentenceAiCacheDao）
  invalidate(sentenceAiNotifierProvider);
  // AI 词典源（keepAlive）持有 L1 内存缓存，切库后须重建以丢弃旧库结果
  invalidate(aiDictionarySourceProvider);
  // 在线词典服务持有缓存 DAO，切库后须重建以指向新库
  invalidate(dictionaryServiceProvider);
}

/// 数据库 Provider
///
/// 启动时通过 [initAppDatabase] 初始化，运行时通过 [switchAppDatabase] 切换。
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  return _appDatabase;
});

/// AudioItem DAO Provider
final audioItemDaoProvider = Provider<AudioItemDao>((ref) {
  return ref.watch(appDatabaseProvider).audioItemDao;
});

/// Collection DAO Provider
final collectionDaoProvider = Provider<CollectionDao>((ref) {
  return ref.watch(appDatabaseProvider).collectionDao;
});

/// Bookmark DAO Provider
final bookmarkDaoProvider = Provider<BookmarkDao>((ref) {
  return ref.watch(appDatabaseProvider).bookmarkDao;
});

/// PlaybackState DAO Provider
final playbackStateDaoProvider = Provider<PlaybackStateDao>((ref) {
  return ref.watch(appDatabaseProvider).playbackStateDao;
});

/// VideoSubtitleMask DAO Provider
final videoSubtitleMaskDaoProvider = Provider<VideoSubtitleMaskDao>((ref) {
  return ref.watch(appDatabaseProvider).videoSubtitleMaskDao;
});

/// LearningProgress DAO Provider
final learningProgressDaoProvider = Provider<LearningProgressDao>((ref) {
  return ref.watch(appDatabaseProvider).learningProgressDao;
});

/// StageCompletion DAO Provider
final stageCompletionDaoProvider = Provider<StageCompletionDao>((ref) {
  return ref.watch(appDatabaseProvider).stageCompletionDao;
});

/// Tag DAO Provider
final tagDaoProvider = Provider<TagDao>((ref) {
  return ref.watch(appDatabaseProvider).tagDao;
});

/// SentenceAiCache DAO Provider
final sentenceAiCacheDaoProvider = Provider<SentenceAiCacheDao>((ref) {
  return ref.watch(appDatabaseProvider).sentenceAiCacheDao;
});

/// DictionaryCache DAO Provider
final dictionaryCacheDaoProvider = Provider<DictionaryCacheDao>((ref) {
  return ref.watch(appDatabaseProvider).dictionaryCacheDao;
});

/// 手动查词历史 DAO Provider
final lookupHistoryDaoProvider = Provider<LookupHistoryDao>((ref) {
  return ref.watch(appDatabaseProvider).lookupHistoryDao;
});

/// SavedWord DAO Provider
final savedWordDaoProvider = Provider<SavedWordDao>((ref) {
  return ref.watch(appDatabaseProvider).savedWordDao;
});

/// SavedSenseGroup DAO Provider
final savedSenseGroupDaoProvider = Provider<SavedSenseGroupDao>((ref) {
  return ref.watch(appDatabaseProvider).savedSenseGroupDao;
});

/// LearnedWordForm DAO Provider
final learnedWordFormDaoProvider = Provider<LearnedWordFormDao>((ref) {
  return ref.watch(appDatabaseProvider).learnedWordFormDao;
});

/// DailyStudyRecord DAO Provider
final dailyStudyRecordDaoProvider = Provider<DailyStudyRecordDao>((ref) {
  return ref.watch(appDatabaseProvider).dailyStudyRecordDao;
});

/// DailyStageStudyRecord DAO Provider
final dailyStageStudyRecordDaoProvider = Provider<DailyStageStudyRecordDao>((
  ref,
) {
  return ref.watch(appDatabaseProvider).dailyStageStudyRecordDao;
});

/// 收藏句子列表 Provider（流式，keepAlive）
///
/// 监听所有收藏书签的变化（含音频名称），按音频分组。
/// keepAlive 避免切换 tab 时重新订阅导致闪烁。
final bookmarkListProvider = StreamProvider<List<BookmarkWithAudio>>((ref) {
  final dao = ref.watch(bookmarkDaoProvider);
  return dao.watchAllWithAudioName();
});

/// MemoryScheduler DAO Provider。
final memoryScheduleDaoProvider = Provider<MemoryScheduleDao>((ref) {
  return ref.watch(appDatabaseProvider).memoryScheduleDao;
});

/// 收藏复习队列直接查询已到期调度及对应收藏内容的 DAO Provider。
final favoriteReviewDaoProvider = Provider<FavoriteReviewDao>((ref) {
  return ref.watch(appDatabaseProvider).favoriteReviewDao;
});

/// StudyTimeService Provider。学习时长记入当前同步身份，待传操作与写入同事务提交。
final studyTimeServiceProvider = Provider<StudyTimeService>((ref) {
  final service = StudyTimeService(
    ref.watch(dailyStudyRecordDaoProvider),
    ref.watch(dailyStageStudyRecordDaoProvider),
    statisticsDao: ref.watch(studyStatisticsDaoProvider),
    ownership: ref.watch(studyTimeSyncOutboxProvider),
  );
  // 关闭事件流，避免切库或销毁后订阅方仍持有旧 service。
  ref.onDispose(() => unawaited(service.dispose()));
  return service;
});

/// 学习统计唯一写入 DAO Provider。
final studyStatisticsDaoProvider = Provider<StudyStatisticsDao>((ref) {
  return ref.watch(appDatabaseProvider).studyStatisticsDao;
});

/// 学习计时器使用的 App 生命周期状态 Provider。
final studyActivityGateProvider = Provider<StudyActivityGate>((ref) {
  final gate = StudyActivityGate();
  ref.onDispose(gate.dispose);
  return gate;
});
