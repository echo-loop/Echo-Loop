import 'dart:io';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart'
    hide MemoryReviewEvent, MemorySchedule;
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/memory_scheduler/adapters/fsrs/fsrs_memory_model_adapter.dart';
import 'package:echo_loop/features/memory_scheduler/application/default_memory_scheduler.dart';
import 'package:echo_loop/features/memory_scheduler/application/memory_model_registry.dart';
import 'package:echo_loop/features/memory_scheduler/application/memory_scheduler.dart';
import 'package:echo_loop/features/memory_scheduler/config/memory_profiles.dart';
import 'package:echo_loop/features/memory_scheduler/data/drift_memory_schedule_repository.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_namespaces.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_rating.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_review_event.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_schedule.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_scheduler_commands.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_subject_ref.dart';
import 'package:echo_loop/features/user_sync/application/favorite_review_sync.dart';
import 'package:echo_loop/features/user_sync/application/favorite_schedule_sync.dart';
import 'package:echo_loop/features/user_sync/application/favorite_sync_outbox.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/favorite_review_sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/domain/user_sync_settings.dart';
import 'package:uuid/uuid.dart';

import 'memory_sync_server.dart';

/// 社区音频的远端 UUID，收藏与复习的音频身份。
const reviewRemoteAudio = '7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e';

/// 一台带收藏与复习调度的模拟设备：独立的真实 Drift 数据库、记忆调度和同步服务，
/// 与其它设备共享 [MemoryServer]。收藏写入按生命周期入口的顺序执行：
/// 本机写入与出站同事务，再确保调度。
class ReviewSyncDevice {
  ReviewSyncDevice(
    this.name, {
    required this.server,
    this.userId = 'user-a',
    this.enabled = true,
  }) : ownerUserId = userId;

  final String name;
  final MemoryServer server;
  String? userId;

  /// 本机数据的归属账号；退出登录后不变。为空时收藏改动不留操作记录，用于模拟旧版本。
  String? ownerUserId;

  /// 总开关；修改后需同时调用 [UserSyncService.setEnabled]。收藏改动不受它影响，照常入队。
  bool enabled;

  /// 用户开启的同步内容；修改后需 [restartService] 生效（模拟升级或设置变化后重启）。
  Set<UserSyncCategory> categories = UserSyncCategory.values.toSet();

  /// 模拟合集内容补全；为空时不补全。
  Future<void> Function(String localCollectionId)? onRefreshContent;

  /// 设备时钟：评分事件与调度的创建时间取自这里，测试可推进。
  DateTime now = DateTime.utc(2026, 12, 1, 8);

  late final AppDatabase database;
  late final SyncRepository repository;
  late final FavoriteSyncRepository favorites;
  late final FavoriteSyncOutbox favoriteOutbox;
  late final FavoriteReviewSyncRepository reviews;
  late final FavoriteReviewSyncOutbox reviewOutbox;
  late final DriftMemoryScheduleRepository schedules;
  late final MemoryScheduler scheduler;
  late UserSyncService service;
  late final Directory _directory;
  final Dio _apiDio = Dio();

  Future<void> open() async {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    repository = SyncRepository(
      database: database,
      createClientId: () => 'client-$name-${const Uuid().v4()}',
    );
    favorites = FavoriteSyncRepository(database: database, now: () => now);
    favoriteOutbox = FavoriteSyncOutbox(
      repository: repository,
      favorites: favorites,
      ownerUserId: () => ownerUserId,
    );
    reviews = FavoriteReviewSyncRepository(
      database: database,
      favorites: favorites,
      now: () => now,
    );
    reviewOutbox = FavoriteReviewSyncOutbox(
      repository: repository,
      reviews: reviews,
      activeUserId: () => userId,
      isSyncEnabled: () => enabled,
    );
    schedules = DriftMemoryScheduleRepository(
      database,
      reviewListener: reviewOutbox,
    );
    scheduler = DefaultMemoryScheduler(
      repository: schedules,
      profileRegistry: kMemoryProfileRegistry,
      modelRegistry: StaticMemoryModelRegistry(<FsrsMemoryModelAdapter>[
        FsrsMemoryModelAdapter(),
      ]),
      idGenerator: _UuidGenerator(),
      clock: Clock(() => now),
    );
    _directory = Directory.systemTemp.createTempSync('review-sync-$name-');
    service = createService();
  }

