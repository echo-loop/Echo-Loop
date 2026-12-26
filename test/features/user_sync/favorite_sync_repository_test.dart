import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:flutter_test/flutter_test.dart';

const remoteAudio = '7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e';
const subject = '40ad060f-0437-450a-b148-1a9be31e0684';
const podcastInput = 'https://podcasts.apple.com/us/podcast/show/id123?i=456';

SyncAuthoritativeRecord liveSentence({
  String naturalKey = subject,
  Map<String, Object?>? data,
}) => SyncAuthoritativeRecord(
  entityType: favoriteSentenceEntityType,
  naturalKey: naturalKey,
  entityId: 'entity-1',
  serverVersion: 5,
  deleted: false,
  data:
      data ??
      {
        'memorySubjectId': naturalKey,
        'audioSource': 'community',
        'remoteAudioId': remoteAudio,
        'podcastKey': null,
        'episodeGuid': null,
        'startMs': 1000,
        'endMs': 3000,
        'sentenceText': 'Hello there.',
        'serverVersion': 5,
      },
);

void main() {
  late AppDatabase database;
  late FavoriteSyncRepository repository;
  var clock = DateTime.utc(2026, 1, 1);

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = FavoriteSyncRepository(
      database: database,
      now: () => clock,
      createMemorySubjectId: () => 'local-subject-1',
    );
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> insertCommunityAudio(String id, {String? remoteId}) => database
      .into(database.audioItems)
      .insert(
        AudioItemsCompanion.insert(
          id: id,
          name: id,
          addedDate: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          remoteAudioId: Value(remoteId),
        ),
      );

  Future<void> insertLocalAudio(String id) => insertCommunityAudio(id);

  group('projection of sentences', () {
    test(
      'creates a bookmark on the audio that carries the remote id',
      () async {
        await insertCommunityAudio('local-audio', remoteId: remoteAudio);

        final outcome = await repository.projectRecord(liveSentence());

        expect(outcome.outcome, FavoriteProjectionOutcome.applied);
        final bookmark = await repository.bookmarkByMemorySubjectId(subject);
        expect(bookmark, isNotNull);
        expect(bookmark!.audioItemId, 'local-audio');
        expect(bookmark.startTime, 1.0);
        expect(bookmark.endTime, 3.0);
        expect(bookmark.sentenceText, 'Hello there.');
        expect(bookmark.deletedAt, isNull);
      },
    );

    test('stays pending until the audio arrives, then applies', () async {
      expect(
        (await repository.projectRecord(liveSentence())).outcome,
        FavoriteProjectionOutcome.pending,
      );
      expect(await repository.bookmarkByMemorySubjectId(subject), isNull);

      await insertCommunityAudio('late-audio', remoteId: remoteAudio);
      expect(
        (await repository.projectRecord(liveSentence())).outcome,
        FavoriteProjectionOutcome.applied,
      );
    });

    test(
      'a remote delete hard-deletes the local bookmark and reports removal',
      () async {
        await insertCommunityAudio('local-audio', remoteId: remoteAudio);
        await repository.projectRecord(liveSentence());

        final projection = await repository.projectRecord(
          SyncAuthoritativeRecord(
            entityType: favoriteSentenceEntityType,
            naturalKey: subject,
            entityId: 'entity-1',
            serverVersion: 6,
            deleted: true,
            data: const {'memorySubjectId': subject, 'serverVersion': 6},
          ),
        );

        expect(projection.outcome, FavoriteProjectionOutcome.removed);
        expect(projection.scheduleChange?.active, isFalse);
        expect(await repository.bookmarkByMemorySubjectId(subject), isNull);
      },
    );

    test(
      'an unchanged sentence projection does not rewrite the bookmark',
      () async {
        await insertCommunityAudio('local-audio', remoteId: remoteAudio);
        await repository.projectRecord(liveSentence());
        final before = await repository.bookmarkByMemorySubjectId(subject);
        clock = clock.add(const Duration(hours: 1));

        final projection = await repository.projectRecord(liveSentence());

        // 每轮 Pull 都会投影完整基线，没变化的收藏不能写库或触发列表刷新。
        expect(projection.outcome, FavoriteProjectionOutcome.unchanged);
        expect(projection.scheduleChange, isNull);
        final after = await repository.bookmarkByMemorySubjectId(subject);
        expect(after!.updatedAt, before!.updatedAt);
      },
    );

    test(
      'restoreLocal brings back a bookmark that is in the local recycle bin',
      () async {
        await insertCommunityAudio('local-audio', remoteId: remoteAudio);
        await repository.projectRecord(liveSentence());
        await (database.update(database.bookmarks)
              ..where((row) => row.memorySubjectId.equals(subject)))
            .write(BookmarksCompanion(deletedAt: Value(clock)));

        await repository.restoreLocal(favoriteSentenceEntityType, subject);

        expect(
          (await repository.bookmarkByMemorySubjectId(subject))?.deletedAt,
          isNull,
        );
      },
    );
    test(
      'reprojectPending projects a favorite once its audio arrives',
      () async {
        final record = liveSentence();
        expect(
          (await repository.projectRecord(record)).outcome,
          FavoriteProjectionOutcome.pending,
        );

        await insertCommunityAudio('late-audio', remoteId: remoteAudio);
        final projections = await repository.reprojectPending([record]);

        expect(projections.single.outcome, FavoriteProjectionOutcome.applied);
        expect(await repository.bookmarkByMemorySubjectId(subject), isNotNull);
      },
    );

    test(
      'backfillTexts fills the sentence text from the local transcript',
      () async {
        await database
            .into(database.audioItems)
            .insert(
              AudioItemsCompanion.insert(
                id: 'audio-1',
                name: 'Audio',
                addedDate: DateTime.utc(2026),
                updatedAt: DateTime.utc(2026),
                remoteAudioId: const Value(remoteAudio),
                transcriptSrt: const Value(
                  '1\n00:00:01,000 --> 00:00:03,000\nHello there.\n\n',
                ),
              ),
            );
        await database
            .into(database.bookmarks)
            .insert(
              BookmarksCompanion(
                audioItemId: const Value('audio-1'),
                memorySubjectId: const Value(subject),
                sentenceText: const Value(''),
                startTime: const Value(1),
                endTime: const Value(3),
                createdAt: Value(clock),
                updatedAt: Value(clock),
              ),
            );

        final changed = await repository.backfillTexts();

        expect(changed, greaterThan(0));
        expect(
          (await repository.bookmarkByMemorySubjectId(subject))?.sentenceText,
          'Hello there.',
        );
      },
    );
  });

  group('projection of words', () {
    test('云端显示文本写入本机；云端没有时保留本机编辑', () async {
      await insertCommunityAudio('audio-w', remoteId: remoteAudio);
      SyncAuthoritativeRecord record({String? displayText}) =>
          SyncAuthoritativeRecord(
            entityType: favoriteWordEntityType,
            naturalKey: 'run',
            entityId: 'entity-2',
            serverVersion: 7,
            deleted: false,
            data: {
              'word': 'run',
              'displayText': ?displayText,
              'audioSource': 'community',
              'remoteAudioId': remoteAudio,
              'podcastKey': null,
              'episodeGuid': null,
              'startMs': null,
              'endMs': null,
              'serverVersion': 7,
            },
          );
      Future<String?> localText() async =>
          (await repository.savedWordByKey('run'))?.displayText;

      await repository.projectRecord(record(displayText: 'run ...'));
      expect(await localText(), 'run ...');

      await repository.projectRecord(record(displayText: 'run into ...'));
      expect(await localText(), 'run into ...');

      final outcome = await repository.projectRecord(record());
      expect(outcome.outcome, FavoriteProjectionOutcome.unchanged);
      expect(await localText(), 'run into ...');
    });

    test(
      'latest favorite wins: a remote source replaces a live local word',
      () async {
        await insertCommunityAudio('audio-w', remoteId: remoteAudio);
        await database
            .into(database.savedWords)
            .insert(
              SavedWordsCompanion(
                word: const Value('run'),
                memorySubjectId: const Value('local-mine'),
                sentenceText: const Value('Local context.'),
                createdAt: Value(clock),
                updatedAt: Value(clock),
              ),
            );

        final outcome = await repository.projectRecord(
          SyncAuthoritativeRecord(
            entityType: favoriteWordEntityType,
            naturalKey: 'run',
            entityId: 'entity-2',
            serverVersion: 7,
            deleted: false,
            data: const {
              'word': 'run',
              'audioSource': 'community',
              'remoteAudioId': remoteAudio,
              'podcastKey': null,
              'episodeGuid': null,
              'startMs': null,
              'endMs': null,
              'serverVersion': 7,
            },
          ),
        );

        expect(outcome.outcome, FavoriteProjectionOutcome.applied);
        final row = await repository.savedWordByKey('run');
        expect(row?.memorySubjectId, 'local-mine');
        expect(row?.audioItemId, 'audio-w');
        // 来源变化后句子文字失效，等待本机字幕补全
        expect(row?.sentenceText, isNull);
      },
    );

    test(
      'a remote favorite revives a word that is in the local recycle bin',
      () async {
        await insertCommunityAudio('audio-w', remoteId: remoteAudio);
        await database
            .into(database.savedWords)
            .insert(
              SavedWordsCompanion(
                word: const Value('run'),
                memorySubjectId: const Value('local-binned'),
                audioItemId: const Value('audio-w'),
                createdAt: Value(clock),
                updatedAt: Value(clock),
                deletedAt: Value(clock),
              ),
            );

        final outcome = await repository.projectRecord(
          SyncAuthoritativeRecord(
            entityType: favoriteWordEntityType,
            naturalKey: 'run',
            entityId: 'entity-2',
            serverVersion: 7,
            deleted: false,
            data: const {
              'word': 'run',
              'audioSource': 'community',
              'remoteAudioId': remoteAudio,
              'podcastKey': null,
              'episodeGuid': null,
              'startMs': null,
              'endMs': null,
              'serverVersion': 7,
            },
          ),
        );

        expect(outcome.outcome, FavoriteProjectionOutcome.applied);
        final row = await repository.savedWordByKey('run');
        expect(row?.deletedAt, isNull);
        expect(row?.memorySubjectId, 'local-binned');
      },
    );

    test(
      'a new word from a community audio is created with a fresh local subject',
      () async {
        await insertCommunityAudio('audio-w', remoteId: remoteAudio);
        final outcome = await repository.projectRecord(
          SyncAuthoritativeRecord(
            entityType: favoriteWordEntityType,
            naturalKey: 'serendipity',
            entityId: 'entity-3',
            serverVersion: 8,
            deleted: false,
            data: const {
              'word': 'serendipity',
              'audioSource': 'community',
              'remoteAudioId': remoteAudio,
              'podcastKey': null,
              'episodeGuid': null,
              'startMs': null,
              'endMs': null,
              'serverVersion': 8,
            },
          ),
        );

        expect(outcome.outcome, FavoriteProjectionOutcome.applied);
        final row = await repository.savedWordByKey('serendipity');
        expect(row?.memorySubjectId, 'local-subject-1');
        expect(row?.audioItemId, 'audio-w');
      },
    );

    test(
      'a remote delete hard-deletes a local word and reports its schedule',
      () async {
        await insertCommunityAudio('audio-w', remoteId: remoteAudio);
        await database
            .into(database.savedWords)
            .insert(
              SavedWordsCompanion(
                word: const Value('run'),
                memorySubjectId: const Value('local-mine'),
                audioItemId: const Value('audio-w'),
                createdAt: Value(clock),
                updatedAt: Value(clock),
              ),
            );

        final projection = await repository.projectRecord(
          SyncAuthoritativeRecord(
            entityType: favoriteWordEntityType,
            naturalKey: 'run',
            entityId: 'entity-2',
            serverVersion: 7,
            deleted: true,
            data: const {'word': 'run', 'serverVersion': 7},
          ),
        );

        expect(projection.outcome, FavoriteProjectionOutcome.removed);
        expect(projection.scheduleChange?.memorySubjectId, 'local-mine');
        expect(projection.scheduleChange?.active, isFalse);
        expect(await repository.savedWordByKey('run'), isNull);
      },
    );
  });

  test('远端删除不清除本机回收站中的句子、单词与意群', () async {
    await insertCommunityAudio('local-audio', remoteId: remoteAudio);
    await repository.projectRecord(liveSentence());
    await (database.update(
      database.bookmarks,
    )).write(BookmarksCompanion(deletedAt: Value(clock)));
    await database
        .into(database.savedWords)
        .insert(
          SavedWordsCompanion(
            word: const Value('run'),
            memorySubjectId: const Value('word-subject'),
            createdAt: Value(clock),
            updatedAt: Value(clock),
            deletedAt: Value(clock),
          ),
        );
    await database
        .into(database.savedSenseGroups)
        .insert(
          SavedSenseGroupsCompanion(
            phraseText: const Value('in fact'),
            displayText: const Value('In fact'),
            memorySubjectId: const Value('phrase-subject'),
            createdAt: Value(clock),
            updatedAt: Value(clock),
            deletedAt: Value(clock),
          ),
        );

    final projections = await repository.projectRecords([
      for (final (entityType, naturalKey) in const [
        (favoriteSentenceEntityType, subject),
        (favoriteWordEntityType, 'run'),
        (favoriteSenseGroupEntityType, 'in fact'),
      ])
        SyncAuthoritativeRecord(
          entityType: entityType,
          naturalKey: naturalKey,
          entityId: 'entity',
          serverVersion: 9,
          deleted: true,
          data: favoriteDeleteData(entityType, naturalKey),
        ),
    ]);

    expect(
      projections.map((projection) => projection.outcome),
      everyElement(FavoriteProjectionOutcome.unchanged),
    );
    expect(
      (await repository.bookmarkByMemorySubjectId(subject))?.deletedAt,
      isNotNull,
    );
    expect((await repository.savedWordByKey('run'))?.deletedAt, isNotNull);
    expect((await repository.senseGroupByKey('in fact'))?.deletedAt, isNotNull);
  });

  test('来源无同步身份的收藏句不被远端删除清除', () async {
    // 播客退订后音频仍在其它合集中：音频保留，但失去播客身份。
    await insertLocalAudio('orphan-podcast-audio');
    await database
        .into(database.bookmarks)
        .insert(
          BookmarksCompanion(
            audioItemId: const Value('orphan-podcast-audio'),
            memorySubjectId: const Value(subject),
            sentenceText: const Value('Local.'),
            startTime: const Value(1),
            endTime: const Value(2),
            createdAt: Value(clock),
            updatedAt: Value(clock),
          ),
        );

    final projection = await repository.projectRecord(
      SyncAuthoritativeRecord(
        entityType: favoriteSentenceEntityType,
        naturalKey: subject,
        entityId: 'entity-1',
        serverVersion: 6,
        deleted: true,
        data: favoriteDeleteData(favoriteSentenceEntityType, subject),
      ),
    );

    expect(projection.outcome, FavoriteProjectionOutcome.unchanged);
    final row = await repository.bookmarkByMemorySubjectId(subject);
    expect(row, isNotNull);
    expect(row!.deletedAt, isNull);
  });

  group('词汇来源句文字', () {
    SyncAuthoritativeRecord record(String entityType, {String? sentenceText}) {
      final isWord = entityType == favoriteWordEntityType;
      return SyncAuthoritativeRecord(
        entityType: entityType,
        naturalKey: isWord ? 'look forward to' : 'in fact',
        entityId: 'entity',
        serverVersion: 5,
        deleted: false,
        data: {
          if (isWord) 'word': 'look forward to',
          if (!isWord) ...{
            'phraseText': 'in fact',
            'displayText': 'In fact',
            'groupStartMs': null,
            'groupEndMs': null,
          },
          'audioSource': 'community',
          'remoteAudioId': remoteAudio,
          'podcastKey': null,
          'episodeGuid': null,
          'startMs': 1000,
          'endMs': 3000,
          'sentenceText': sentenceText,
          'serverVersion': 5,
        },
      );
    }

    Future<String?> textOf(String entityType) async =>
        entityType == favoriteWordEntityType
        ? (await repository.savedWordByKey('look forward to'))?.sentenceText
        : (await repository.senseGroupByKey('in fact'))?.sentenceText;

    for (final entityType in const [
      favoriteWordEntityType,
      favoriteSenseGroupEntityType,
    ]) {
      test('$entityType 新建时写入云端文字', () async {
        await insertCommunityAudio('audio', remoteId: remoteAudio);
        await repository.projectRecord(
          record(entityType, sentenceText: 'Cloud text.'),
        );
        expect(await textOf(entityType), 'Cloud text.');
      });

      test('$entityType 缺少文字时补上，已有文字不受影响', () async {
        await insertCommunityAudio('audio', remoteId: remoteAudio);
        await repository.projectRecord(record(entityType));
        expect(await textOf(entityType), isNull);

        final filled = await repository.projectRecord(
          record(entityType, sentenceText: 'Cloud text.'),
        );
        expect(filled.outcome, FavoriteProjectionOutcome.applied);
        expect(await textOf(entityType), 'Cloud text.');

        // 补上后不再重复写库；云端没有文字或文字不同也不改动本机。
        for (final sentenceText in ['Cloud text.', 'Other text.', null]) {
          final repeated = await repository.projectRecord(
            record(entityType, sentenceText: sentenceText),
          );
          expect(repeated.outcome, FavoriteProjectionOutcome.unchanged);
        }
        expect(await textOf(entityType), 'Cloud text.');
      });
    }
  });

  group('local favorites that can be synced', () {
    test('a sentence from a local import stays local-only', () async {
      await insertLocalAudio('imported');
      await database
          .into(database.bookmarks)
          .insert(
            BookmarksCompanion(
              audioItemId: const Value('imported'),
              memorySubjectId: const Value(subject),
              sentenceText: const Value('Local.'),
              startTime: const Value(1),
              endTime: const Value(2),
              createdAt: Value(clock),
              updatedAt: Value(clock),
            ),
          );

      expect(await repository.syncableLocalItems(), isEmpty);
    });

    test('only favorites with a syncable audio source are syncable', () async {
      await insertCommunityAudio('community', remoteId: remoteAudio);
      await database
          .into(database.bookmarks)
          .insert(
            BookmarksCompanion(
              audioItemId: const Value('community'),
              memorySubjectId: const Value(subject),
              sentenceText: const Value('Hello there.'),
              startTime: const Value(1),
              endTime: const Value(3),
              createdAt: Value(clock),
              updatedAt: Value(clock),
            ),
          );
      await database
          .into(database.savedWords)
          .insert(
            SavedWordsCompanion(
              word: const Value('hello'),
              memorySubjectId: const Value('word-subject'),
              audioItemId: const Value('community'),
              createdAt: Value(clock),
              updatedAt: Value(clock),
            ),
          );
      await database
          .into(database.savedWords)
          .insert(
            SavedWordsCompanion(
              word: const Value('lonely'),
              memorySubjectId: const Value('word-lonely'),
              createdAt: Value(clock),
              updatedAt: Value(clock),
            ),
          );

      final items = await repository.syncableLocalItems();
      expect(items.map((item) => item.naturalKey).toSet(), {subject, 'hello'});
    });
  });

  test(
    'podcast episodes are resolved through their collection sync key',
    () async {
      await database
          .into(database.collections)
          .insert(
            CollectionsCompanion.insert(
              id: 'podcast-1',
              name: 'Show',
              createdDate: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
              source: const Value('podcast'),
              podcastInputUrl: const Value(podcastInput),
            ),
          );
      await database
          .into(database.audioItems)
          .insert(
            AudioItemsCompanion.insert(
              id: 'episode-audio',
              name: 'Episode',
              addedDate: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
              podcastEpisodeGuid: const Value('guid-1'),
            ),
          );
      await database
          .into(database.collectionAudioItems)
          .insert(
            CollectionAudioItemsCompanion.insert(
              collectionId: 'podcast-1',
              audioItemId: 'episode-audio',
              addedAt: DateTime.utc(2026),
            ),
          );

      final identity = await repository.identityOfAudio('episode-audio');
      expect(
        identity,
        PodcastAudioIdentity(podcastKey: podcastInput, episodeGuid: 'guid-1'),
      );
      expect(await repository.localAudioIdOf(identity!), 'episode-audio');
    },
  );

  group('网盘文件', () {
    const url = 'cloud://baidu/123456/987654321.mp3';
    final identity = CloudDriveAudioIdentity(
      folderKey: 'baidu:123456:/英语/BBC',
      fileId: '987654321.mp3',
      fileName: '第一课.mp3',
    );
    final record = SyncAuthoritativeRecord(
      entityType: favoriteSentenceEntityType,
      naturalKey: subject,
      entityId: 'entity-1',
      serverVersion: 5,
      deleted: false,
      data: {
        'memorySubjectId': subject,
        ...identity.toFields(),
        'startMs': 1000,
        'endMs': 3000,
        'sentenceText': null,
        'serverVersion': 5,
      },
    );

    Future<void> insertCollection() => database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: 'drive',
        name: 'BBC',
        createdDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        source: const Value('cloudDrive'),
        cloudProvider: const Value('baidu'),
        cloudAccountId: const Value('123456'),
        cloudFolderPath: const Value('/英语/BBC'),
      ),
    );

    test('由所在合集和条目地址得到身份，并可反查本机条目', () async {
      await insertCollection();
      await database
          .into(database.audioItems)
          .insert(
            AudioItemsCompanion.insert(
              id: 'item',
              name: '第一课.mp3',
              addedDate: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
              podcastEpisodeGuid: const Value(url),
              podcastEnclosureUrl: const Value(url),
            ),
          );
      expect(await repository.identityOfAudio('item'), isNull);
      await database.collectionDao.addAudio('drive', 'item');

      expect(await repository.identityOfAudio('item'), identity);
      expect(await repository.localAudioIdOf(identity), 'item');
    });

    test('合集到达前待挂载；到达后与收藏一起写入占位条目，且只写一次', () async {
      expect(await repository.reprojectPending([record]), isEmpty);
      await insertCollection();
      // 拉取期间的投影不写占位条目，否则对账会把其它待挂载收藏当作本机删除。
      expect(
        (await repository.projectRecord(record)).outcome,
        FavoriteProjectionOutcome.pending,
      );
      expect(await database.select(database.audioItems).get(), isEmpty);

      await repository.reprojectPending([record]);
      await repository.reprojectPending([record]);

      final item = await database.select(database.audioItems).getSingle();
      expect(item.name, '第一课.mp3');
      expect(item.podcastEnclosureUrl, url);
      expect(await database.collectionDao.getAudioIds('drive'), [item.id]);
      expect(
        (await repository.bookmarkByMemorySubjectId(subject))?.audioItemId,
        item.id,
      );
    });
  });
}
