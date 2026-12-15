import 'package:drift/drift.dart';

/// 未绑定同步身份时的占位拥有者；同步身份创建时改名为设备标识。
const studyTimeLocalOwner = 'local';

/// 总量行使用的阶段值。
const studyTimeTotalStage = '';

/// 学习统计拥有者行：按「拥有者 × 本地日期 × 阶段」保存时长和每日词数。
///
/// 拥有者是写入时长的设备身份（同步客户端标识），未同步时为占位拥有者
/// [studyTimeLocalOwner]。`daily_study_records` 与
/// `daily_stage_study_records` 的时长列是这些行的派生合计（各拥有者之和），
/// 由学习统计 DAO 在写入或投影的同一事务中重算。总量行的阶段为空串，
/// 阶段行的阶段取 `StudyStage` 枚举名（与同步协议的阶段白名单一致）。
class StudyTimeOwnerRecords extends Table {
  /// 拥有者：同步客户端标识或 [studyTimeLocalOwner]。
  TextColumn get ownerId => text()();

  /// 日期（只保留年月日），与每日统计表的日期编码一致。
  DateTimeColumn get date => dateTime()();

  /// 阶段：[studyTimeTotalStage] 表示当日总量，否则为 `StudyStage` 枚举名。
  TextColumn get stage => text()();

  /// 学习时长（毫秒）。
  IntColumn get studyTimeMilliseconds =>
      integer().withDefault(const Constant(0))();

  /// 输入时长（毫秒）。
  IntColumn get inputTimeMilliseconds =>
      integer().withDefault(const Constant(0))();

  /// 输出时长（毫秒）。
  IntColumn get outputTimeMilliseconds =>
      integer().withDefault(const Constant(0))();

  /// 当日输入词数，只记在空阶段的总量行。
  IntColumn get inputWords => integer().withDefault(const Constant(0))();

  /// 当日输出词数，只记在空阶段的总量行。
  IntColumn get outputWords => integer().withDefault(const Constant(0))();

  /// 当日首次学到的本机唯一词形数，只记在空阶段的总量行。
  IntColumn get newWords => integer().withDefault(const Constant(0))();

  /// 按日期在前，重算某日合计时可直接走主键前缀。
  @override
  Set<Column> get primaryKey => {date, stage, ownerId};
}
