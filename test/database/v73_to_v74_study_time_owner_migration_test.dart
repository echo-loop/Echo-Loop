import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/daos/study_statistics_dao.dart';
import 'package:echo_loop/models/study_stage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  late Directory dir;
  late File file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('study-time-owner-migration');
    file = File('${dir.path}/test.sqlite');
  });

  tearDown(() => dir.deleteSync(recursive: true));

  AppDatabase open() =>
      AppDatabase(NativeDatabase(file, setup: configureAppDatabaseConnection));

  /// 把数据库退回 v73：删除拥有者表并降低版本号。
  void downgradeToV73({bool dropTable = true}) {
    final raw = sqlite.sqlite3.open(file.path);
    if (dropTable) raw.execute('DROP TABLE study_time_owner_records');
    raw.execute('PRAGMA user_version = 73');
    raw.close();
  }

  Future<Map<String, Object?>> snapshot(AppDatabase db) async => {
    'daily': [
      for (final row in await db.dailyStudyRecordDao.getAll())
        [
          row.date,
          row.studyTimeMilliseconds,
          row.inputTimeMilliseconds,
          row.outputTimeMilliseconds,
          row.inputWords,
          row.outputWords,
          row.checkedInGoalMinutes,
          row.studyTimeSeconds,
        ],
    ],
    'stages': [
      for (final row in await (db.select(
        db.dailyStageStudyRecords,
      )..orderBy([(t) => OrderingTerm.asc(t.id)])).get())
        [
          row.date,
          row.stage,
          row.studyTimeMilliseconds,
          row.inputTimeMilliseconds,
          row.outputTimeMilliseconds,
        ],
    ],
  };

  Future<void> seedLegacyTotals(AppDatabase db) async {
    // 旧版每日合计不一定等于阶段之和（例如旧秒字段迁移而来），迁移须分别保留。
    await db
        .into(db.dailyStudyRecords)
        .insert(
          DailyStudyRecordsCompanion.insert(
            date: DateTime(2026, 11, 30),
            studyTimeSeconds: const Value(9),
            studyTimeMilliseconds: const Value(9000),
            inputTimeMilliseconds: const Value(4000),
            outputTimeMilliseconds: const Value(1500),
            inputWords: const Value(30),
            outputWords: const Value(7),
            checkedInGoalMinutes: const Value(5),
          ),
        );
    await db
        .into(db.dailyStudyRecords)
        .insert(
          DailyStudyRecordsCompanion.insert(
            date: DateTime(2026, 12, 1),
            inputWords: const Value(3),
          ),
        );
    for (final (stage, study, input) in [
      (StudyStage.blindListen, 3000, 3000),
      (StudyStage.retell, 5000, 1000),
      (StudyStage.savedSentencesReview, 0, 0),
    ]) {
      await db
          .into(db.dailyStageStudyRecords)
          .insert(
            DailyStageStudyRecordsCompanion.insert(
              date: DateTime(2026, 11, 30),
              stage: stage,
              studyTimeMilliseconds: Value(study),
              inputTimeMilliseconds: Value(input),
            ),
          );
    }
  }

  test('v73→v74 把现有时长记为占位拥有者行，升级后合计完全一致且继续累加', () async {
    var db = open();
    await seedLegacyTotals(db);
    final before = await snapshot(db);
    await db.close();
    downgradeToV73();

    db = open();
    addTearDown(db.close);
    expect(await snapshot(db), before);
    // 11-30 有时长；12-01 只有词数，升级时会生成一条零时长的拥有者行，这里只核对时长行。
    final owners = (await db.studyStatisticsDao.ownerRowsOf('local')).where(
      (row) => row.date == DateTime(2026, 11, 30),
    );
    expect(
      {
        for (final row in owners)
          row.stage: [
            row.studyTimeMilliseconds,
            row.inputTimeMilliseconds,
            row.outputTimeMilliseconds,
          ],
      },
      {
        null: [9000, 4000, 1500],
        StudyStage.blindListen: [3000, 3000, 0],
        StudyStage.retell: [5000, 1000, 0],
      },
    );

    // 升级后的写入在原值上累加，与改动前的增量语义一致。
    await db.studyStatisticsDao.applyDelta(
      StudyStatisticsDelta(
        date: DateTime(2026, 11, 30, 21),
        stage: StudyStage.retell,
        studyTimeMilliseconds: 1000,
      ),
    );
    final day = await db.dailyStudyRecordDao.getByDate(DateTime(2026, 11, 30));
    expect(day!.studyTimeMilliseconds, 10000);
    expect(day.inputTimeMilliseconds, 4000);
    expect(day.checkedInGoalMinutes, 5);
    final stages = {
      for (final row in await db.dailyStageStudyRecordDao.getByDate(
        DateTime(2026, 11, 30),
      ))
        row.stage: row.studyTimeMilliseconds,
    };
    expect(stages, {
      StudyStage.blindListen: 3000,
      StudyStage.retell: 6000,
      StudyStage.savedSentencesReview: 0,
    });
  });

  test('拥有者表已有数据时重复执行迁移不会重复计算', () async {
    var db = open();
    await seedLegacyTotals(db);
    await db.close();
    downgradeToV73();
    db = open();
    final migrated = await db.studyStatisticsDao.ownerRowsOf('local');
    await db.close();
    downgradeToV73(dropTable: false);

    db = open();
    addTearDown(db.close);
    final again = await db.studyStatisticsDao.ownerRowsOf('local');
    expect(again.length, migrated.length);
    expect(
      again.map((row) => row.studyTimeMilliseconds),
      migrated.map((row) => row.studyTimeMilliseconds),
    );
  });
}
