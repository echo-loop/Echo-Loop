import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' hide MemorySchedule;
import 'package:echo_loop/features/memory_scheduler/application/memory_scheduler.dart';
import 'package:echo_loop/features/memory_scheduler/config/memory_profiles.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_schedule.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_scheduler_commands.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_subject_ref.dart';
import 'package:echo_loop/features/user_sync/application/favorite_schedule_sync.dart';
import 'package:echo_loop/features/user_sync/data/favorite_sync_repository.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_sync_model.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

const subject = '40ad060f-0437-450a-b148-1a9be31e0684';
const remoteAudio = '7b9c2d1e-5f4a-4b3c-8d2e-1f0a9b8c7d6e';

class _MockMemoryScheduler extends Mock implements MemoryScheduler {}

void main() {
  late AppDatabase database;
  late FavoriteSyncRepository favorites;
  late _MockMemoryScheduler scheduler;

  setUpAll(() {
    registerFallbackValue(
      MemorySubjectRef(namespace: 'saved_sentence', subjectId: subject),
    );
    registerFallbackValue(
      ArchiveMemoryScheduleCommand(
        subject: MemorySubjectRef(
          namespace: 'saved_sentence',
          subjectId: subject,
        ),
        archivedAt: DateTime.utc(2026),
        expectedRevision: 0,
      ),
    );
    registerFallbackValue(
      EnsureMemoryScheduleCommand(
        subject: MemorySubjectRef(
          namespace: 'saved_sentence',
          subjectId: subject,
        ),
        profile: kFsrsDefaultProfileRef,
        occurredAt: DateTime.utc(2026),
      ),
    );
  });

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    favorites = FavoriteSyncRepository(database: database);
    scheduler = _MockMemoryScheduler();
  });

  tearDown(() async {
    await database.close();
  });

  Future<void> insertLiveSentence() async {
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
            endTime: const Value(3),
            createdAt: Value(DateTime.utc(2026)),
            updatedAt: Value(DateTime.utc(2026)),
          ),
        );
  }

  FavoriteScheduleChange change({required bool active}) =>
      FavoriteScheduleChange(
        entityType: favoriteSentenceEntityType,
        memorySubjectId: subject,
        active: active,
      );

  test(
    'does not create a schedule for a favorite that is not live locally',
    () async {
      // 模拟同步事务回滚：提示存在，本机没有这条收藏。
      await applyFavoriteScheduleChanges(scheduler, favorites, [
        change(active: true),
      ]);

      verifyNever(() => scheduler.getSchedule(any()));
      verifyNever(() => scheduler.ensureSchedule(any()));
    },
  );

  test('does not archive a favorite that is still live locally', () async {
    await insertLiveSentence();

    await applyFavoriteScheduleChanges(scheduler, favorites, [
      change(active: false),
    ]);

    verifyNever(() => scheduler.getSchedule(any()));
    verifyNever(() => scheduler.archive(any()));
  });

  test('ensures a schedule for a live favorite that has none', () async {
    await insertLiveSentence();
    when(() => scheduler.getSchedule(any()))
        .thenAnswer((_) => Future<MemorySchedule?>.value());
    // MemorySchedule 是 final 类无法伪造，这里让 ensureSchedule 抛出以终止流程，
    // 只验证确保调度的调用确实发生了。
    when(() => scheduler.ensureSchedule(any()))
        .thenThrow(StateError('ensure-called'));

    await expectLater(
      applyFavoriteScheduleChanges(scheduler, favorites, [
        change(active: true),
      ]),
      throwsStateError,
    );

    verify(() => scheduler.ensureSchedule(any())).called(1);
  });
}
