import 'package:drift/drift.dart';

/// 每个账号在本机的同步身份；编号与 Cursor 随数据库持久化。
@DataClassName('SyncClientStateRow')
class SyncClientStates extends Table {
  TextColumn get userId => text()();
  TextColumn get clientId => text()();
  IntColumn get lastIssuedMutationId =>
      integer().withDefault(const Constant(0))();
  IntColumn get committedMutationId =>
      integer().withDefault(const Constant(0))();
  IntColumn get acknowledgedMutationId =>
      integer().withDefault(const Constant(0))();
  IntColumn get pullCursor => integer().withDefault(const Constant(0))();
  BoolColumn get bootstrapCompleted =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get firstSyncCompleted =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get initialChoiceDeferred =>
      boolean().withDefault(const Constant(false))();
  TextColumn get initialSyncPlanJson => text().nullable()();
  DateTimeColumn get lastSuccessfulSyncAt => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {userId};

  @override
  List<Set<Column>> get uniqueKeys => [
    {userId, clientId},
  ];

  @override
  List<String> get customConstraints => [
    'CHECK (last_issued_mutation_id BETWEEN 0 AND 9007199254740991)',
    'CHECK (committed_mutation_id BETWEEN 0 AND last_issued_mutation_id)',
    'CHECK (acknowledged_mutation_id BETWEEN 0 AND committed_mutation_id)',
    'CHECK (pull_cursor BETWEEN 0 AND 9007199254740991)',
  ];
}

/// 已确认的失败结果也保留在日志中，避免清理待传队列时丢失业务失败信息。
@DataClassName('SyncMutationRow')
class SyncMutations extends Table {
  TextColumn get userId => text()();
  TextColumn get clientId => text()();
  IntColumn get mutationId => integer()();
  TextColumn get entityType => text()();
  TextColumn get naturalKey => text()();
  TextColumn get action => text()();
  IntColumn get baseVersion => integer().nullable()();
  TextColumn get dataJson => text()();
  IntColumn get predecessorMutationId => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get firstSentAt => dateTime().nullable()();
  TextColumn get resultJson => text().nullable()();

  @override
  Set<Column> get primaryKey => {userId, clientId, mutationId};

  @override
  List<String> get customConstraints => [
    'FOREIGN KEY (user_id, client_id) REFERENCES sync_client_states '
        '(user_id, client_id) ON DELETE CASCADE',
    'CHECK (mutation_id BETWEEN 1 AND 9007199254740991)',
    'CHECK (base_version IS NULL OR base_version BETWEEN 1 AND 9007199254740991)',
    'CHECK (predecessor_mutation_id IS NULL OR '
        'predecessor_mutation_id BETWEEN 1 AND mutation_id - 1)',
  ];
}

/// 轻量权威基线；业务界面继续读取原有业务表。
@DataClassName('SyncAuthoritativeRecordRow')
class SyncAuthoritativeRecords extends Table {
  TextColumn get userId => text().references(
    SyncClientStates,
    #userId,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get entityType => text()();
  TextColumn get naturalKey => text()();
  TextColumn get entityId => text().nullable()();
  IntColumn get serverVersion => integer()();
  TextColumn get dataJson => text()();
  BoolColumn get deleted => boolean()();

  @override
  Set<Column> get primaryKey => {userId, entityType, naturalKey};

  @override
  List<String> get customConstraints => [
    'CHECK (server_version BETWEEN 0 AND 9007199254740991)',
  ];
}