  UserSyncService createService() => UserSyncService(
    repository: repository,
    collections: CommunityCollectionRepository(
      database: database,
      api: CommunityCollectionApi.withDio(_apiDio),
      docsDir: () async => _directory,
    ),
    createRemote: (_) => server,
    currentUserId: () => userId,
    refreshLocal: () async {},
    refreshContent: (localId) async => onRefreshContent?.call(localId),
    enabled: enabled,
    categories: categories,
    favorites: favorites,
    favoriteOutbox: favoriteOutbox,
    favoriteSchedules: (changes) => applyFavoriteScheduleChanges(
      scheduler,
      favorites,
      changes,
      now: () => now,
    ),
    favoriteReviews: reviews,
    favoriteReviewOutbox: reviewOutbox,
  );

  /// 重建同步服务（模拟升级后重启）；数据库保持不变。
  Future<void> restartService() async {
    await service.dispose();
    service = createService();
  }

  /// 启动会话；云端已有历史时按合并完成首次选择。
  Future<void> start() async {
    await service.onSessionChanged(userId);
    if (service.state.awaitingChoice) {
      await service.chooseInitialStrategy(InitialSyncStrategy.merge);
    }
  }

  Future<void> sync() => service.requestSync(reason: 'manual');

  /// 写入本机的社区音频（收藏的来源）；收藏晚到场景中可推迟调用。
  Future<void> addAudio({String audioId = 'audio-1'}) => database
      .into(database.audioItems)
      .insert(
        AudioItemsCompanion.insert(
          id: audioId,
          name: '社区音频',
          addedDate: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          remoteAudioId: const Value(reviewRemoteAudio),
        ),
      );

  /// 把本机音频放进一个已订阅的社区合集（归当前账号），用于取消订阅场景。
  Future<void> addCommunityCollection(
    String localId,
    String remoteId, {
    String audioId = 'audio-1',
  }) async {
    await database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: localId,
        name: '社区合集',
        source: const Value('community'),
        remoteId: Value(remoteId),
        syncOwnerUserId: Value(userId),
        createdDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await database.collectionDao.addAudio(localId, audioId);
  }

