import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/daos/study_statistics_dao.dart';
import 'package:echo_loop/models/study_stage.dart';
import 'package:flutter_test/flutter_test.dart';

/// 可切换拥有者并记录通知的拥有者端口。
final class _Ownership implements StudyTimeOwnership {
  _Ownership(this.owner);

  String owner;
  final List<(String, List<StudyTimeOwnerRow>)> notified = [];

  @override
  Future<String> currentOwner() async => owner;

  @override
  Future<void> onOwnerRowsChanged(
    String ownerId,
    List<StudyTimeOwnerRow> rows,
  ) async => notified.add((ownerId, rows));
}

/// 改动前 [StudyStatisticsDao.applyDelta] 的时长语义：每日行累加全部时长，
/// 只有带时长的事件才累加分阶段行。作为特征测试的参照。
final class _LegacyTotals {
  final Map<DateTime, List<int>> daily = {};
  final Map<(DateTime, StudyStage), List<int>> stages = {};

  void apply(StudyStatisticsDelta delta) {
    final date = DateTime(delta.date.year, delta.date.month, delta.date.day);
    final values = [
      delta.studyTimeMilliseconds,
      delta.inputTimeMilliseconds,
      delta.outputTimeMilliseconds,
    ];
    final words = [delta.inputWords, delta.outputWords];
    if (delta.isEmpty) return;
    final day = daily.putIfAbsent(date, () => [0, 0, 0, 0, 0]);
    for (var i = 0; i < 3; i++) {
      day[i] += values[i];
    }
    day[3] += words[0];
    day[4] += words[1];
    if (values.any((value) => value > 0)) {
      final stage = stages.putIfAbsent((date, delta.stage), () => [0, 0, 0]);
      for (var i = 0; i < 3; i++) {
        stage[i] += values[i];
      }
    }
  }
}

