import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/data/audio_progress_sync.dart';
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';

void main() {
  for (final podcast in [false, true]) {
    test('${podcast ? '播客' : '共享合集'}：两台设备合并进度、断点与阶段记录，重放保持幂等', () async {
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
                    : const Value.absent(),
                remoteAudioId: podcast
                    ? const Value.absent()
                    : const Value('7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e'),
              ),
            );
        if (podcast) {
          await db
              .into(db.collections)
              .insert(
                CollectionsCompanion.insert(
                  id: id,
                  name: '节目',
                  createdDate: now,
                  updatedAt: now,
                  source: const Value('podcast'),
                  podcastInputUrl: const Value('https://example.org/show.rss'),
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
}
