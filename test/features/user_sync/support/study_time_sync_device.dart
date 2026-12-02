import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/daos/study_statistics_dao.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/user_sync/application/study_time_sync.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/account_study_data_cleaner.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/models/study_stage.dart';
import 'package:echo_loop/services/study_time_service.dart';
import 'package:uuid/uuid.dart';

import 'memory_sync_server.dart';

/// 一台记录学习时长的模拟设备：独立的真实 Drift 数据库、学习统计服务与同步服务，
/// 与其它设备共享 [MemoryServer]。学习时长经 [StudyTimeService] 写入，与应用中
/// 学习任务的写入入口相同。
class StudyTimeSyncDevice {
  StudyTimeSyncDevice(
    this.name, {
    required this.server,
    this.userId = 'user-a',
    this.enabled = true,
  });

  final String name;
  final MemoryServer server;
  String? userId;

  /// 同步开关；修改后需调用 [UserSyncService.setEnabled] 或重建服务。
  bool enabled;

  late final AppDatabase database;
  late final SyncRepository repository;
  late final StudyTimeSyncOutbox outbox;
  late final StudyTimeService studyTime;
  late UserSyncService service;
  late final Directory _directory;
  final Dio _apiDio = Dio();

  StudyStatisticsDao get statistics => database.studyStatisticsDao;

  Future<void> open() async {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    repository = SyncRepository(
      database: database,
      createClientId: () => 'client-$name-${const Uuid().v4()}',
    );
    outbox = StudyTimeSyncOutbox(
      repository: repository,
      statistics: statistics,
      activeUserId: () => userId,
      isSyncEnabled: () => enabled,
    );
    studyTime = StudyTimeService(
      database.dailyStudyRecordDao,
      database.dailyStageStudyRecordDao,
      statisticsDao: statistics,
      ownership: outbox,
    );
    _directory = Directory.systemTemp.createTempSync('study-time-sync-$name-');
    service = createService();
  }

  UserSyncService createService() => UserSyncService(
    repository: repository,
    accountStudyData: AccountStudyDataCleaner(database: database),
    collections: CommunityCollectionRepository(
      database: database,
      api: CommunityCollectionApi.withDio(_apiDio),
      docsDir: () async => _directory,
    ),
    createRemote: (_) => server,
    currentUserId: () => userId,
    refreshLocal: () async {},
    refreshContent: (_) async {},
    enabled: enabled,
    studyTimeOutbox: outbox,
    studyStatistics: statistics,
  );

  /// 重建同步服务（模拟重启）；数据库保持不变。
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

  /// 记录一段学习（与学习任务相同的写入入口）。
  Future<void> study(
    DateTime date,
    StudyStage stage, {
    required int milliseconds,
    int inputMilliseconds = 0,
  }) => studyTime.recordSessionDurations(
    studyDuration: Duration(milliseconds: milliseconds),
    inputDuration: Duration(milliseconds: inputMilliseconds),
    stage: stage,
    date: date,
  );

  /// 某日的派生合计学习时长（毫秒）；没有记录时为 0。
  Future<int> dailyTotal(DateTime date) async =>
      (await database.dailyStudyRecordDao.getByDate(date))
          ?.studyTimeMilliseconds ??
      0;

  /// 某日各阶段的派生合计学习时长（毫秒）。
  Future<Map<StudyStage, int>> stageTotals(DateTime date) async => {
    for (final row in await database.dailyStageStudyRecordDao.getByDate(date))
      row.stage: row.studyTimeMilliseconds,
  };

  /// 当前账号的同步设备标识。
  Future<String> clientId() async =>
      (await repository.getOrCreateClient(userId!)).scope.clientId;

  Future<int> pendingCount() => service.pendingCount();

  Future<void> close() async {
    await service.dispose();
    await studyTime.dispose();
    await database.close();
    _apiDio.close();
    if (_directory.existsSync()) _directory.deleteSync(recursive: true);
  }
}
