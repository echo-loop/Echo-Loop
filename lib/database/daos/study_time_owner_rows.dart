import '../../models/study_stage.dart';

/// 学习统计的一行拥有者记录（某设备某日某阶段的时长与总量词数）。
///
/// [stage] 为 null 表示当日总量行。时长均为毫秒。
final class StudyTimeOwnerRow {
  const StudyTimeOwnerRow({
    required this.ownerId,
    required this.date,
    required this.stage,
    required this.studyTimeMilliseconds,
    required this.inputTimeMilliseconds,
    required this.outputTimeMilliseconds,
    this.inputWords = 0,
    this.outputWords = 0,
    this.newWords = 0,
  });

  final String ownerId;

  /// 本地日期（只保留年月日）。
  final DateTime date;
  final StudyStage? stage;
  final int studyTimeMilliseconds;
  final int inputTimeMilliseconds;
  final int outputTimeMilliseconds;
  final int inputWords;
  final int outputWords;
  final int newWords;

  bool hasSameValues(StudyTimeOwnerRow other) =>
      studyTimeMilliseconds == other.studyTimeMilliseconds &&
      inputTimeMilliseconds == other.inputTimeMilliseconds &&
      outputTimeMilliseconds == other.outputTimeMilliseconds &&
      inputWords == other.inputWords &&
      outputWords == other.outputWords &&
      newWords == other.newWords;
}

/// 学习时长写入的拥有者端口：由同步模块实现，数据库层不依赖账号与同步状态。
///
/// 两个方法都在学习统计写入事务内调用；抛出异常会回滚整次写入，
/// 实现方只应对无法写入的情况抛出。
abstract interface class StudyTimeOwnership {
  /// 本次写入记入的拥有者：当前账号的同步设备标识，未绑定时为占位拥有者。
  Future<String> currentOwner();

  /// [ownerId] 的拥有者行在本次写入中发生变化（[rows] 为变化后的整行）。
  Future<void> onOwnerRowsChanged(String ownerId, List<StudyTimeOwnerRow> rows);
}

/// 远端拥有者行投影的结果。
typedef StudyTimeReplacement = ({int rows, int days});