void main() {
  late AppDatabase db;
  late StudyStatisticsDao dao;

  setUp(() {
    db = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    dao = db.studyStatisticsDao;
  });

  tearDown(() async => db.close());

  StudyStatisticsDelta delta(
    DateTime date,
    StudyStage stage, {
    int study = 0,
    int input = 0,
    int output = 0,
    int inputWords = 0,
    int outputWords = 0,
    Map<String, DateTime> wordForms = const {},
  }) => StudyStatisticsDelta(
    date: date,
    stage: stage,
    studyTimeMilliseconds: study,
    inputTimeMilliseconds: input,
    outputTimeMilliseconds: output,
    inputWords: inputWords,
    outputWords: outputWords,
    wordForms: wordForms,
  );

  StudyTimeOwnerRow row(
    String owner,
    DateTime date,
    StudyStage? stage, {
    int study = 0,
    int input = 0,
    int output = 0,
    int inputWords = 0,
    int outputWords = 0,
    int newWords = 0,
  }) => StudyTimeOwnerRow(
    ownerId: owner,
    date: date,
    stage: stage,
    studyTimeMilliseconds: study,
    inputTimeMilliseconds: input,
    outputTimeMilliseconds: output,
    inputWords: inputWords,
    outputWords: outputWords,
    newWords: newWords,
  );

  Future<void> expectMatchesLegacy(_LegacyTotals legacy) async {
    final daily = await db.dailyStudyRecordDao.getAll();
    expect({
      for (final record in daily)
        record.date: [
          record.studyTimeMilliseconds,
          record.inputTimeMilliseconds,
          record.outputTimeMilliseconds,
          record.inputWords,
          record.outputWords,
        ],
    }, legacy.daily);
    final stages = await db.select(db.dailyStageStudyRecords).get();
    expect({
      for (final record in stages)
        (record.date, record.stage): [
          record.studyTimeMilliseconds,
          record.inputTimeMilliseconds,
          record.outputTimeMilliseconds,
        ],
    }, legacy.stages);
  }

  group('特征：同一写入序列的每日与分阶段合计与改动前一致', () {
    List<StudyStatisticsDelta> sequence() {
      final random = Random(20261203);
      return [
        for (var i = 0; i < 200; i++)
          delta(
            DateTime(2026, 11, 28 + random.nextInt(5), random.nextInt(24)),
            StudyStage.values[random.nextInt(StudyStage.values.length)],
            study: random.nextInt(4) == 0 ? 0 : random.nextInt(90000),
            input: random.nextInt(3) == 0 ? 0 : random.nextInt(60000),
            output: random.nextInt(3) == 0 ? 0 : random.nextInt(30000),
            inputWords: random.nextInt(3) == 0 ? random.nextInt(40) : 0,
          ),
      ];
    }

    test('未提供拥有者端口（同步关闭或未接入）', () async {
      final legacy = _LegacyTotals();
      for (final item in sequence()) {
        legacy.apply(item);
        await dao.applyDelta(item);
      }
      await expectMatchesLegacy(legacy);
      final owners = await db.select(db.studyTimeOwnerRecords).get();
      expect(owners.map((row) => row.ownerId).toSet(), {'local'});
    });

    test('写入过程中拥有者由占位改为设备标识，合计不变且占位行全部并入', () async {
      final legacy = _LegacyTotals();
      final ownership = _Ownership('local');
      final items = sequence();
      for (final (index, item) in items.indexed) {
        if (index == 120) ownership.owner = 'client-a';
        legacy.apply(item);
        await dao.applyDelta(item, ownership: ownership);
      }
      await expectMatchesLegacy(legacy);
      expect(await dao.ownerRowsOf('local'), isEmpty);
      expect(await dao.ownerRowsOf('client-a'), isNotEmpty);
    });
  });

  test('多拥有者求和：每日取总量行之和，阶段取同阶段之和，跨日期互不影响', () async {
    final day1 = DateTime(2026, 12, 1);
    final day2 = DateTime(2026, 12, 2);
    await dao.applyDelta(
      delta(day1, StudyStage.retell, study: 1000, input: 300, output: 200),
    );
    await dao.replaceOwnerRows([
      row(
        'client-b',
        day1,
        null,
        study: 5000,
        input: 4000,
        inputWords: 7,
        outputWords: 4,
        newWords: 3,
      ),
      row('client-b', day1, StudyStage.retell, study: 2000, input: 1000),
      row('client-b', day1, StudyStage.freePlayer, study: 3000, input: 3000),
      row('client-b', day2, null, study: 700),
      row('client-b', day2, StudyStage.blindListen, study: 700),
    ]);

    final total1 = await db.dailyStudyRecordDao.getByDate(day1);
    expect(total1!.studyTimeMilliseconds, 6000);
    expect(total1.inputTimeMilliseconds, 4300);
    expect(total1.outputTimeMilliseconds, 200);
    expect(total1.inputWords, 7);
    expect(total1.outputWords, 4);
    expect(total1.newWords, 3);
    final stages1 = {
      for (final stage in await db.dailyStageStudyRecordDao.getByDate(day1))
        stage.stage: stage.studyTimeMilliseconds,
    };
    expect(stages1, {StudyStage.retell: 3000, StudyStage.freePlayer: 3000});
    expect(
      (await db.dailyStudyRecordDao.getByDate(day2))!.studyTimeMilliseconds,
      700,
    );
    expect(
      (await db.dailyStageStudyRecordDao.getByDate(day2))
          .single
          .studyTimeMilliseconds,
      700,
    );
  });

  test('只有词数的事件也写入拥有者总量行并通知同步端口', () async {
    final day = DateTime(2026, 12, 1);
    final ownership = _Ownership('client-a');
    await dao.applyDelta(
      delta(day, StudyStage.intensiveListen, inputWords: 12),
      ownership: ownership,
    );
    final ownerRows = await dao.ownerRowsOf('client-a');
    expect(ownerRows, hasLength(1));
    expect(ownerRows.single.stage, isNull);
    expect(ownerRows.single.inputWords, 12);
    expect(ownership.notified, hasLength(1));
    expect(ownership.notified.single.$2.single.inputWords, 12);
    final record = await db.dailyStudyRecordDao.getByDate(day);
    expect(record!.inputWords, 12);
    expect(record.studyTimeMilliseconds, 0);
  });

  test('词形仅首次插入时增加新词数，听说词数累计到设备总量行', () async {
    final day = DateTime(2026, 12, 1);
    final ownership = _Ownership('client-a');
    final first = delta(
      day,
      StudyStage.intensiveListen,
      inputWords: 2,
      outputWords: 1,
      wordForms: {
        'hello': DateTime(2026, 12, 1),
        'world': DateTime(2026, 12, 1),
      },
    );
    await dao.applyDelta(first, ownership: ownership);
    await dao.applyDelta(first, ownership: ownership);

    final owner = (await dao.ownerRowsOf('client-a')).single;
    final total = await db.dailyStudyRecordDao.getByDate(day);
    expect(owner.inputWords, 4);
    expect(owner.outputWords, 2);
    expect(owner.newWords, 2);
    expect(total!.inputWords, 4);
    expect(total.outputWords, 2);
    expect(total.newWords, 2);
  });

  test('写入通知当前拥有者变化后的整行（总量行与阶段行）', () async {
    final day = DateTime(2026, 12, 1);
    final ownership = _Ownership('client-a');
    await dao.applyDelta(
      delta(day, StudyStage.retell, study: 1000),
      ownership: ownership,
    );
    await dao.applyDelta(
      delta(day, StudyStage.retell, study: 500, output: 400),
      ownership: ownership,
    );
    final (owner, rows) = ownership.notified.last;
    expect(owner, 'client-a');
    expect(
      {for (final item in rows) item.stage: item.studyTimeMilliseconds},
      {null: 1500, StudyStage.retell: 1500},
    );
    expect(rows.first.outputTimeMilliseconds, 400);
  });

  test('拥有者改名：占位行并入设备标识，同日同阶段相加，合计不变', () async {
    final day = DateTime(2026, 12, 1);
    await dao.applyDelta(delta(day, StudyStage.retell, study: 1000));
    await dao.applyDelta(
      delta(day, StudyStage.retell, study: 500),
      ownership: _Ownership('client-old'),
    );
    final merged = await dao.mergeOwnerRows(
      from: 'client-old',
      to: 'client-new',
    );
    expect(
      {for (final item in merged) item.stage: item.studyTimeMilliseconds},
      {null: 1500, StudyStage.retell: 1500},
    );
    expect(await dao.ownerRowsOf('client-old'), isEmpty);
    expect(
      (await db.dailyStudyRecordDao.getByDate(day))!.studyTimeMilliseconds,
      1500,
    );
  });

  test('远端行整行替换：重复投递不变，旧值覆盖新值后以最后一次为准', () async {
    final day = DateTime(2026, 12, 1);
    final first = [
      row('client-b', day, null, study: 1000, inputWords: 3, newWords: 2),
    ];
    expect(await dao.replaceOwnerRows(first), (rows: 1, days: 1));
    expect(await dao.replaceOwnerRows(first), (rows: 0, days: 0));
    await dao.replaceOwnerRows([
      row('client-b', day, null, study: 4000, inputWords: 9, newWords: 6),
    ]);
    expect(
      (await db.dailyStudyRecordDao.getByDate(day))!.studyTimeMilliseconds,
      4000,
    );
    final total = await db.dailyStudyRecordDao.getByDate(day);
    expect(total!.inputWords, 9);
    expect(total.newWords, 6);
    await expectLater(
      dao.replaceOwnerRows([row('local', day, null, study: 1)]),
      throwsArgumentError,
    );
  });

  test('拥有者行全部清空后再重算，云端投影替换每日词数而保留打卡', () async {
    final day = DateTime(2026, 12, 1);
    await dao.applyDelta(
      delta(day, StudyStage.retell, study: 60000, inputWords: 3),
    );
    await dao.markDailyGoalCheckIn(date: day, goalMinutes: 1);
    await dao.mergeOwnerRows(from: 'local', to: 'client-a');
    await (db.delete(db.studyTimeOwnerRecords)).go();
    await dao.replaceOwnerRows([row('client-b', day, null, study: 10)]);
    final record = await db.dailyStudyRecordDao.getByDate(day);
    expect(record!.studyTimeMilliseconds, 10);
    expect(record.inputWords, 0);
    expect(record.checkedInGoalMinutes, 1);
    expect(
      (await db.dailyStageStudyRecordDao.getByDate(day))
          .single
          .studyTimeMilliseconds,
      0,
    );
  });

  test('演示数据：没有拥有者行时把现有合计记为占位拥有者，已有时拒绝', () async {
    final day = DateTime(2026, 12, 1);
    await db
        .into(db.dailyStudyRecords)
        .insert(
          DailyStudyRecordsCompanion.insert(
            date: day,
            studyTimeMilliseconds: const Value(9000),
          ),
        );
    await db
        .into(db.dailyStageStudyRecords)
        .insert(
          DailyStageStudyRecordsCompanion.insert(
            date: day,
            stage: StudyStage.savedVocabularyReview,
            studyTimeMilliseconds: const Value(4000),
          ),
        );
    await dao.adoptTotalsAsLocalOwner();
    await dao.applyDelta(
      delta(day, StudyStage.savedVocabularyReview, study: 1000),
    );
    expect(
      (await db.dailyStudyRecordDao.getByDate(day))!.studyTimeMilliseconds,
      10000,
    );
    expect(
      (await db.dailyStageStudyRecordDao.getByDate(day))
          .single
          .studyTimeMilliseconds,
      5000,
    );
    await expectLater(dao.adoptTotalsAsLocalOwner(), throwsStateError);
  });
}
