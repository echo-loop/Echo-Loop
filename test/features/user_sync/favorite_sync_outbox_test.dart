import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/application/favorite_sync_outbox.dart';
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:flutter_test/flutter_test.dart';

const userId = 'user-1';
const subject = '40ad060f-0437-450a-b148-1a9be31e0684';
const remoteAudio = '7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e';

void main() {
  late AppDatabase database;
  late SyncRepository syncRepository;
  late FavoriteSyncOutbox outbox;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    syncRepository = SyncRepository(database: database);
    outbox = FavoriteSyncOutbox(
      repository: syncRepository,
      favorites: FavoriteSyncRepository(
        database: database,
        now: () => DateTime.utc(2026),
        createMemorySubjectId: () => 'local-subject',
      ),
      activeUserId: () => userId,
      isSyncEnabled: () => true,
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<SyncScope> planWith(Set<String> entityTypes) async {
    final client = await syncRepository.getOrCreateClient(userId);
    await syncRepository.saveInitialPlan(
      client.scope,
      InitialSyncPlan(
        strategy: InitialSyncStrategy.merge,
        entityTypes: entityTypes,
      ).encode(),
    );
    return client.scope;
  }

  Future<SyncScope> scope() async =>
      (await syncRepository.getOrCreateClient(userId)).scope;

  Future<void> insertCommunitySentence({double endTime = 3}) async {
    await database
        .into(database.audioItems)
        .insert(
          AudioItemsCompanion.insert(
            id: 'audio-1',
            name: 'Audio',
            addedDate: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
            remoteAudioId: const Value(remoteAudio),
          ),
        );
    await database
        .into(database.bookmarks)
        .insert(
          BookmarksCompanion(
            audioItemId: const Value('audio-1'),
            memorySubjectId: const Value(subject),
            sentenceText: const Value('Hello there.'),
            startTime: const Value(1),
            endTime: Value(endTime),
            createdAt: Value(DateTime.utc(2026)),
            updatedAt: Value(DateTime.utc(2026)),
          ),
        );
  }

  test(
    'enqueues an upsert for a syncable sentence once it is planned',
    () async {
      final scope = await planWith({favoriteSentenceEntityType});
      await insertCommunitySentence();

      await outbox.sentenceChanged(subject);

      final pending = await syncRepository.pendingMutations(scope);
      expect(pending, hasLength(1));
      expect(pending.single.mutation.entityType, favoriteSentenceEntityType);
      expect(pending.single.mutation.action, 'upsert');
      expect(pending.single.mutation.naturalKey, subject);
    },
  );

  test(
    'does not enqueue before the initial plan includes the entity',
    () async {
      final scopeBeforePlan = await scope();
      await insertCommunitySentence();

      await outbox.sentenceChanged(subject);

      expect(await syncRepository.pendingMutations(scopeBeforePlan), isEmpty);
    },
  );

  test(
    'does not enqueue a sentence when only other favorite types are planned',
    () async {
      final scope = await planWith({favoriteWordEntityType});
      await insertCommunitySentence();

      await outbox.sentenceChanged(subject);

      expect(await syncRepository.pendingMutations(scope), isEmpty);
    },
  );

  test('a deleted sentence with no synced baseline is not enqueued', () async {
    final scope = await planWith({favoriteSentenceEntityType});
    await insertCommunitySentence();
    await (database.update(database.bookmarks)
          ..where((row) => row.memorySubjectId.equals(subject)))
        .write(BookmarksCompanion(deletedAt: Value(DateTime.utc(2026))));

    await outbox.sentenceChanged(subject);

    expect(await syncRepository.pendingMutations(scope), isEmpty);
  });

  test(
    'invalid local data is skipped without failing the local write',
    () async {
      final scope = await planWith({favoriteSentenceEntityType});
      // 起止时间相同：收藏句区间无效，不能上传，也不能让本机写入失败。
      await insertCommunitySentence(endTime: 1);

      await outbox.sentenceChanged(subject);

      expect(await syncRepository.pendingMutations(scope), isEmpty);
    },
  );

  test(
    'subtitle relink changes only local data and enqueues nothing',
    () async {
      final scope = await planWith({favoriteSentenceEntityType});
      await insertCommunitySentence();

      // 字幕编辑后收藏被重新定位：只改本机，不产生同步变更（见计划 §3.9）。
      await database.bookmarkDao.relinkToSentences('audio-1', [
        Sentence(
          index: 0,
          text: 'Hello there, friend.',
          startTime: const Duration(seconds: 1),
          endTime: const Duration(seconds: 4),
        ),
      ]);

      final row = await database.bookmarkDao.getActiveBySubjectId(subject);
      expect(row?.sentenceText, 'Hello there, friend.');
      expect(await syncRepository.pendingMutations(scope), isEmpty);
    },
  );

  test(
    'reconcile re-uploads a favorite whose cloud copy has no text',
    () async {
      final scope = await planWith({favoriteSentenceEntityType});
      await insertCommunitySentence();
      await syncRepository.saveAuthoritativeRecord(
        scope,
        SyncAuthoritativeRecord(
          entityType: favoriteSentenceEntityType,
          naturalKey: subject,
          entityId: 'entity-1',
          serverVersion: 4,
          deleted: false,
          data: const {
            'memorySubjectId': subject,
            'audioSource': 'community',
            'remoteAudioId': remoteAudio,
            'podcastKey': null,
            'episodeGuid': null,
            'startMs': 1000,
            'endMs': 3000,
            'sentenceText': null,
            'serverVersion': 4,
          },
        ),
      );

      await outbox.reconcile(scope);

      final pending = await syncRepository.pendingMutations(scope);
      expect(pending.map((entry) => entry.mutation.naturalKey), [subject]);
      expect(pending.single.mutation.data['sentenceText'], 'Hello there.');
    },
  );
}
