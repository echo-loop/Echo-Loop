import 'package:drift/drift.dart';

import '../../models/study_stage.dart';
import '../app_database.dart';
import '../tables/daily_stage_study_records.dart';
import '../tables/daily_study_records.dart';
import '../tables/learned_word_forms.dart';
import '../tables/study_time_owner_records.dart';
import 'study_time_owner_rows.dart';

export 'study_time_owner_rows.dart';

part 'study_statistics_dao.g.dart';

/// 一个不可拆分的学习统计事件增量。
final class StudyStatisticsDelta {
  const StudyStatisticsDelta({
    required this.date,
    required this.stage,
    this.studyTimeMilliseconds = 0,
    this.inputTimeMilliseconds = 0,
    this.outputTimeMilliseconds = 0,
    this.inputWords = 0,
    this.outputWords = 0,
    this.wordForms = const <String, DateTime>{},
  });

  final DateTime date;
  final StudyStage stage;
  final int studyTimeMilliseconds;
  final int inputTimeMilliseconds;
  final int outputTimeMilliseconds;
  final int inputWords;
  final int outputWords;
  final Map<String, DateTime> wordForms;

  bool get isEmpty =>
      studyTimeMilliseconds == 0 &&
      inputTimeMilliseconds == 0 &&
      outputTimeMilliseconds == 0 &&
      inputWords == 0 &&
      outputWords == 0 &&
      wordForms.isEmpty;
}

