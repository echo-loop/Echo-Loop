import 'package:drift/drift.dart';

import '../../../database/app_database.dart';

/// 退出账号时清理属于账号的学习统计与查词历史。
///
/// 本地合集、其中的材料及材料的学习进度保留；统计与查词历史不随合集走，退出即清空。
class AccountStudyDataCleaner {
  AccountStudyDataCleaner({required AppDatabase database}) : _db = database;

  final AppDatabase _db;

  /// 在同一事务中清空日统计、阶段统计、学习时长拥有者行、已学词形与查词历史。
  ///
  /// 拥有者行包含其它设备同步来的时长，重新登录后由云端重新下发。
  Future<void> clear() => _db.transaction(() async {
    // 合集外仍被本地列表引用的共享材料也必须释放账号进度。
    final audio = _db.audioItems;
    final shared = _db.selectOnly(audio)
      ..addColumns([audio.id])
      ..where(
        audio.remoteAudioId.isNotNull() | audio.podcastEpisodeGuid.isNotNull(),
      );
    await (_db.delete(
      _db.learningProgresses,
    )..where((row) => row.audioItemId.isInQuery(shared))).go();
    await (_db.delete(
      _db.playbackStates,
    )..where((row) => row.audioItemId.isInQuery(shared))).go();
    await (_db.delete(
      _db.stageCompletions,
    )..where((row) => row.audioItemId.isInQuery(shared))).go();
    await _db.delete(_db.dailyStudyRecords).go();
    await _db.delete(_db.dailyStageStudyRecords).go();
    await _db.delete(_db.studyTimeOwnerRecords).go();
    await _db.delete(_db.learnedWordForms).go();
    await _db.delete(_db.lookupHistories).go();
  });
}