  /// 写入一个已在本机的网盘合集（不参与订阅同步，只用于收藏身份）。
  Future<void> addCloudCollection({String id = 'drive'}) =>
      database.collectionDao.upsert(
        CollectionsCompanion.insert(
          id: id,
          name: 'BBC',
          source: const Value('cloudDrive'),
          cloudProvider: const Value('baidu'),
          cloudAccountId: const Value('123456'),
          cloudFolderPath: const Value('/英语/BBC'),
          createdDate: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );

  /// 写入网盘合集中的一个文件。
  Future<void> addCloudItem(String audioId, String fileId) async {
    final url = Value('cloud://baidu/123456/$fileId');
    await database
        .into(database.audioItems)
        .insert(
          AudioItemsCompanion.insert(
            id: audioId,
            name: fileId,
            addedDate: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
            podcastEpisodeGuid: url,
            podcastEnclosureUrl: url,
          ),
        );
    await database.collectionDao.addAudio('drive', audioId);
  }

  /// 收藏一个句子（与生命周期入口相同：本机写入与出站同事务，再确保调度）。
  Future<MemorySubjectRef> favoriteSentence(
    String subjectId, {
    String audioId = 'audio-1',
  }) async {
    await database.transaction(() async {
      await database
          .into(database.bookmarks)
          .insert(
            BookmarksCompanion(
              audioItemId: Value(audioId),
              memorySubjectId: Value(subjectId),
              sentenceText: const Value('Hello there.'),
              startTime: const Value(1),
              endTime: const Value(3),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await favoriteOutbox.sentenceChanged(subjectId);
    });
    final subject = sentenceSubject(subjectId);
    await scheduler.ensureSchedule(
      EnsureMemoryScheduleCommand(
        subject: subject,
        profile: kFsrsDefaultProfileRef,
        occurredAt: now,
      ),
    );
    return subject;
  }

  /// 收藏一个单词；单词的记忆主体由本机生成。
  Future<MemorySubjectRef> favoriteWord(
    String word, {
    String audioId = 'audio-1',
  }) async {
    final subjectId = const Uuid().v4();
    await database.transaction(() async {
      await database
          .into(database.savedWords)
          .insert(
            SavedWordsCompanion(
              word: Value(word),
              memorySubjectId: Value(subjectId),
              audioItemId: Value(audioId),
              sentenceStartMs: const Value(1000),
              sentenceEndMs: const Value(3000),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
      await favoriteOutbox.wordChanged(word);
    });
    final subject = MemorySubjectRef(
      namespace: kSavedWordOrPhraseNamespace,
      subjectId: subjectId,
    );
    await scheduler.ensureSchedule(
      EnsureMemoryScheduleCommand(
        subject: subject,
        profile: kFsrsDefaultProfileRef,
        occurredAt: now,
      ),
    );
    return subject;
  }

  /// 写入一条本地导入的音频，其上的收藏没有同步身份。
  Future<void> addImportedAudio(String audioId) => database
      .into(database.audioItems)
      .insert(
        AudioItemsCompanion.insert(
          id: audioId,
          name: '本地导入',
          addedDate: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
        ),
      );

  /// 用真实 DAO 收藏单词与意群（含重新收藏），写入与出站同事务。[audioId] 为空表示从词典页收藏。
  Future<void> saveVocabulary({
    required String word,
    required String phrase,
    String? audioId,
  }) => database.transaction(() async {
    final sentenceStartMs = audioId == null ? null : 1000;
    final sentenceEndMs = audioId == null ? null : 3000;
    final sentenceText = audioId == null ? null : 'Hello there.';
    await database.savedWordDao.saveWord(
      word: word,
      audioItemId: audioId,
      sentenceText: sentenceText,
      sentenceStartMs: sentenceStartMs,
      sentenceEndMs: sentenceEndMs,
    );
    await favoriteOutbox.wordChanged(word);
    // 与应用入口一致：意群必须有来源音频，词典页只能收藏单词。
    if (audioId == null) return;
    await database.savedSenseGroupDao.saveSenseGroup(
      phraseText: phrase,
      displayText: phrase,
      audioItemId: audioId,
      sentenceText: sentenceText,
      sentenceStartMs: sentenceStartMs,
      sentenceEndMs: sentenceEndMs,
    );
    await favoriteOutbox.senseGroupChanged(phrase);
  });

  /// 用真实 DAO 取消收藏单词与意群，写入与出站同事务。
  Future<void> removeVocabulary({
    required String word,
    required String phrase,
  }) => database.transaction(() async {
    await database.savedWordDao.removeWord(word);
    await favoriteOutbox.wordChanged(word);
    await database.savedSenseGroupDao.removeSenseGroup(phrase);
    await favoriteOutbox.senseGroupChanged(phrase);
  });

  /// 从回收站恢复单词与意群，写入与出站同事务。
  Future<void> restoreVocabulary({
    required String word,
    required String phrase,
  }) => database.transaction(() async {
    await database.savedWordDao.restoreWord(word);
    await favoriteOutbox.wordChanged(word);
    await database.savedSenseGroupDao.restoreSenseGroup(phrase);
    await favoriteOutbox.senseGroupChanged(phrase);
  });

  /// 取消收藏句：进入回收站并入队删除，归档调度（与生命周期入口一致）。
  Future<void> removeSentence(String subjectId) async {
    await database.transaction(() async {
      await (database.update(database.bookmarks)
            ..where((row) => row.memorySubjectId.equals(subjectId)))
          .write(BookmarksCompanion(deletedAt: Value(now)));
      await favoriteOutbox.sentenceChanged(subjectId);
    });
    final schedule = await scheduler.getSchedule(sentenceSubject(subjectId));
    await scheduler.archive(
      ArchiveMemoryScheduleCommand(
        subject: schedule!.subject,
        archivedAt: now,
        expectedRevision: schedule.revision,
      ),
    );
  }

  /// 清空回收站：只清理本机行，不经过出站入口（与应用一致）。
  Future<void> emptyRecycleBin() async {
    await database.bookmarkDao.permanentlyDeleteAllDeleted();
    await database.savedWordDao.permanentlyDeleteAllDeleted();
    await database.savedSenseGroupDao.permanentlyDeleteAllDeleted();
  }

  /// 编辑单词的显示文本，写入与出站同事务。
  Future<void> editWord(String word, String displayText) =>
      database.transaction(() async {
        await database.savedWordDao.updateDisplayText(word, displayText);
        await favoriteOutbox.wordChanged(word);
      });

  /// 从回收站恢复收藏句：恢复调度并入队上传（与生命周期入口一致）。
  Future<void> restoreSentence(String subjectId) async {
    final schedule = await scheduler.getSchedule(sentenceSubject(subjectId));
    await scheduler.restore(
      RestoreMemoryScheduleCommand(
        subject: schedule!.subject,
        restoredAt: now,
        expectedRevision: schedule.revision,
      ),
    );
    await database.transaction(() async {
      await (database.update(database.bookmarks)
            ..where((row) => row.memorySubjectId.equals(subjectId)))
          .write(const BookmarksCompanion(deletedAt: Value(null)));
      await favoriteOutbox.sentenceChanged(subjectId);
    });
  }

  MemorySubjectRef sentenceSubject(String subjectId) => MemorySubjectRef(
    namespace: kSavedSentenceNamespace,
    subjectId: subjectId,
  );

  /// 评分一次；时间取设备时钟。
  Future<void> review(
    MemorySubjectRef subject, {
    MemoryRating rating = MemoryRating.good,
  }) async {
    final schedule = (await scheduler.getSchedule(subject))!;
    await scheduler.review(
      ReviewMemoryCommand(
        subject: subject,
        rating: rating,
        reviewedAt: now,
        responseTime: const Duration(seconds: 3),
        operationId: const Uuid().v4(),
        expectedRevision: schedule.revision,
      ),
    );
  }

  Future<MemorySchedule?> scheduleOf(MemorySubjectRef subject) =>
      scheduler.getSchedule(subject);

  /// 单词在本机的记忆主体（每台设备各自生成）。
  Future<MemorySubjectRef?> wordSubject(String word) async {
    final row = await favorites.savedWordByKey(word);
    final subjectId = row?.memorySubjectId;
    return subjectId == null
        ? null
        : MemorySubjectRef(
            namespace: kSavedWordOrPhraseNamespace,
            subjectId: subjectId,
          );
  }

  Future<List<MemoryReviewEvent>> eventsOf(MemorySubjectRef subject) async {
    final schedule = await scheduleOf(subject);
    return schedule == null ? const [] : schedules.getEvents(schedule.id);
  }

  Future<int> pendingCount() => service.pendingCount();

  Future<void> close() async {
    await service.dispose();
    await database.close();
    _apiDio.close();
    if (_directory.existsSync()) _directory.deleteSync(recursive: true);
  }
}

final class _UuidGenerator implements MemoryIdGenerator {
  @override
  String newId() => const Uuid().v4();
}