/// 学习统计唯一写入 DAO。
///
/// [applyDelta] 把日总量、阶段时长、词数和词形放进同一个 Drift transaction，
/// 任何一步失败都会回滚整个事件。时长毫秒字段是唯一业务真值，旧秒字段
/// 仅由历史迁移保留，不在业务写入中读取或更新。
///
/// 时长和可同步词数的真值是拥有者行（[StudyTimeOwnerRecords]）：写入只累加当前
/// 拥有者的行，每日合计在同一事务中重算为各拥有者之和。词形和打卡字段仍本机保存。
@DriftAccessor(
  tables: [
    DailyStudyRecords,
    DailyStageStudyRecords,
    LearnedWordForms,
    StudyTimeOwnerRecords,
  ],
)
final class StudyStatisticsDao extends DatabaseAccessor<AppDatabase>
    with _$StudyStatisticsDaoMixin {
  StudyStatisticsDao(super.db);

  /// 原子应用一个统计事件；零增量不会创建空的日记录或阶段记录。
  ///
  /// 时长记入 [ownership] 给出的当前拥有者（未提供时为占位拥有者），并在同一事务内
  /// 通知其拥有者行的变化（例如记录同步待传操作）。
  Future<void> applyDelta(
    StudyStatisticsDelta delta, {
    StudyTimeOwnership? ownership,
  }) async {
    _validateDelta(delta);
    if (delta.isEmpty) return;

    final date = _dateOnly(delta.date);
    await transaction(() async {
      final newWords = await _upsertWordForms(delta.wordForms);
      if (ownership == null) {
        await _upsertDailyCounts(date, delta, newWords);
      }
      if (delta.hasOwnerValues || newWords > 0) {
        final owner = await ownership?.currentOwner() ?? studyTimeLocalOwner;
        // 拥有者已绑定同步身份时，先把占位拥有者的遗留行并入（例如登录前的学习）。
        final merged = owner == studyTimeLocalOwner
            ? const <StudyTimeOwnerRow>[]
            : await _mergeOwnerRows(from: studyTimeLocalOwner, to: owner);
        await _addToOwnerRow(
          owner,
          date,
          studyTimeTotalStage,
          delta,
          newWords: newWords,
        );
        if (delta.hasStageDuration) {
          await _addToOwnerRow(owner, date, delta.stage.name, delta);
        }
        await _recomputeTotals({date, for (final row in merged) row.date});
        if (ownership != null) {
          final changedKeys = <(DateTime, StudyStage?)>{
            (date, null),
            if (delta.hasStageDuration) (date, delta.stage),
            for (final row in merged) (row.date, row.stage),
          };
          final changed = await _ownerRowsAt(owner, changedKeys);
          await ownership.onOwnerRowsChanged(owner, changed);
        }
      }
    });
  }

  /// 把 [from] 拥有者的行并入 [to]（同日同阶段相加），删除 [from] 的行并重算受影响日期。
  ///
  /// 返回并入后 [to] 的变化行，调用方可在同一事务内据此入队上传。
  Future<List<StudyTimeOwnerRow>> mergeOwnerRows({
    required String from,
    required String to,
  }) => transaction(() async {
    final merged = await _mergeOwnerRows(from: from, to: to);
    await _recomputeTotals({for (final row in merged) row.date});
    return merged;
  });

  /// [ownerId] 的全部拥有者行，按日期与阶段排序。
  Future<List<StudyTimeOwnerRow>> ownerRowsOf(String ownerId) async {
    final rows =
        await (select(studyTimeOwnerRecords)
              ..where((row) => row.ownerId.equals(ownerId))
              ..orderBy([
                (row) => OrderingTerm.asc(row.date),
                (row) => OrderingTerm.asc(row.stage),
              ]))
            .get();
    return rows.map(_ownerRowOf).toList(growable: false);
  }

  /// 以远端拥有者行整行替换本机对应行，并重算受影响日期。
  ///
  /// 内容相同的行不写入，因此重复投递与乱序到达的同一行不会改变结果。
  /// 占位拥有者只属于本机，不能由远端写入。
  Future<StudyTimeReplacement> replaceOwnerRows(List<StudyTimeOwnerRow> rows) =>
      transaction(() async {
        if (rows.any((row) => row.ownerId == studyTimeLocalOwner)) {
          throw ArgumentError('占位拥有者的学习时长不能由远端写入');
        }
        final owners = {for (final row in rows) row.ownerId};
        if (owners.isEmpty) return (rows: 0, days: 0);
        final existing = {
          for (final row in await (select(
            studyTimeOwnerRecords,
          )..where((row) => row.ownerId.isIn(owners))).get())
            _ownerKey(row.ownerId, row.date, row.stage): _ownerRowOf(row),
        };
        final dates = <DateTime>{};
        var changed = 0;
        for (final row in rows) {
          final date = _dateOnly(row.date);
          final key = _ownerKey(row.ownerId, date, _stageValue(row.stage));
          final current = existing[key];
          if (current != null && current.hasSameValues(row)) continue;
          await into(studyTimeOwnerRecords).insertOnConflictUpdate(
            StudyTimeOwnerRecordsCompanion.insert(
              ownerId: row.ownerId,
              date: date,
              stage: _stageValue(row.stage),
              studyTimeMilliseconds: Value(row.studyTimeMilliseconds),
              inputTimeMilliseconds: Value(row.inputTimeMilliseconds),
              outputTimeMilliseconds: Value(row.outputTimeMilliseconds),
              inputWords: Value(row.inputWords),
              outputWords: Value(row.outputWords),
              newWords: Value(row.newWords),
            ),
          );
          existing[key] = row;
          dates.add(date);
          changed++;
        }
        await _recomputeTotals(dates);
        return (rows: changed, days: dates.length);
      });

  /// 把每日与分阶段表中现有的时长整体记为占位拥有者的行。
  ///
  /// 只用于还没有任何拥有者行的数据库（演示数据直接写入每日表之后），
  /// 已有拥有者行时抛出，避免重复计算。
  Future<void> adoptTotalsAsLocalOwner() => transaction(() async {
    final existing = await (select(studyTimeOwnerRecords)..limit(1)).get();
    if (existing.isNotEmpty) {
      throw StateError('已有学习时长拥有者行，不能再从合计生成');
    }
    await customStatement(copyStatisticsToLocalOwnerSql);
    await customStatement(copyStageTotalsToLocalOwnerSql);
  });

  /// 当日学习时长首次达到目标时记录打卡，返回本次调用是否完成打卡。
  ///
  /// 判定、去重与落库放在同一条条件 UPDATE 里：只有当天行存在、尚未打卡、
  /// 且时长已达标时才写入，因此并发或重复调用只会有一次返回 true。
  /// 时长与打卡标记同一行，保证两者日期口径一致。
  Future<bool> markDailyGoalCheckIn({
    required DateTime date,
    required int goalMinutes,
  }) async {
    final dateOnly = DateTime(date.year, date.month, date.day);
    final updatedRows = await customUpdate(
      '''
      UPDATE daily_study_records
      SET checked_in_goal_minutes = ?
      WHERE date = ?
        AND checked_in_goal_minutes IS NULL
        AND study_time_milliseconds >= ?
      ''',
      variables: [
        Variable<int>(goalMinutes),
        Variable<int>(dateOnly.millisecondsSinceEpoch ~/ 1000),
        Variable<int>(goalMinutes * Duration.millisecondsPerMinute),
      ],
      updates: {dailyStudyRecords},
    );
    return updatedRows > 0;
  }

  /// 没有同步拥有者端口时保留旧行为；时长列仍由 [_recomputeTotals] 重算。
  Future<void> _upsertDailyCounts(
    DateTime date,
    StudyStatisticsDelta delta,
    int newWords,
  ) async {
    await customStatement(
      '''
      INSERT INTO daily_study_records (date, input_words, output_words, new_words)
      VALUES (?, ?, ?, ?)
      ON CONFLICT(date) DO UPDATE SET
        input_words = daily_study_records.input_words + excluded.input_words,
        output_words = daily_study_records.output_words + excluded.output_words,
        new_words = daily_study_records.new_words + excluded.new_words
      ''',
      [_seconds(date), delta.inputWords, delta.outputWords, newWords],
    );
  }

  Future<void> _addToOwnerRow(
    String owner,
    DateTime date,
    String stage,
    StudyStatisticsDelta delta, {
    int newWords = 0,
  }) async {
    await customStatement(
      '''
      INSERT INTO study_time_owner_records (
        owner_id,
        date,
        stage,
        study_time_milliseconds,
        input_time_milliseconds,
        output_time_milliseconds,
        input_words,
        output_words,
        new_words
      ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
      ON CONFLICT(date, stage, owner_id) DO UPDATE SET
        $_addOwnerValues
      ''',
      [
        owner,
        _seconds(date),
        stage,
        delta.studyTimeMilliseconds,
        delta.inputTimeMilliseconds,
        delta.outputTimeMilliseconds,
        stage.isEmpty ? delta.inputWords : 0,
        stage.isEmpty ? delta.outputWords : 0,
        stage.isEmpty ? newWords : 0,
      ],
    );
  }

  /// 并入后删除来源行；不重算合计（调用方与其它写入一起重算）。
  Future<List<StudyTimeOwnerRow>> _mergeOwnerRows({
    required String from,
    required String to,
  }) async {
    if (from == to) throw ArgumentError('学习时长拥有者不能并入自身');
    final keys = {
      for (final row in await (select(
        studyTimeOwnerRecords,
      )..where((row) => row.ownerId.equals(from))).get())
        (row.date, _stageOf(row.stage)),
    };
    if (keys.isEmpty) return const [];
    await customStatement(
      '''
      INSERT INTO study_time_owner_records (
        owner_id,
        date,
        stage,
        study_time_milliseconds,
        input_time_milliseconds,
        output_time_milliseconds,
        input_words,
        output_words,
        new_words
      )
      SELECT ?, date, stage, study_time_milliseconds, input_time_milliseconds,
        output_time_milliseconds, input_words, output_words, new_words
      FROM study_time_owner_records
      WHERE owner_id = ?
      ON CONFLICT(date, stage, owner_id) DO UPDATE SET
        $_addOwnerValues
      ''',
      [to, from],
    );
    await (delete(
      studyTimeOwnerRecords,
    )..where((row) => row.ownerId.equals(from))).go();
    return _ownerRowsAt(to, keys);
  }

  Future<List<StudyTimeOwnerRow>> _ownerRowsAt(
    String owner,
    Set<(DateTime, StudyStage?)> keys,
  ) async {
    final dates = {for (final (date, _) in keys) date};
    final wanted = {
      for (final (date, stage) in keys)
        _ownerKey(owner, date, _stageValue(stage)),
    };
    final rows = await (select(
      studyTimeOwnerRecords,
    )..where((row) => row.ownerId.equals(owner) & row.date.isIn(dates))).get();
    return [
      for (final row in rows)
        if (wanted.contains(_ownerKey(row.ownerId, row.date, row.stage)))
          _ownerRowOf(row),
    ];
  }

  /// 把 [dates] 的每日总量和分阶段时长重算为各拥有者之和。
  ///
  /// 每日行的时长取总量行之和（没有拥有者行时归零，词数与打卡保留）；分阶段行
  /// 只在有拥有者行时创建，已有但不再有拥有者行的阶段归零，
  /// 与原先「只有时长时才写阶段行」的行为一致。
  Future<void> _recomputeTotals(Set<DateTime> dates) async {
    for (final date in dates) {
      final sums = await _ownerSums(date);
      final total = sums[studyTimeTotalStage];
      await customStatement(
        '''
        INSERT INTO daily_study_records (
          date,
          study_time_milliseconds,
          input_time_milliseconds,
          output_time_milliseconds,
          input_words,
          output_words,
          new_words
        ) VALUES (?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(date) DO UPDATE SET
          $_replaceOwnerValues
        ''',
        [
          _seconds(date),
          total?.study ?? 0,
          total?.input ?? 0,
          total?.output ?? 0,
          total?.inputWords ?? 0,
          total?.outputWords ?? 0,
          total?.newWords ?? 0,
        ],
      );
      final stages = {
        for (final row in await (select(
          dailyStageStudyRecords,
        )..where((row) => row.date.equals(date))).get())
          row.stage,
        for (final value in sums.keys)
          if (_stageOf(value) case final stage?) stage,
      };
      for (final stage in stages) {
        final sum = sums[stage.name];
        await customStatement(
          '''
          INSERT INTO daily_stage_study_records (
            date,
            stage,
            study_time_milliseconds,
            input_time_milliseconds,
            output_time_milliseconds
          ) VALUES (?, ?, ?, ?, ?)
          ON CONFLICT(date, stage) DO UPDATE SET
            $_replaceDurations
          ''',
          [
            _seconds(date),
            stage.index,
            sum?.study ?? 0,
            sum?.input ?? 0,
            sum?.output ?? 0,
          ],
        );
      }
    }
  }

  Future<
    Map<
      String,
      ({
        int study,
        int input,
        int output,
        int inputWords,
        int outputWords,
        int newWords,
      })
    >
  >
  _ownerSums(DateTime date) async {
    final rows = await customSelect(
      '''
      SELECT stage,
        SUM(study_time_milliseconds) AS study,
        SUM(input_time_milliseconds) AS input,
        SUM(output_time_milliseconds) AS output,
        SUM(input_words) AS input_words,
        SUM(output_words) AS output_words,
        SUM(new_words) AS new_words
      FROM study_time_owner_records
      WHERE date = ?
      GROUP BY stage
      ''',
      variables: [Variable<int>(_seconds(date))],
      readsFrom: {studyTimeOwnerRecords},
    ).get();
    return {
      for (final row in rows)
        row.read<String>('stage'): (
          study: row.read<int>('study'),
          input: row.read<int>('input'),
          output: row.read<int>('output'),
          inputWords: row.read<int>('input_words'),
          outputWords: row.read<int>('output_words'),
          newWords: row.read<int>('new_words'),
        ),
    };
  }

  Future<int> _upsertWordForms(Map<String, DateTime> wordForms) async {
    if (wordForms.isEmpty) return 0;
    final existing = await (select(
      learnedWordForms,
    )..where((row) => row.wordForm.isIn(wordForms.keys))).get();
    for (final entry in wordForms.entries) {
      await customStatement(
        '''
        INSERT INTO learned_word_forms (word_form, first_learned_at)
        VALUES (?, ?)
        ON CONFLICT(word_form) DO UPDATE SET
          first_learned_at = MIN(learned_word_forms.first_learned_at,
                                 excluded.first_learned_at)
        ''',
        [entry.key, entry.value.millisecondsSinceEpoch ~/ 1000],
      );
    }
    return wordForms.length - existing.length;
  }

  void _validateDelta(StudyStatisticsDelta delta) {
    final values = <String, int>{
      'studyTimeMilliseconds': delta.studyTimeMilliseconds,
      'inputTimeMilliseconds': delta.inputTimeMilliseconds,
      'outputTimeMilliseconds': delta.outputTimeMilliseconds,
      'inputWords': delta.inputWords,
      'outputWords': delta.outputWords,
    };
    for (final entry in values.entries) {
      if (entry.value < 0) {
        throw ArgumentError.value(entry.value, entry.key, '不能为负数。');
      }
    }
  }
}

