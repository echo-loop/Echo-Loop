import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/user_sync/data/cloud_drive_subscription_repository.dart';
import 'package:echo_loop/features/user_sync/data/podcast_subscription_repository.dart';
import 'package:echo_loop/features/user_sync/data/subscription_collection_removal.dart';
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/features/user_sync/widgets/user_sync_prompts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'sync_test_tile.dart';

/// 社区合集 UUID 生成：`collection(3)` → `00000000-0000-4000-8000-000000000003`。
String collection(int index) =>
    '00000000-0000-4000-8000-${index.toString().padLeft(12, '0')}';

/// 一台模拟设备：独立的真实 Drift 数据库、同步服务和界面，与其它设备共享服务端。
///
/// 所有数据库与服务调用都是真实异步操作，widget 测试中需在 `tester.runAsync` 内执行。
class SyncDevice {
  SyncDevice(
    this.name, {
    required this.remoteFor,
    this.userId = 'user-a',
    this.createClientId,
  });

  final String name;

  /// 按账号创建服务端连接；同一服务端可被多台设备共享。
  final SyncRemoteDataSource Function(String userId) remoteFor;

  /// 指定时用于生成 Client ID，模拟复制数据库得到的同一身份。
  final String Function()? createClientId;
  String? userId;
  late final AppDatabase database;
  late final SyncRepository repository;
  late final CommunityCollectionRepository collections;
  late UserSyncService service;
  late final PodcastSubscriptionRepository podcasts;
  late final CloudDriveSubscriptionRepository cloudDrives;
  int cloudDriveRefreshes = 0;
  late ProviderContainer container;
  late final Directory _directory;
  final Dio _apiDio = Dio();
  final ValueNotifier<List<Collection>> visibleCollections = ValueNotifier([]);
  int localRefreshes = 0;
  int contentRefreshes = 0;

  Future<void> open({bool enabled = true}) async {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    repository = SyncRepository(
      database: database,
      createClientId: createClientId,
    );
    _directory = Directory.systemTemp.createTempSync('user-sync-$name-');
    final removal = SubscriptionCollectionRemoval(
      database,
      docsDir: () async => _directory,
    );
    podcasts = PodcastSubscriptionRepository(database, removal);
    cloudDrives = CloudDriveSubscriptionRepository(database, removal);
    collections = CommunityCollectionRepository(
      database: database,
      api: CommunityCollectionApi.withDio(_apiDio),
      removal: removal,
    );
    _createService(enabled: enabled);
  }

  void _createService({required bool enabled}) {
    service = UserSyncService(
      repository: repository,
      collections: collections,
      podcasts: podcasts,
      cloudDrives: cloudDrives,
      // 网盘文件列表依赖网盘接口，这里只计数，列表刷新由网盘合集测试覆盖。
      refreshCloudDrives: () async => cloudDriveRefreshes++,
      createRemote: remoteFor,
      currentUserId: () => userId,
      refreshLocal: _reloadVisible,
      // 内容补全依赖社区目录接口，这里只计数，资料补全由社区内容测试覆盖。
      refreshContent: (_) async => contentRefreshes++,
      enabled: enabled,
    );
    container = ProviderContainer(
      overrides: [userSyncServiceProvider.overrideWithValue(service)],
    );
  }

  /// 模拟应用重启等场景重建同步服务；数据库保持不变。
  Future<void> replaceService({bool enabled = true}) async {
    container.dispose();
    await service.dispose();
    _createService(enabled: enabled);
  }

  Future<void> _reloadVisible() async {
    localRefreshes++;
    visibleCollections.value = await database.collectionDao.getAllActive();
  }

  Future<void> start() {
    final id = userId;
    if (id != null && service.activeUserId != id) {
      container.read(initialSyncPromptProvider.notifier).request(id);
    }
    return service.onSessionChanged(id);
  }

  Future<String> clientId() async =>
      (await repository.getOrCreateClient(userId!)).scope.clientId;

  /// 写入一个社区合集；[audios] 为独占音频 ID，每个音频带一条学习进度。
  Future<void> addCommunity(
    String localId,
    String remoteId, {
    String? name,
    String? owner,
    DateTime? deprecatedAt,
    List<String> audios = const [],
  }) async {
    await database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: localId,
        name: name ?? localId,
        source: const Value('community'),
        remoteId: Value(remoteId),
        syncOwnerUserId: Value(owner),
        deprecatedAt: Value(deprecatedAt),
        createdDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    for (final audio in audios) {
      await addStudiedAudio(localId, audio);
    }
  }

  Future<void> addStudiedAudio(String localId, String audioId) async {
    await database.audioItemDao.upsert(
      AudioItemsCompanion.insert(
        id: audioId,
        name: '已学习 $audioId',
        addedDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await database.collectionDao.addAudio(localId, audioId);
    await database
        .into(database.learningProgresses)
        .insert(
          LearningProgressesCompanion.insert(
            audioItemId: audioId,
            updatedAt: DateTime.utc(2026),
          ),
        );
  }

  Future<Collection?> byRemoteId(String remoteId) =>
      database.collectionDao.getByRemoteId(remoteId);

  Future<bool> hasLearning(String audioId) async {
    final rows = await database
        .customSelect(
          'SELECT 1 FROM learning_progresses WHERE audio_item_id = ?',
          variables: [Variable.withString(audioId)],
        )
        .get();
    return rows.isNotEmpty;
  }

  Future<void> close() async {
    container.dispose();
    await service.dispose();
    await database.close();
    _apiDio.close();
    visibleCollections.dispose();
    if (_directory.existsSync()) _directory.deleteSync(recursive: true);
  }

  /// 设备界面：真实同步按钮、首次选择自动提示，以及本机合集列表。
  Widget view() => UncontrolledProviderScope(
    key: ValueKey('device-$name'),
    container: container,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('设备 $name'),
        const UserSyncPromptListener(),
        const SyncTestTile(),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: visibleCollections,
            builder: (_, rows, _) => ListView(
              children: [
                for (final row in rows)
                  ListTile(
                    dense: true,
                    title: Text(row.name),
                    subtitle: Text(row.syncOwnerUserId == null ? '仅本机' : '已同步'),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
