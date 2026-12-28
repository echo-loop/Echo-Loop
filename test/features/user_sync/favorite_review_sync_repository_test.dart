import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_namespaces.dart';
import 'package:echo_loop/features/user_sync/data/favorite_review_sync_repository.dart';
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_review_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/sync_local_state.dart';
import 'package:flutter_test/flutter_test.dart';

const _subject = '40ad060f-0437-450a-b148-1a9be31e0684';
const _remoteAudio = '7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e';
final _sentence = FavoriteReviewSubject(FavoriteReviewKind.sentence, _subject);

void main() {
  late AppDatabase database;
  late FavoriteReviewSyncRepository reviews;
  var ids = 0;

  setUp(() async {
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    reviews = FavoriteReviewSyncRepository(
      database: database,
      favorites: FavoriteSyncRepository(database: database),
      now: () => DateTime.utc(2026, 12, 3),
      createId: () => 'id-${++ids}',
    );
    await database
        .into(database.audioItems)
        .insert(
          AudioItemsCompanion.insert(
            id: 'audio-1',
            name: '社区音频',
            addedDate: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
            remoteAudioId: const Value(_remoteAudio),
          ),
        );
  });

  tearDown(() => database.close());

  Future<void> addBookmark({DateTime? deletedAt, String audioId = 'audio-1'}) =>
      database
          .into(database.bookmarks)
          .insert(
            BookmarksCompanion(
              audioItemId: Value(audioId),
              memorySubjectId: const Value(_subject),
              sentenceText: const Value('Hello there.'),
              startTime: const Value(1),
              endTime: const Value(3),
              createdAt: Value(DateTime.utc(2026)),
              updatedAt: Value(DateTime.utc(2026)),
              deletedAt: Value(deletedAt),
            ),
          );

  Future<void> addSchedule({int reviewCount = 2, String status = 'active'}) =>
      database
          .into(database.memorySchedules)
          .insert(
            MemorySchedulesCompanion.insert(
              id: 'schedule-1',
              namespace: kSavedSentenceNamespace,
              subjectId: _subject,
              profileId: 'fsrs-default',
              profileVersion: 1,
              modelId: 'fsrs',
              modelStateVersion: 1,
              modelStateJson: const Value('{"stability":1.0}'),
              phase: 'review',
              status: status,
              dueAt: DateTime.utc(2026, 12, 4),
              lastReviewedAt: Value(DateTime.utc(2026, 12, 1)),
              reviewCount: Value(reviewCount),
              revision: const Value(5),
              createdAt: DateTime.utc(2026, 11),
              updatedAt: DateTime.utc(2026, 12, 1),
              archivedAt: Value(
                status == 'archived' ? DateTime.utc(2026, 12, 2) : null,
              ),
            ),
          );

  Future<void> addEvent(
    String operationId,
    DateTime reviewedAt,
    int sequence,
  ) => database
      .into(database.memoryReviewEvents)
      .insert(
        MemoryReviewEventsCompanion.insert(
          id: 'event-$operationId',
          scheduleId: 'schedule-1',
          sequence: sequence,
          operationId: operationId,
          rating: 'good',
          isLapse: false,
          reviewedAt: reviewedAt,
          profileId: 'fsrs-default',
          profileVersion: 1,
          modelId: 'fsrs',
          modelStateVersion: 1,
          dueBefore: reviewedAt,
          dueAfter: reviewedAt.add(const Duration(days: 1)),
          scheduleRevisionAfter: sequence,
          createdAt: reviewedAt,
        ),
      );

  SyncAuthoritativeRecord snapshotRecord({
    int reviewCount = 3,
    DateTime? lastReviewedAt,
  }) {
    final snapshot = FavoriteReviewSnapshot(
      subject: _sentence,
      phase: 'review',
      dueAt: DateTime.utc(2026, 12, 10),
      lastReviewedAt: lastReviewedAt ?? DateTime.utc(2026, 12, 2, 9),
      reviewCount: reviewCount,
      lapseCount: 1,
      profileId: 'fsrs-default',
      profileVersion: 1,
      modelId: 'fsrs',
      modelStateVersion: 1,
      modelStateJson: '{"stability":7.5}',
      createdAt: DateTime.utc(2026, 11),
      updatedAt: DateTime.utc(2026, 12, 2, 9),
    );
    return SyncAuthoritativeRecord(
      entityType: favoriteReviewEntityType,
      naturalKey: snapshot.naturalKey,
      entityId: 'server-1',
      serverVersion: 9,
      deleted: false,
      data: {...snapshot.toData(), 'serverVersion': 9},
    );
  }

  Future<MemorySchedule> schedule() =>
      database.select(database.memorySchedules).getSingle();

  test('远端排序键更大才替换本机调度：修订号递增，生命周期状态保留', () async {
    await addBookmark();
    await addSchedule(reviewCount: 2);

    final older = await reviews.projectSnapshots([
      snapshotRecord(reviewCount: 1),
    ]);
    expect(older.applied, 0);
    expect((await schedule()).revision, 5);

    final newer = await reviews.projectSnapshots([snapshotRecord()]);
    expect(newer.applied, 1);
    final row = await schedule();
    expect(row.reviewCount, 3);
    expect(row.lapseCount, 1);
    expect(row.modelStateJson, '{"stability":7.5}');
    expect(row.dueAt.toUtc(), DateTime.utc(2026, 12, 10));
    expect(row.revision, 6);
    expect(row.status, 'active');
    expect(row.id, 'schedule-1');
  });

  test('远端亚秒时间按本机精度比较，同一快照不重复投影', () async {
    await addBookmark();
    await addSchedule(reviewCount: 1);
    final record = snapshotRecord(
      lastReviewedAt: DateTime.utc(2026, 12, 2, 9, 0, 0, 456),
    );
    expect((await reviews.projectSnapshots([record])).applied, 1);
    expect((await reviews.projectSnapshots([record])).applied, 0);
    expect((await schedule()).revision, 6);
  });

  test('收藏未到达时待挂载；回收站中的收藏投影为归档调度', () async {
    final pending = await reviews.projectSnapshots([snapshotRecord()]);
    expect(pending.pending, 1);
    expect(await database.select(database.memorySchedules).get(), isEmpty);

    await addBookmark(deletedAt: DateTime.utc(2026, 12, 2));
    final applied = await reviews.projectSnapshots([snapshotRecord()]);
    expect(applied.applied, 1);
    final row = await schedule();
    expect(row.status, 'archived');
    expect(row.archivedAt, isNotNull);
    expect(row.reviewCount, 3);
  });

  test('快照删除只在本机收藏也已删除时归档调度，重新收藏的条目不受影响', () async {
    await addBookmark();
    await addSchedule();
    final deleted = SyncAuthoritativeRecord(
      entityType: favoriteReviewEntityType,
      naturalKey: _sentence.naturalKey,
      entityId: 'server-1',
      serverVersion: 10,
      deleted: true,
      data: {..._sentence.toFields(), 'serverVersion': 10},
    );
    expect((await reviews.projectSnapshots([deleted])).archived, 0);
    expect((await schedule()).status, 'active');

    await database.delete(database.bookmarks).go();
    expect((await reviews.projectSnapshots([deleted])).archived, 1);
    final row = await schedule();
    expect(row.status, 'archived');
    expect(row.revision, 6);
  });

  test('重建基线推断的删除保留完整快照，仍按收藏身份归档调度', () async {
    await addBookmark();
    await addSchedule();
    final snapshot = snapshotRecord();
    final inferred = SyncAuthoritativeRecord(
      entityType: snapshot.entityType,
      naturalKey: snapshot.naturalKey,
      entityId: snapshot.entityId,
      serverVersion: snapshot.serverVersion,
      deleted: true,
      data: snapshot.data,
    );
    expect((await reviews.projectSnapshots([inferred])).archived, 0);
    expect((await schedule()).status, 'active');

    await database.delete(database.bookmarks).go();
    expect((await reviews.projectSnapshots([inferred])).archived, 1);
    final row = await schedule();
    expect(row.status, 'archived');
    // 只归档，不把旧快照写回本机。
    expect(row.reviewCount, 2);
  });

  test('本机存量只包含可同步收藏：本地导入音频的收藏不上传', () async {
    await addBookmark();
    await addSchedule();
    await addEvent('local-b', DateTime.utc(2026, 12, 1, 10), 1);
    var items = await reviews.localItems();
    expect(items.single.naturalKey, _sentence.naturalKey);

    await (database.update(database.audioItems)
          ..where((row) => row.id.equals('audio-1')))
        .write(const AudioItemsCompanion(remoteAudioId: Value(null)));
    items = await reviews.localItems();
    expect(items, isEmpty);
    expect(
      await reviews.syncableSubjectOf(kSavedSentenceNamespace, _subject),
      isNull,
    );
  });
}