const _addOwnerValues = '''
  study_time_milliseconds = study_time_owner_records.study_time_milliseconds +
    excluded.study_time_milliseconds,
  input_time_milliseconds = study_time_owner_records.input_time_milliseconds +
    excluded.input_time_milliseconds,
  output_time_milliseconds = study_time_owner_records.output_time_milliseconds +
    excluded.output_time_milliseconds,
  input_words = study_time_owner_records.input_words + excluded.input_words,
  output_words = study_time_owner_records.output_words + excluded.output_words,
  new_words = study_time_owner_records.new_words + excluded.new_words
''';

const _replaceDurations = '''
  study_time_milliseconds = excluded.study_time_milliseconds,
  input_time_milliseconds = excluded.input_time_milliseconds,
  output_time_milliseconds = excluded.output_time_milliseconds
''';

const _replaceOwnerValues = '''
  study_time_milliseconds = excluded.study_time_milliseconds,
  input_time_milliseconds = excluded.input_time_milliseconds,
  output_time_milliseconds = excluded.output_time_milliseconds,
  input_words = excluded.input_words,
  output_words = excluded.output_words,
  new_words = excluded.new_words
''';

/// 迁移与演示数据共用：把每日表的时长记为占位拥有者的总量行（只复制有时长的行）。
const copyTotalsToLocalOwnerSql =
    '''
  INSERT INTO study_time_owner_records (
    owner_id, date, stage, study_time_milliseconds, input_time_milliseconds,
    output_time_milliseconds
  )
  SELECT '$studyTimeLocalOwner', date, '$studyTimeTotalStage',
    study_time_milliseconds, input_time_milliseconds, output_time_milliseconds
  FROM daily_study_records
  WHERE study_time_milliseconds > 0
    OR input_time_milliseconds > 0
    OR output_time_milliseconds > 0
''';

