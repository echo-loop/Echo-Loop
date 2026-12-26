import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/data/audio_progress_sync.dart';
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/audio_progress_payload.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:echo_loop/features/user_sync/domain/sync_snapshot_order.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';

void main() {
  for (final origin in ['community', 'podcast', 'cloudDrive']) {
    final podcast = origin == 'podcast';
    final cloud = origin == 'cloudDrive';
    final inCollection = podcast || cloud;
    const cloudUrl = 'cloud://baidu/123456/987654321.mp3';
    test('$origin：两台设备合并进度、断点与阶段记录，重放保持幂等', () async {
      final devices = <AudioProgressSync>[];
      final now = DateTime.utc(2026, 12, 3);
      for (final id in ['source', 'target']) {
        final db = AppDatabase(
          NativeDatabase.memory(setup: configureAppDatabaseConnection),
        );
        addTearDown(db.close);
        await db
            .into(db.audioItems)
            .insert(
              AudioItemsCompanion.insert(
                id: id,
                name: id,
                addedDate: now,
                updatedAt: now,
                podcastEpisodeGuid: podcast
                    ? const Value('测试单集')
                    : cloud
                    ? const Value(cloudUrl)
                    : const Value.absent(),
                remoteAudioId: inCollection
                    ? const Value.absent()
                    : const Value('7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e'),
              ),
            );
        if (inCollection) {
          await db
              .into(db.collections)
              .insert(
                CollectionsCompanion.insert(
                  id: id,
                  name: '节目',
                  createdDate: now,
                  updatedAt: now,
                  source: Value(origin),
                  podcastInputUrl: podcast
                      ? const Value('https://example.org/show.rss')
                      : const Value.absent(),
                  cloudProvider: cloud
                      ? const Value('baidu')
                      : const Value.absent(),
                  cloudAccountId: cloud
                      ? const Value('123456')
                      : const Value.absent(),
                  cloudFolderPath: cloud
                      ? const Value('/英语/BBC')
                      : const Value.absent(),
                ),
              );
          await db
              .into(db.collectionAudioItems)
              .insert(
                CollectionAudioItemsCompanion.insert(
                  collectionId: id,
                  audioItemId: id,
                  addedAt: now,
                ),
              );
        }
        devices.add(
          AudioProgressSync(
            db,
            FavoriteSyncRepository(database: db),
            SyncRepository(database: db),
          ),
        );
      }
      final source = devices.first;
      final target = devices.last;
      final db = source.db;
      await db
          .into(db.learningProgresses)
          .insert(
            LearningProgressesCompanion.insert(
              audioItemId: 'source',
              updatedAt: now,
              blindListenPassCount: const Value(3),
            ),
          );
      await db
          .into(db.playbackStates)
          .insert(
            PlaybackStatesCompanion.insert(
              audioItemId: 'source',
              positionMs: 1234,
              savedAt: now,
            ),
          );
      await db
          .into(db.stageCompletions)
          .insert(
            StageCompletionsCompanion.insert(
              audioItemId: 'source',
              stage: 'firstLearn',
              subStage: 'blindListen',
              completedAt: now,
            ),
          );
      final scope = (await source.repository.getOrCreateClient('user')).scope;
      for (final type in AudioProgressSync.types) {
        await source.reconcile(type, scope, []);
      }
      final mutations = await source.repository.pendingMutations(scope);
      expect(mutations, hasLength(3));
      if (cloud) {
        // 与服务端使用同一固定样例，核对两端的自然键派生规则。
        expect(
          mutations
              .firstWhere((e) => e.mutation.entityType == audioProgressType)
              .mutation
              .naturalKey,
          'cloud_drive/bc2e4fca3fbee0e85bbdce6f31d2475b31b3e40ddd574864b26b144cb76d8ee4',
        );
      }
      final records = [
        for (final entry in mutations)
          target.handlers
              .singleWhere(
                (handler) => handler.entityType == entry.mutation.entityType,
              )
              .decode(
                SyncRemoteRecord.fromJson({
                  'entityType': entry.mutation.entityType,
                  'naturalKey': entry.mutation.naturalKey,
                  'entityId': 'remote-${entry.mutation.mutationId}',
                  'operation': 'upsert',
                  'data': {...entry.mutation.data, 'serverVersion': 1},
                }),
              ),
      ];
      if (podcast) {
        final remoteScope = (await target.repository.getOrCreateClient('user'))
            .scope;
        await target.db.delete(target.db.collectionAudioItems).go();
        for (final record in records) {
          await target.repository.saveAuthoritativeRecord(remoteScope, record);
        }
        await target.project(records);
        expect(await target.db.select(target.db.playbackStates).get(), isEmpty);
        await target.projectNewMaterials(remoteScope);
        await target.db
            .into(target.db.collectionAudioItems)
            .insert(
              CollectionAudioItemsCompanion.insert(
                collectionId: 'target',
                audioItemId: 'target',
                addedAt: now,
              ),
            );
        await target.projectNewMaterials(remoteScope);
        expect(
          await target.db.select(target.db.playbackStates).get(),
          hasLength(1),
        );
      }
      await target.project(records);
      await target.project(records);
      expect(
        (await target.db.select(target.db.learningProgresses).getSingle())
            .blindListenPassCount,
        3,
      );
      expect(
        (await target.db.select(target.db.playbackStates).getSingle())
            .positionMs,
        1234,
      );
      expect(
        (await target.db.select(target.db.stageCompletions).getSingle())
            .audioItemId,
        'target',
      );
      await source.repository.saveInitialPlan(
        scope,
        InitialSyncPlan(
          strategy: InitialSyncStrategy.merge,
          entityTypes: AudioProgressSync.types.toSet(),
        ).encode(),
      );
      await expectLater(
        source.clearProgress('user', 'source', () async {
          throw StateError('模拟本机清理失败');
        }),
        throwsStateError,
      );
      expect(await source.repository.pendingMutations(scope), hasLength(3));
      expect(await db.select(db.playbackStates).get(), hasLength(1));
      await source.clearProgress(
        'user',
        'source',
        () => db.learningProgressDao.deleteByAudioId('source'),
      );
      final deletes = (await source.repository.pendingMutations(scope))
          .where((e) => e.mutation.action == 'delete')
          .toList();
      expect(deletes, hasLength(2));
      await target.project([
        for (final entry in deletes)
          SyncAuthoritativeRecord(
            entityType: entry.mutation.entityType,
            naturalKey: entry.mutation.naturalKey,
            entityId: null,
            serverVersion: 2,
            deleted: true,
            data: entry.mutation.data,
          ),
      ]);
      expect(
        await target.db.select(target.db.learningProgresses).get(),
        isEmpty,
      );
      expect(await target.db.select(target.db.playbackStates).get(), isEmpty);
      expect(
        await target.db.select(target.db.stageCompletions).get(),
        hasLength(1),
      );
    });
  }

  test('网盘合集已到达而文件未列出时，学习进度随占位条目写入', () async {
    final now = DateTime.utc(2026, 12, 3);
    final db = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    addTearDown(db.close);
    final sync = AudioProgressSync(
      db,
      FavoriteSyncRepository(database: db),
      SyncRepository(database: db),
    );
    final scope = (await sync.repository.getOrCreateClient('user')).scope;
    await sync.repository.saveAuthoritativeRecord(
      scope,
      SyncAuthoritativeRecord(
        entityType: audioPositionType,
        naturalKey: 'cloud_drive/bc2e4fca3fbee0e85bbdce6f31d2475b31b3e40ddd574864b26b144cb76d8ee4',
        entityId: 'remote-position',
        serverVersion: 1,
        deleted: false,
        data: {
          ...CloudDriveAudioIdentity(
            folderKey: 'baidu:123456:/英语/BBC',
            fileId: '987654321.mp3',
            fileName: '第一课.mp3',
          ).toFields(),
          'positionMs': 1234,
          'playlistMode': 0,
          'savedAt': syncTimestamp(now),
          'serverVersion': 1,
        },
      ),
    );
    await sync.projectNewMaterials(scope);
    expect(await db.select(db.audioItems).get(), isEmpty);

    await db.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: 'drive',
        name: 'BBC',
        createdDate: now,
        updatedAt: now,
        source: const Value('cloudDrive'),
        cloudProvider: const Value('baidu'),
        cloudAccountId: const Value('123456'),
        cloudFolderPath: const Value('/英语/BBC'),
      ),
    );
    await sync.projectNewMaterials(scope);
    await sync.projectNewMaterials(scope);

    final item = await db.select(db.audioItems).getSingle();
    expect(item.name, '第一课.mp3');
    final position = await db.select(db.playbackStates).getSingle();
    expect((position.audioItemId, position.positionMs), (item.id, 1234));
    expect(sync.changed, isTrue);
  });

  test('媒体进度冲突后按最新云端快照恢复已清除的断点', () async {
    final now = DateTime.utc(2026, 12, 14, 13, 15, 7);
    final db = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    addTearDown(db.close);
    await db
        .into(db.audioItems)
        .insert(
          AudioItemsCompanion.insert(
            id: 'target',
            name: '测试材料',
            addedDate: now,
            updatedAt: now,
            remoteAudioId: const Value('7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e'),
          ),
        );
    await db
        .into(db.learningProgresses)
        .insert(
          LearningProgressesCompanion.insert(
            audioItemId: 'target',
            currentSubStage: const Value('listenAndRepeat'),
            intensiveListenSentenceIndex: const Value(25),
            newLearningBreakpointSavedAt: Value(now),
            updatedAt: now.add(const Duration(minutes: 1)),
          ),
        );

    final sync = AudioProgressSync(
      db,
      FavoriteSyncRepository(database: db),
      SyncRepository(database: db),
    );
    final scope = (await sync.repository.getOrCreateClient('user')).scope;
    await sync.reconcile(audioProgressType, scope, []);
    final mutation = (await sync.repository.pendingMutations(scope))
        .single
        .mutation;
    final serverData = {
      ...mutation.data,
      'intensiveListenSentenceIndex': null,
      'updatedAt': syncTimestamp(now),
      'serverVersion': 2,
    };
    final baseline = SyncAuthoritativeRecord(
      entityType: audioProgressType,
      naturalKey: mutation.naturalKey,
      entityId: 'remote-progress',
      serverVersion: 2,
      deleted: false,
      data: serverData,
    );
    await sync.repository.saveAuthoritativeRecord(scope, baseline);
    final conflict = SyncMutationResult.fromJson({
      'mutationId': mutation.mutationId,
      'status': 'conflict',
      'entityId': baseline.entityId,
      'naturalKey': baseline.naturalKey,
      'currentState': 'present',
      'currentServerVersion': baseline.serverVersion,
    });
    final entry = SyncJournalEntry(
      mutation: mutation,
      predecessorMutationId: null,
      createdAt: now,
      firstSentAt: now,
      result: conflict,
    );

    await sync.handlers
        .singleWhere((handler) => handler.entityType == audioProgressType)
        .onLocalIntentFailed(scope, entry);

    final restored = await db.select(db.learningProgresses).getSingle();
    expect(sync.changed, isTrue);
    expect(restored.intensiveListenSentenceIndex, isNull);
    expect(restored.currentSubStage, 'listenAndRepeat');

    await db
        .update(db.learningProgresses)
        .write(
          LearningProgressesCompanion(
            intensiveListenSentenceIndex: const Value(25),
            updatedAt: Value(now.subtract(const Duration(seconds: 1))),
          ),
        );
    await sync.project([baseline]);
    expect(
      (await db.select(db.learningProgresses).getSingle())
          .intensiveListenSentenceIndex,
      isNull,
    );
  });
}
