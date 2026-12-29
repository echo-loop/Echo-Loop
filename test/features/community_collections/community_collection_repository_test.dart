import 'dart:io';

import 'package:echo_loop/services/app_logger.dart';

import 'package:dio/dio.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/features/memory_scheduler/domain/memory_namespaces.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/community_collections/data/community_collection_repository.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_models.dart';
import 'package:echo_loop/features/community_collections/models/key_vocabulary.dart';
import 'package:echo_loop/models/media_tag.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/database/app_database.dart'
    show configureAppDatabaseConnection;

class _FakeCommunityApi extends CommunityCollectionApi {
  _FakeCommunityApi() : super.withDio(Dio());

  @override
  Future<PublicCollectionPage> getCollections({
    String? categoryId,
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    return PublicCollectionPage(
      items: [
        PublicCollectionCatalogEntry(
          id: 'remote-1',
          name: 'Community English',
          description: 'A community collection.',
          coverUrl: null,
          coverUrlChina: 'https://cn.example/cover.jpg',
          authorNickname: 'Echo Studio',
          fileCount: 0,
          publishedAt: DateTime(2026, 9, 22),
        ),
      ],
      nextCursor: null,
    );
  }

  @override
  Future<CommunityCollectionDetailPage> getCollectionDetail(
    String collectionId, {
    String? cursor,
    CancelToken? cancelToken,
  }) async {
    return CommunityCollectionDetailPage(
      collection: PublicCollectionCatalogEntry(
        id: 'remote-1',
        name: 'Community English',
        description: 'A community collection.',
        coverUrl: 'https://global.example/cover.jpg',
        coverUrlChina: 'https://cn.example/cover.jpg',
        authorNickname: 'Echo Studio',
        fileCount: 1,
        publishedAt: DateTime(2026, 9, 22),
        updatedAt: DateTime(2026, 9, 23),
      ),
      items: [
        CommunityCollectionFile(
          id: 'file-1',
          title: 'Episode 1',
          description: '  Pumas are back.  ',
          mediaType: CommunityMediaType.audio,
          durationSec: 45,
          fileSizeBytes: null,
          difficulty: CommunityDifficulty.b1,
          tags: const [
            MediaTag(id: 'animals', names: {'en': 'Animals'}),
          ],
          publishedAt: DateTime(2026, 9, 21),
          sortOrder: 3,
          mediaUrl: 'https://example.com/episode-1.m4a',
        ),
      ],
      nextCursor: null,
    );
  }

  @override
  Future<CommunityCollectionFileDetail> getFileDetail(
    String collectionId,
    String fileId, {
    CancelToken? cancelToken,
  }) async {
    final page = await getCollectionDetail(collectionId);
    return CommunityCollectionFileDetail(
      file: page.items.singleWhere((file) => file.id == fileId),
      keyVocabulary: const [
        KeyVocabulary(text: 'puma', definitions: {'en': 'a large cat'}),
      ],
      subtitle: const CommunitySubtitle(sentences: [], words: []),
    );
  }
}

void main() {
  late db.AppDatabase database;

  setUp(() {
    database = db.AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
  });

  tearDown(() async {
    await database.close();
  });

  test(
    'enrolling a community collection stores the author nickname locally',
    () async {
      final repository = CommunityCollectionRepository(
        database: database,
        api: _FakeCommunityApi(),
      );

      final localId = await repository.enroll('remote-1');
      final collection = await database.collectionDao.getById(localId);
      final audioId = (await database.collectionDao.getAudioIds(localId))
          .single;
      final audio = await database.audioItemDao.getById(audioId);
      final junction = await (database.select(
        database.collectionAudioItems,
      )..where((row) => row.audioItemId.equals(audioId))).getSingle();

      expect(collection?.authorNickname, 'Echo Studio');
      expect(collection?.description, 'A community collection.');
      expect(collection?.coverUrl, 'https://global.example/cover.jpg');
      expect(collection?.coverUrlChina, 'https://cn.example/cover.jpg');
      expect(collection?.publishedAt, DateTime(2026, 9, 22));
      expect(collection?.updatedAt, DateTime(2026, 9, 23));
      expect(audio?.name, 'Episode 1');
      expect(audio?.totalDuration, 45);
      expect(audio?.description, 'Pumas are back.');
      expect(audio?.originalDate, DateTime(2026, 9, 21));
      expect(audio?.difficulty, 'B1');
      expect(
        MediaTag.decodeFromStorage(audio?.communityTagsJson).single.id,
        'animals',
      );
      expect(junction.sortOrder, 3);
    },
  );

  test('关键词汇首次从服务端获取，之后可从本地读取', () async {
    final repository = CommunityCollectionRepository(
      database: database,
      api: _FakeCommunityApi(),
    );
    final localId = await repository.enroll('remote-1');
    final audioId = (await database.collectionDao.getAudioIds(localId)).single;
    expect(await repository.getCachedKeyVocabulary(audioId), isNull);

    await repository.refreshKeyVocabulary(audioId);

    final cached = await repository.getCachedKeyVocabulary(audioId);
    expect(cached?.single.text, 'puma');
    expect(cached?.single.definitionFor('en'), 'a large cat');
  });

  test(
    'enrolling reuses a remote audio item already in another collection',
    () async {
      final now = DateTime(2026, 9, 24);
      await database.collectionDao.upsert(
        db.CollectionsCompanion.insert(
          id: 'existing-collection',
          name: 'Existing community collection',
          createdDate: now,
          updatedAt: now,
          source: const Value('community'),
          remoteId: const Value('remote-existing'),
        ),
      );
      await database.audioItemDao.upsert(
        db.AudioItemsCompanion.insert(
          id: 'existing-audio',
          name: 'Episode 1',
          addedDate: now,
          updatedAt: now,
          remoteAudioId: const Value('file-1'),
        ),
      );
      await database.collectionDao.addAudio(
        'existing-collection',
        'existing-audio',
      );

      final repository = CommunityCollectionRepository(
        database: database,
        api: _FakeCommunityApi(),
      );

      final localId = await repository.enroll('remote-1');
      final audioIds = await database.collectionDao.getAudioIds(localId);

      expect(audioIds, ['existing-audio']);
      expect(
        await database.audioItemDao.getByRemoteAudioId('file-1'),
        isNotNull,
      );
      expect(
        (await database.audioItemDao.getByRemoteAudioId('file-1'))?.difficulty,
        'B1',
      );
    },
  );

  test('移除一个合集会保留其它合集共享的音频和学习记录', () async {
    final now = DateTime(2026, 9, 24);
    await database.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: 'existing-collection',
        name: 'Existing community collection',
        createdDate: now,
        updatedAt: now,
        source: const Value('community'),
        remoteId: const Value('remote-existing'),
      ),
    );
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion.insert(
        id: 'existing-audio',
        name: 'Episode 1',
        addedDate: now,
        updatedAt: now,
        remoteAudioId: const Value('file-1'),
      ),
    );
    await database.collectionDao.addAudio(
      'existing-collection',
      'existing-audio',
    );
    await database
        .into(database.learningProgresses)
        .insert(
          db.LearningProgressesCompanion(
            audioItemId: const Value('existing-audio'),
            updatedAt: Value(now),
          ),
        );
    final repository = CommunityCollectionRepository(
      database: database,
      api: _FakeCommunityApi(),
      docsDir: () async => Directory.systemTemp,
    );
    final secondCollectionId = await repository.enroll('remote-1');