/// 当前 schema 下把每日总量（时长与词数）记为占位拥有者的行。
const copyStatisticsToLocalOwnerSql =
    '''
  INSERT INTO study_time_owner_records (
    owner_id, date, stage, study_time_milliseconds, input_time_milliseconds,
    output_time_milliseconds, input_words, output_words, new_words
  )
  SELECT '$studyTimeLocalOwner', date, '$studyTimeTotalStage',
    study_time_milliseconds, input_time_milliseconds, output_time_milliseconds,
    input_words, output_words, new_words
  FROM daily_study_records
  WHERE study_time_milliseconds > 0 OR input_time_milliseconds > 0
    OR output_time_milliseconds > 0 OR input_words > 0
    OR output_words > 0 OR new_words > 0
''';

/// 迁移与演示数据共用：把分阶段表的时长记为占位拥有者的阶段行（阶段序号映射为枚举名）。
final copyStageTotalsToLocalOwnerSql =
    '''
  INSERT INTO study_time_owner_records (
    owner_id, date, stage, study_time_milliseconds, input_time_milliseconds,
    output_time_milliseconds
  )
  SELECT '$studyTimeLocalOwner', date, CASE stage ${_stageNameCases()} END,
    study_time_milliseconds, input_time_milliseconds, output_time_milliseconds
  FROM daily_stage_study_records
  WHERE stage BETWEEN 0 AND ${StudyStage.values.length - 1}
    AND (study_time_milliseconds > 0
      OR input_time_milliseconds > 0
      OR output_time_milliseconds > 0)
''';

