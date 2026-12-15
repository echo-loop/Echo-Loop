import 'dart:io';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  late Directory directory;
  late File file;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('study-word-migration-');
    file = File('${directory.path}/test.sqlite');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  AppDatabase open() =>
      AppDatabase(NativeDatabase(file, setup: configureAppDatabaseConnection));

  test('v75→v76 保留听说词数并回填新词数到本机拥有者', () async {
    var database = open();
    final day = DateTime(2026, 12, 1);
    await database
        .into(database.dailyStudyRecords)
        .insert(
          DailyStudyRecordsCompanion.insert(
            date: day,
            inputWords: const Value(8),
            outputWords: const Value(3),
            studyTimeMilliseconds: const Value(1200),
          ),
        );
    await database
        .into(database.studyTimeOwnerRecords)
        .insert(
          StudyTimeOwnerRecordsCompanion.insert(
            ownerId: 'local',
            date: day,
            stage: '',
            studyTimeMilliseconds: const Value(1200),
          ),
        );
    for (final word in ['hello', 'world']) {
      await database
          .into(database.learnedWordForms)
          .insert(
            LearnedWordFormsCompanion.insert(
              wordForm: word,
              firstLearnedAt: day.add(const Duration(hours: 1)),
            ),
          );
    }
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('ALTER TABLE daily_study_records DROP COLUMN new_words');
    raw.execute('ALTER TABLE study_time_owner_records DROP COLUMN new_words');
    raw.execute(
      'ALTER TABLE study_time_owner_records DROP COLUMN output_words',
    );
    raw.execute('ALTER TABLE study_time_owner_records DROP COLUMN input_words');
    raw.execute('PRAGMA user_version = 75');
    raw.close();

    database = open();
    addTearDown(database.close);
    final daily = await database.dailyStudyRecordDao.getByDate(day);
    final owner = (await database.studyStatisticsDao.ownerRowsOf('local'))
        .single;
    expect(daily!.inputWords, 8);
    expect(daily.outputWords, 3);
    expect(daily.newWords, 2);
    expect(owner.inputWords, 8);
    expect(owner.outputWords, 3);
    expect(owner.newWords, 2);
    expect(daily.studyTimeMilliseconds, 1200);
    expect(owner.studyTimeMilliseconds, 1200);
  });
}