    await repository.remove(secondCollectionId);

    expect(await database.audioItemDao.getById('existing-audio'), isNotNull);
    expect(await database.collectionDao.getAudioIds('existing-collection'), [
      'existing-audio',
    ]);
    expect(
      await database.learningProgressDao.getByAudioId('existing-audio'),
      isNotNull,
    );
  });

  test('移除最后一个合集时清理不再共享的音频行', () async {
    final repository = CommunityCollectionRepository(
      database: database,
      api: _FakeCommunityApi(),
      docsDir: () async => Directory.systemTemp,
    );
    final localId = await repository.enroll('remote-1');
    final audioId = (await database.collectionDao.getAudioIds(localId)).single;

    await repository.remove(localId);

    expect(await database.collectionDao.getById(localId), isNull);
    expect(await database.audioItemDao.getById(audioId), isNull);
  });

  test('移除合集时批量清理只属于它的音频及学习记录，共享音频保留', () async {
    final now = DateTime(2026, 9, 24);
    await _insertCommunityCollection(database, 'batch', 'remote-batch', now);
    await _insertCommunityCollection(database, 'other', 'remote-other', now);
    for (final id in ['only-1', 'only-2', 'shared']) {
      await _insertAudio(database, id, now);
      await database.collectionDao.addAudio('batch', id);
    }
    await database.collectionDao.addAudio('other', 'shared');
    await _insertLearningProgress(database, 'only-1', now);
    await _insertLearningProgress(database, 'shared', now);
    final repository = CommunityCollectionRepository(
      database: database,
      api: _FakeCommunityApi(),
      docsDir: () async => Directory.systemTemp,
    );

    for (final id in ['only-1', 'shared']) {
      await database
          .into(database.savedWords)
          .insert(
            db.SavedWordsCompanion.insert(
              word: id,
              memorySubjectId: Value(id),
              audioItemId: Value(id),
              sentenceText: const Value('来源'),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await database
          .into(database.savedSenseGroups)
          .insert(
            db.SavedSenseGroupsCompanion.insert(
              phraseText: id,
              displayText: id,
              memorySubjectId: Value(id),
              audioItemId: Value(id),
              sentenceText: const Value('来源'),
              groupStartMs: const Value(1),
              createdAt: now,
              updatedAt: now,
            ),
          );
      await database.bookmarkDao.addBookmark(
        db.BookmarksCompanion.insert(
          audioItemId: id,
          memorySubjectId: Value(id),
          sentenceText: '来源',
          startTime: 0,
          endTime: 1,
          createdAt: now,
          updatedAt: now,
        ),
      );
      for (final namespace in [
        kSavedSentenceNamespace,
        kSavedWordOrPhraseNamespace,
        kSavedSenseGroupNamespace,
      ]) {
        await database
            .into(database.memorySchedules)
            .insert(
              db.MemorySchedulesCompanion.insert(
                id: '$namespace/$id',
                namespace: namespace,
                subjectId: id,
                profileId: 'test',
                profileVersion: 1,
                modelId: 'test',
                modelStateVersion: 1,
                phase: 'newItem',
                status: 'active',
                dueAt: now,
                createdAt: now,
                updatedAt: now,
              ),
            );
      }
    }

    await repository.remove('batch');
    final cleanup = AppLogger.instance.entries.lastWhere(
      (entry) => entry.message.contains('event=audio_learning_cleanup_applied'),
    );
    expect(
      cleanup.message,
      contains('targetAudios=2 words=1 senseGroups=1 archivedSchedules=3'),
    );

    expect(await database.collectionDao.getById('batch'), isNull);
    expect(await database.audioItemDao.getById('only-1'), isNull);
    expect(await database.audioItemDao.getById('only-2'), isNull);
    expect(await database.learningProgressDao.getByAudioId('only-1'), isNull);
    expect(await database.audioItemDao.getById('shared'), isNotNull);
    expect(
      await database.learningProgressDao.getByAudioId('shared'),
      isNotNull,
    );
    expect(await database.collectionDao.getAudioIds('other'), ['shared']);
    final words = {
      for (final row in await database.select(database.savedWords).get())
        row.word: row,
    };
    final groups = {
      for (final row in await database.select(database.savedSenseGroups).get())
        row.phraseText: row,
    };
    expect(words.keys, ['shared']);
    expect(groups.keys, ['shared']);
    expect(words['shared']!.sentenceText, '来源');
    expect(groups['shared']!.audioItemId, 'shared');
    expect(await database.bookmarkDao.getByAudioId('only-1'), isEmpty);
    expect(await database.bookmarkDao.getByAudioId('shared'), hasLength(1));
    final schedules = await database.select(database.memorySchedules).get();
    expect(schedules, hasLength(6));
    for (final schedule in schedules) {
      if (schedule.subjectId == 'only-1') {
        expect(schedule.status, 'archived', reason: schedule.namespace);
        expect(schedule.archivedAt, isNotNull);
        expect(schedule.revision, 1);
      } else {
        expect(schedule.status, 'active', reason: schedule.namespace);
      }
    }
  });

  test('移除包含大量音频的合集时全部清理，不受单条语句参数数量限制', () async {
    final now = DateTime(2026, 9, 24);
    await _insertCommunityCollection(database, 'large', 'remote-large', now);
    final audioIds = [for (var i = 0; i < 400; i++) 'large-audio-$i'];
    for (final id in audioIds) {
      await _insertAudio(database, id, now);
      await database.collectionDao.addAudio('large', id);
    }
    final repository = CommunityCollectionRepository(
      database: database,
      api: _FakeCommunityApi(),
      docsDir: () async => Directory.systemTemp,
    );

    await repository.remove('large');

    expect(await database.collectionDao.getById('large'), isNull);
    expect(await database.audioItemDao.getById('large-audio-399'), isNull);
    expect(await database.select(database.collectionAudioItems).get(), isEmpty);
  });
}

Future<void> _insertCommunityCollection(
  db.AppDatabase database,
  String id,
  String remoteId,
  DateTime now,
) {
  return database.collectionDao.upsert(
    db.CollectionsCompanion.insert(
      id: id,
      name: id,
      createdDate: now,
      updatedAt: now,
      source: const Value('community'),
      remoteId: Value(remoteId),
    ),
  );
}

Future<void> _insertAudio(db.AppDatabase database, String id, DateTime now) {
  return database.audioItemDao.upsert(
    db.AudioItemsCompanion.insert(
      id: id,
      name: id,
      addedDate: now,
      updatedAt: now,
    ),
  );
}

Future<void> _insertLearningProgress(
  db.AppDatabase database,
  String audioId,
  DateTime now,
) {
  return database
      .into(database.learningProgresses)
      .insert(
        db.LearningProgressesCompanion(
          audioItemId: Value(audioId),
          updatedAt: Value(now),
        ),
      );
}
