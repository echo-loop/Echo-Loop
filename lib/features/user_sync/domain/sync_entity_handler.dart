import 'sync_local_state.dart';
import 'sync_protocol.dart';

/// 实体语义与同步循环分离；投影回调必须只写当前事务中的业务表。
abstract interface class SyncEntityHandler {
  String get entityType;
  SyncAuthoritativeRecord decode(SyncRemoteRecord record);
  bool matchesIntent(SyncAuthoritativeRecord? baseline, SyncMutation mutation);
  SyncAuthoritativeRecord? recordFromResult(SyncJournalEntry entry);
  SyncAuthoritativeRecord replay(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  );
  Future<void> project(SyncScope scope, List<SyncAuthoritativeRecord> records);

  /// 本机操作确定未生效（[SyncJournalEntry.isFailed]）时，在保存该结果的同一事务中、
  /// 业务投影之前调用。Handler 决定本机资料如何保留；只能写当前事务中的业务表。
  Future<void> onLocalIntentFailed(SyncScope scope, SyncJournalEntry entry);
}