String _stageNameCases() => [
  for (final stage in StudyStage.values)
    "WHEN ${stage.index} THEN '${stage.name}'",
].join(' ');

DateTime _dateOnly(DateTime value) =>
    DateTime(value.year, value.month, value.day);

/// 每日统计表的日期按 Unix 秒存储（Drift 默认的 DateTime 编码）。
int _seconds(DateTime date) => date.millisecondsSinceEpoch ~/ 1000;

String _stageValue(StudyStage? stage) => stage?.name ?? studyTimeTotalStage;

/// 阶段值映射为枚举；空串为总量行。未知阶段说明数据损坏，直接失败。
StudyStage? _stageOf(String value) {
  if (value == studyTimeTotalStage) return null;
  for (final stage in StudyStage.values) {
    if (stage.name == value) return stage;
  }
  throw StateError('未知学习阶段');
}

String _ownerKey(String owner, DateTime date, String stage) =>
    '$owner|${_seconds(_dateOnly(date))}|$stage';

StudyTimeOwnerRow _ownerRowOf(StudyTimeOwnerRecord row) => StudyTimeOwnerRow(
  ownerId: row.ownerId,
  date: row.date,
  stage: _stageOf(row.stage),
  studyTimeMilliseconds: row.studyTimeMilliseconds,
  inputTimeMilliseconds: row.inputTimeMilliseconds,
  outputTimeMilliseconds: row.outputTimeMilliseconds,
  inputWords: row.inputWords,
  outputWords: row.outputWords,
  newWords: row.newWords,
);

extension on StudyStatisticsDelta {
  bool get hasStageDuration =>
      studyTimeMilliseconds > 0 ||
      inputTimeMilliseconds > 0 ||
      outputTimeMilliseconds > 0;

  bool get hasOwnerValues =>
      hasStageDuration || inputWords > 0 || outputWords > 0;
}
