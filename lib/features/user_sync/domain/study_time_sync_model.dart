import '../../../database/daos/study_time_owner_rows.dart';
import '../../../models/study_stage.dart';
import 'sync_json.dart';

/// 学习时长的两个拥有者行实体（契约 §4.3、§4.4）。
const studyTimeDayEntityType = 'study_time_day';
const studyTimeStageDayEntityType = 'study_time_stage_day';
const studyTimeEntityTypes = {
  studyTimeDayEntityType,
  studyTimeStageDayEntityType,
};

/// 单日单项时长上限：48 小时（毫秒），与服务端校验一致。
const maxStudyTimeDayMilliseconds = 172800000;
const maxStudyWordCountPerDay = 1000000;

const _dayFields = {
  'clientId',
  'localDate',
  'studyTimeMs',
  'inputTimeMs',
  'outputTimeMs',
};

const _dailyWordCountFields = {'inputWords', 'outputWords', 'newWords'};

final _localDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// 设备本地日历日（YYYY-MM-DD）。
String studyLocalDate(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

/// 解析本地日历日为当天零点（本地时间）；格式不符或日期不存在时失败。
DateTime parseStudyLocalDate(Object? value) {
  if (value is! String || !_localDatePattern.hasMatch(value)) {
    throw const FormatException('学习日期格式无效');
  }
  final parts = value.split('-').map(int.parse).toList();
  final date = DateTime(parts[0], parts[1], parts[2]);
  if (studyLocalDate(date) != value) {
    throw const FormatException('学习日期不存在');
  }
  return date;
}

/// 学习阶段白名单：与 [StudyStage] 枚举名一致（新增阶段须同时更新服务端）。
StudyStage studyStageOf(Object? value) {
  for (final stage in StudyStage.values) {
    if (stage.name == value) return stage;
  }
  throw const FormatException('未知学习阶段');
}

/// 一行学习时长的同步载荷。[stage] 为 null 时是 `study_time_day`，否则是
/// `study_time_stage_day`。只有 [clientId] 对应的设备写入该行。
final class StudyTimeSyncData {
  StudyTimeSyncData({
    required String clientId,
    required this.localDate,
    required this.stage,
    required this.studyTimeMs,
    required this.inputTimeMs,
    required this.outputTimeMs,
    this.inputWords = 0,
    this.outputWords = 0,
    this.newWords = 0,
  }) : clientId = syncClientId(clientId) {
    for (final value in [studyTimeMs, inputTimeMs, outputTimeMs]) {
      if (value < 0 || value > maxStudyTimeDayMilliseconds) {
        throw const FormatException('学习时长超出协议范围');
      }
    }
    for (final value in [inputWords, outputWords, newWords]) {
      if (value < 0 || value > maxStudyWordCountPerDay) {
        throw const FormatException('每日词数超出协议范围');
      }
    }
  }

  /// 本机拥有者行转为载荷；时长超出协议范围时失败（只留本机）。
  factory StudyTimeSyncData.fromOwnerRow(StudyTimeOwnerRow row) =>
      StudyTimeSyncData(
        clientId: row.ownerId,
        localDate: DateTime(row.date.year, row.date.month, row.date.day),
        stage: row.stage,
        studyTimeMs: row.studyTimeMilliseconds,
        inputTimeMs: row.inputTimeMilliseconds,
        outputTimeMs: row.outputTimeMilliseconds,
        inputWords: row.stage == null ? row.inputWords : 0,
        outputWords: row.stage == null ? row.outputWords : 0,
        newWords: row.stage == null ? row.newWords : 0,
      );

  /// 解码同步载荷：基础字段必须齐全且不能有未知字段。
  /// 每日词数在旧版本载荷中不存在，缺失时按零兼容。
  factory StudyTimeSyncData.decode(
    String entityType,
    Map<String, Object?> payload,
  ) {
    final isStage = switch (entityType) {
      studyTimeDayEntityType => false,
      studyTimeStageDayEntityType => true,
      _ => throw const FormatException('未知学习时长实体'),
    };
    final requiredFields = {..._dayFields, if (isStage) 'stage'};
    final actual = payload.keys.toSet();
    final allowedFields = {
      ...requiredFields,
      if (!isStage) ..._dailyWordCountFields,
    };
    final missing = requiredFields.difference(actual).toList()..sort();
    final unexpected = actual.difference(allowedFields).toList()..sort();
    if (missing.isNotEmpty || unexpected.isNotEmpty) {
      throw FormatException(
        '学习时长同步字段不匹配 entityType=$entityType '
        'missingFields=${missing.isEmpty ? 'none' : missing.join(',')} '
        'unexpectedFields=${unexpected.isEmpty ? 'none' : unexpected.join(',')}',
      );
    }
    return StudyTimeSyncData(
      clientId: syncClientId(payload['clientId']),
      localDate: parseStudyLocalDate(payload['localDate']),
      stage: isStage ? studyStageOf(payload['stage']) : null,
      studyTimeMs: syncInteger(payload['studyTimeMs']),
      inputTimeMs: syncInteger(payload['inputTimeMs']),
      outputTimeMs: syncInteger(payload['outputTimeMs']),
      inputWords: isStage || !payload.containsKey('inputWords')
          ? 0
          : syncInteger(payload['inputWords']),
      outputWords: isStage || !payload.containsKey('outputWords')
          ? 0
          : syncInteger(payload['outputWords']),
      newWords: isStage || !payload.containsKey('newWords')
          ? 0
          : syncInteger(payload['newWords']),
    );
  }

  final String clientId;

  /// 本地日期（当天零点）。
  final DateTime localDate;
  final StudyStage? stage;
  final int studyTimeMs;
  final int inputTimeMs;
  final int outputTimeMs;
  final int inputWords;
  final int outputWords;
  final int newWords;

  String get entityType =>
      stage == null ? studyTimeDayEntityType : studyTimeStageDayEntityType;

  /// `<clientId>/<localDate>` 或 `<clientId>/<localDate>/<stage>`。
  String get naturalKey => [
    clientId,
    studyLocalDate(localDate),
    if (stage case final stage?) stage.name,
  ].join('/');

  Map<String, Object?> toData() => {
    'clientId': clientId,
    'localDate': studyLocalDate(localDate),
    if (stage case final stage?) 'stage': stage.name,
    'studyTimeMs': studyTimeMs,
    'inputTimeMs': inputTimeMs,
    'outputTimeMs': outputTimeMs,
    if (stage == null) ...{
      'inputWords': inputWords,
      'outputWords': outputWords,
      'newWords': newWords,
    },
  };

  StudyTimeOwnerRow toOwnerRow() => StudyTimeOwnerRow(
    ownerId: clientId,
    date: localDate,
    stage: stage,
    studyTimeMilliseconds: studyTimeMs,
    inputTimeMilliseconds: inputTimeMs,
    outputTimeMilliseconds: outputTimeMs,
    inputWords: inputWords,
    outputWords: outputWords,
    newWords: newWords,
  );
}
