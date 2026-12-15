import 'package:echo_loop/database/daos/study_time_owner_rows.dart';
import 'package:echo_loop/features/user_sync/domain/study_time_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/sync_json.dart';
import 'package:echo_loop/models/study_stage.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, Object?> stagePayload({
    Object? stage = 'listenAndRepeat',
    Object? localDate = '2026-12-02',
    Object? studyTimeMs = 1000,
  }) => {
    'clientId': 'client-a',
    'localDate': localDate,
    'stage': stage,
    'studyTimeMs': studyTimeMs,
    'inputTimeMs': 0,
    'outputTimeMs': 500,
  };

  Map<String, Object?> dayPayload({
    Object? inputWords = 12,
    Object? outputWords = 4,
    Object? newWords = 3,
  }) => {
    'clientId': 'client-a',
    'localDate': '2026-12-02',
    'studyTimeMs': 1000,
    'inputTimeMs': 500,
    'outputTimeMs': 500,
    'inputWords': inputWords,
    'outputWords': outputWords,
    'newWords': newWords,
  };

  test('阶段白名单与 StudyStage 枚举名一一对应，与服务端约定的列表一致', () {
    expect(StudyStage.values.map((stage) => stage.name), [
      'blindListen',
      'intensiveListen',
      'listenAndRepeat',
      'retell',
      'reviewDifficultPractice',
      'savedSentencesReview',
      'savedVocabularyReview',
      'freePlayer',
    ]);
    for (final stage in StudyStage.values) {
      expect(studyStageOf(stage.name), stage);
    }
    expect(() => studyStageOf('shadowing'), throwsFormatException);
  });

  test('键与载荷：总量行与阶段行分属两个实体，往返解码一致', () {
    final day = StudyTimeSyncData.fromOwnerRow(
      StudyTimeOwnerRow(
        ownerId: 'client-a',
        date: DateTime(2026, 1, 5),
        stage: null,
        studyTimeMilliseconds: 3000,
        inputTimeMilliseconds: 2000,
        outputTimeMilliseconds: 1000,
        inputWords: 24,
        outputWords: 3,
        newWords: 7,
      ),
    );
    expect(day.entityType, studyTimeDayEntityType);
    expect(day.naturalKey, 'client-a/2026-01-05');
    expect(day.toData(), {
      'clientId': 'client-a',
      'localDate': '2026-01-05',
      'studyTimeMs': 3000,
      'inputTimeMs': 2000,
      'outputTimeMs': 1000,
      'inputWords': 24,
      'outputWords': 3,
      'newWords': 7,
    });
    final stage = StudyTimeSyncData.decode(
      studyTimeStageDayEntityType,
      stagePayload(),
    );
    expect(stage.naturalKey, 'client-a/2026-12-02/listenAndRepeat');
    expect(stage.toData(), stagePayload());
    final row = stage.toOwnerRow();
    expect(row.date, DateTime(2026, 12, 2));
    expect(row.stage, StudyStage.listenAndRepeat);
    // 学习时长的键按 UTF-8 字节限制，不受旧实体 256 字符上限约束。
    expect(
      syncNaturalKey(stage.naturalKey, studyTimeStageDayEntityType),
      stage.naturalKey,
    );
  });

  test('严格校验：缺字段、未知字段、未知阶段、无效日期与超范围时长都拒绝', () {
    final invalid = <Map<String, Object?>>[
      {...stagePayload()}..remove('outputTimeMs'),
      {...stagePayload(), 'extra': 1},
      stagePayload(stage: 'unknown'),
      stagePayload(localDate: '2026-02-30'),
      stagePayload(localDate: '2026-2-3'),
      stagePayload(studyTimeMs: -1),
      stagePayload(studyTimeMs: maxStudyTimeDayMilliseconds + 1),
      stagePayload(studyTimeMs: 1.5),
    ];
    for (final payload in invalid) {
      expect(
        () => StudyTimeSyncData.decode(studyTimeStageDayEntityType, payload),
        throwsFormatException,
        reason: '$payload',
      );
    }
    // 总量行不能携带阶段。
    expect(
      () => StudyTimeSyncData.decode(studyTimeDayEntityType, stagePayload()),
      throwsFormatException,
    );
    expect(
      StudyTimeSyncData.decode(
        studyTimeStageDayEntityType,
        stagePayload(studyTimeMs: maxStudyTimeDayMilliseconds),
      ).studyTimeMs,
      maxStudyTimeDayMilliseconds,
    );
  });

  test('每日统计词数往返编码并兼容旧载荷缺失词数', () {
    final data = StudyTimeSyncData.decode(studyTimeDayEntityType, dayPayload());
    expect(data.toData(), dayPayload());
    expect(data.toOwnerRow().newWords, 3);

    final legacyPayload = dayPayload()
      ..remove('inputWords')
      ..remove('outputWords')
      ..remove('newWords');
    final legacyData = StudyTimeSyncData.decode(
      studyTimeDayEntityType,
      legacyPayload,
    );
    expect(legacyData.inputWords, 0);
    expect(legacyData.outputWords, 0);
    expect(legacyData.newWords, 0);
    expect(legacyData.toData(), {
      ...legacyPayload,
      'inputWords': 0,
      'outputWords': 0,
      'newWords': 0,
    });

    final partiallyUpgradedPayload = dayPayload()..remove('newWords');
    final partiallyUpgradedData = StudyTimeSyncData.decode(
      studyTimeDayEntityType,
      partiallyUpgradedPayload,
    );
    expect(partiallyUpgradedData.inputWords, 12);
    expect(partiallyUpgradedData.outputWords, 4);
    expect(partiallyUpgradedData.newWords, 0);

    for (final payload in [
      dayPayload(inputWords: -1),
      dayPayload(outputWords: 1.5),
      dayPayload(newWords: maxStudyWordCountPerDay + 1),
      {...dayPayload()}..remove('studyTimeMs'),
      {...dayPayload(), 'extra': 1},
    ]) {
      expect(
        () => StudyTimeSyncData.decode(studyTimeDayEntityType, payload),
        throwsFormatException,
        reason: '$payload',
      );
    }

    final stage = StudyTimeSyncData.decode(
      studyTimeStageDayEntityType,
      stagePayload(),
    );
    expect(stage.inputWords, 0);
    expect(stage.newWords, 0);
  });
}
