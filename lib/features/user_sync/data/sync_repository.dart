import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart';
import '../../../services/app_logger.dart';
import '../domain/sync_json.dart';
import '../domain/sync_local_state.dart';
import '../domain/sync_protocol.dart';

/// 同步元数据的唯一写入口，业务变更通过同一 Drift 连接参与事务。
class SyncRepository {
  SyncRepository({
    required AppDatabase database,
    String Function()? createClientId,
    DateTime Function()? now,
    void Function(String)? log,
  }) : _db = database,
       _createClientId = createClientId ?? const Uuid().v4,
       _now = now ?? DateTime.now,
       _log = log ?? ((message) => AppLogger.log('UserSyncStore', message));

  final AppDatabase _db;
  final String Function() _createClientId;
  final DateTime Function() _now;
  final void Function(String) _log;

  Future<T> inSession<T>(
    bool Function() isCurrent,
    Future<T> Function() write,
  ) => _db.transaction(() async {
    if (!isCurrent()) throw StateError('同步会话已失效');
    final result = await write();
    if (!isCurrent()) throw StateError('同步会话已失效');
    return result;
  });

  Future<SyncClientState> getOrCreateClient(String userId) async {
    syncString(userId);
    return _db.transaction(() async {
      final existing = await (_db.select(
        _db.syncClientStates,
      )..where((row) => row.userId.equals(userId))).getSingleOrNull();
      if (existing != null) return _client(existing);
      final clientId = syncClientId(_createClientId());
      await _db
          .into(_db.syncClientStates)
          .insert(
            SyncClientStatesCompanion.insert(
              userId: userId,
              clientId: clientId,
              updatedAt: _now(),
            ),
          );
      return requireClient(SyncScope(userId: userId, clientId: clientId));
    });
  }

  Future<SyncClientState> requireClient(SyncScope scope) async {
    final row =
        await (_db.select(_db.syncClientStates)..where(
              (row) =>
                  row.userId.equals(scope.userId) &
                  row.clientId.equals(scope.clientId),
            ))
            .getSingleOrNull();
    if (row == null) throw StateError('同步账号或 Client ID 已失效');
    return _client(row);
  }

  /// 回调只执行所提供连接上的业务写入；网络和磁盘清理应放在事务之外。
  Future<SyncMutation> enqueue({
    required SyncScope scope,
    required String entityType,
    required String naturalKey,
    required String action,
    required int? baseVersion,
    required Map<String, Object?> data,
    required Future<void> Function(AppDatabase) writeLocal,
  }) async {
    // 在首个 await 前取得独立快照，调用方之后改动 Map 不影响操作内容。
    final frozenData = freezeSyncObject(data);
    final mutation = await _db.transaction(() async {
      final client = await requireClient(scope);
      final mutation = SyncMutation(
        mutationId: client.lastIssuedMutationId + 1,
        entityType: entityType,
        naturalKey: naturalKey,
        action: action,
        baseVersion: baseVersion,
        data: frozenData,
      );
      final predecessor =
          await (_db.select(_db.syncMutations)
                ..where(
                  (row) =>
                      _scope(row, scope) &
                      row.entityType.equals(entityType) &
                      row.naturalKey.equals(naturalKey) &
                      row.mutationId.isBiggerThanValue(
                        client.acknowledgedMutationId,
                      ),
                )
                ..orderBy([(row) => OrderingTerm.desc(row.mutationId)])
                ..limit(1))
              .getSingleOrNull();
      await writeLocal(_db);
      await _db
          .into(_db.syncMutations)
          .insert(
            SyncMutationsCompanion.insert(
              userId: scope.userId,
              clientId: scope.clientId,
              mutationId: mutation.mutationId,
              entityType: entityType,
              naturalKey: naturalKey,
              action: action,
              baseVersion: Value(baseVersion),
              dataJson: jsonEncode(mutation.data),
              predecessorMutationId: Value(predecessor?.mutationId),
              createdAt: _now(),
            ),
          );
      await (_db.update(
        _db.syncClientStates,
      )..where((row) => row.userId.equals(scope.userId))).write(
        SyncClientStatesCompanion(
          lastIssuedMutationId: Value(mutation.mutationId),
          updatedAt: Value(_now()),
        ),
      );
      return mutation;
    });
    _log('本地操作与待传记录已提交 mutationId=${mutation.mutationId}');
    return mutation;
  }

  Future<List<SyncJournalEntry>> pendingMutations(SyncScope scope) async {
    final client = await requireClient(scope);
    final rows =
        await (_db.select(_db.syncMutations)
              ..where(
                (row) =>
                    _scope(row, scope) &
                    row.mutationId.isBiggerThanValue(
                      client.acknowledgedMutationId,
                    ),
              )
              ..orderBy([(row) => OrderingTerm.asc(row.mutationId)]))
            .get();
    return rows.map(_entry).toList(growable: false);
  }

  /// 首次发送前冻结基础版本；已发送的操作只能按原信封重试。
  Future<SyncMutation> prepareToSend(
    SyncScope scope,
    int mutationId, {
    int? baseVersion,
  }) => _db.transaction(() async {
    await requireClient(scope);
    final row = await _requireMutation(scope, mutationId);
    if (row.firstSentAt != null) {
      if (baseVersion != null && baseVersion != row.baseVersion) {
        throw StateError('不能修改已发送 Mutation 的基础版本');
      }
      return _entry(row).mutation;
    }
    final entry = _entry(row).mutation;
    final mutation = SyncMutation(
      mutationId: entry.mutationId,
      entityType: entry.entityType,
      naturalKey: entry.naturalKey,
      action: entry.action,
      baseVersion: baseVersion ?? entry.baseVersion,
      data: entry.data,
    );
    await (_db.update(_db.syncMutations)..where(
          (row) => _scope(row, scope) & row.mutationId.equals(mutationId),
        ))
        .write(
          SyncMutationsCompanion(
            baseVersion: Value(mutation.baseVersion),
            firstSentAt: Value(_now()),
          ),
        );
    return mutation;
  });

  /// Push 结果仅推进提交水位；安全确认和业务投影必须由后续 Pull 事务完成。
  Future<void> savePushResponse(
    SyncScope scope,
    SyncPushResponse response,
  ) async {
    await _db.transaction(() async {
      final client = await requireClient(scope);
      if (response.committedMutationId > client.lastIssuedMutationId) {
        throw StateError('服务端处理水位超过本机历史，需要恢复客户端身份');
      }
      final newlyCommitted =
          await (_db.select(_db.syncMutations)..where(
                (row) =>
                    _scope(row, scope) &
                    row.mutationId.isBiggerThanValue(
                      client.committedMutationId,
                    ) &
                    row.mutationId.isSmallerOrEqualValue(
                      response.committedMutationId,
                    ),
              ))
              .get();
      final delta = response.committedMutationId - client.committedMutationId;
      if (delta > 0 &&
          (newlyCommitted.length != delta ||
              newlyCommitted.any((row) => row.firstSentAt == null))) {
        throw StateError('Push 确认了缺失或尚未发送的操作');
      }
      for (final result in response.results) {
        final row = await _requireMutation(scope, result.mutationId);
        if (row.firstSentAt == null) throw StateError('不能保存未发送操作的 Push 结果');
        final key = switch (result) {
          SyncMutationAccepted(:final naturalKey) => naturalKey,
          SyncMutationConflict(:final naturalKey) => naturalKey,
          SyncMutationRejected(:final naturalKey) => naturalKey,
          SyncMutationDuplicate() => null,
        };
        if (key != null && key != row.naturalKey) {
          throw StateError('Push 返回了其它实体的结果');
        }
        final previous = row.resultJson;
        if (previous != null) {
          final prior = SyncMutationResult.fromJson(jsonDecode(previous));
          // 重试只返回 duplicate 时不能覆盖先前已保存的具体业务失败。
          if (result is SyncMutationDuplicate) continue;
          if (prior is! SyncMutationDuplicate &&
              jsonEncode(prior.toJson()) != jsonEncode(result.toJson())) {
            throw StateError('同一 Mutation 返回了不一致的处理结果');
          }
        }
        await (_db.update(_db.syncMutations)..where(
              (row) =>
                  _scope(row, scope) & row.mutationId.equals(result.mutationId),
            ))
            .write(
              SyncMutationsCompanion(
                resultJson: Value(jsonEncode(result.toJson())),
              ),
            );
      }
      if (response.committedMutationId > client.committedMutationId) {
        await (_db.update(
          _db.syncClientStates,
        )..where((row) => row.userId.equals(scope.userId))).write(
          SyncClientStatesCompanion(
            committedMutationId: Value(response.committedMutationId),
            updatedAt: Value(_now()),
          ),
        );
      }
    });
    _log(
      'Push 结果已保存 committed=${response.committedMutationId} count=${response.results.length}，等待 Pull 安全确认',
    );
  }

  Future<bool> saveAuthoritativeRecord(
    SyncScope scope,
    SyncAuthoritativeRecord record,
  ) => _db.transaction(() async {
    await requireClient(scope);
    final previous =
        await (_db.select(_db.syncAuthoritativeRecords)..where(
              (row) =>
                  row.userId.equals(scope.userId) &
                  row.entityType.equals(record.entityType) &
                  row.naturalKey.equals(record.naturalKey),
            ))
            .getSingleOrNull();
    if (previous != null && previous.serverVersion >= record.serverVersion) {
      return false;
    }
    await _db
        .into(_db.syncAuthoritativeRecords)
        .insertOnConflictUpdate(
          SyncAuthoritativeRecordsCompanion.insert(
            userId: scope.userId,
            entityType: record.entityType,
            naturalKey: record.naturalKey,
            entityId: Value(record.entityId),
            serverVersion: record.serverVersion,
            dataJson: jsonEncode(record.data),
            deleted: record.deleted,
          ),
        );
    return true;
  });

  Future<List<SyncAuthoritativeRecord>> authoritativeRecords(
    SyncScope scope,
  ) async {
    await requireClient(scope);
    final rows = await (_db.select(
      _db.syncAuthoritativeRecords,
    )..where((row) => row.userId.equals(scope.userId))).get();
    return rows
        .map(
          (row) => SyncAuthoritativeRecord(
            entityType: row.entityType,
            naturalKey: row.naturalKey,
            entityId: row.entityId,
            serverVersion: row.serverVersion,
            deleted: row.deleted,
            data: syncObject(jsonDecode(row.dataJson)),
          ),
        )
        .toList(growable: false);
  }

  /// 业务投影与 Cursor、水位共用事务；会话守卫在提交之前再次检查。
  Future<void> applyRemotePage({
    required SyncScope scope,
    required List<SyncAuthoritativeRecord> records,
    required int cursor,
    required int? serverLastMutationId,
    required int? acknowledgedMutationId,
    required bool replaceBaseline,
    required bool Function(SyncAuthoritativeRecord?, SyncMutation)
    matchesIntent,
    required bool Function() isCurrent,
    required Future<void> Function(
      List<SyncAuthoritativeRecord>,
      List<SyncJournalEntry>,
    )?
    project,
  }) => _db.transaction(() async {
    if (!isCurrent()) throw StateError('同步会话已失效');
    final client = await requireClient(scope);
    syncInteger(cursor);
    if (!replaceBaseline && cursor < client.pullCursor) {
      throw StateError('同步 Cursor 不允许倒退');
    }
    final committed = serverLastMutationId ?? client.committedMutationId;
    final acknowledged =
        acknowledgedMutationId ?? client.acknowledgedMutationId;
    if (committed < client.committedMutationId ||
        committed > client.lastIssuedMutationId ||
        acknowledged < client.acknowledgedMutationId ||
        acknowledged > committed) {
      throw StateError('服务端 Mutation 水位与本机历史不一致，需要恢复客户端身份');
    }
    final pending = await pendingMutations(scope);
    if (pending.length !=
            client.lastIssuedMutationId - client.acknowledgedMutationId ||
        pending.indexed.any(
          (entry) =>
              entry.$2.mutation.mutationId !=
              client.acknowledgedMutationId + entry.$1 + 1,
        )) {
      throw StateError('Mutation 日志缺失或编号不连续，需要恢复客户端身份');
    }
    final newlyCommitted = pending
        .where(
          (entry) =>
              entry.mutation.mutationId > client.committedMutationId &&
              entry.mutation.mutationId <= committed,
        )
        .toList();
    if (newlyCommitted.length != committed - client.committedMutationId ||
        newlyCommitted.any((entry) => entry.firstSentAt == null)) {
      throw StateError('服务端确认了缺失或未发送的操作');
    }
    if (replaceBaseline) {
      final previous = await authoritativeRecords(scope);
      final replacement = <(String, String), SyncAuthoritativeRecord>{
        for (final record in previous)
          (record.entityType, record.naturalKey): SyncAuthoritativeRecord(
            entityType: record.entityType,
            naturalKey: record.naturalKey,
            entityId: record.entityId,
            serverVersion: record.serverVersion,
            deleted: true,
            data: record.data,
          ),
      };
      // Bootstrap 省略墓碑，保留已知版本；相同版本的活跃快照仍有效。
      for (final record in records) {
        final key = (record.entityType, record.naturalKey);
        if ((replacement[key]?.serverVersion ?? -1) <= record.serverVersion) {
          replacement[key] = record;
        }
      }
      records = replacement.values.toList();
      await (_db.delete(
        _db.syncAuthoritativeRecords,
      )..where((row) => row.userId.equals(scope.userId))).go();
    }
    for (final record in records) {
      await saveAuthoritativeRecord(scope, record);
    }
    await (_db.update(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(scope.userId))).write(
      SyncClientStatesCompanion(
        pullCursor: Value(cursor),
        committedMutationId: Value(committed),
        acknowledgedMutationId: Value(acknowledged),
        bootstrapCompleted: const Value(true),
        updatedAt: Value(_now()),
      ),
    );
    final baseline = await authoritativeRecords(scope);
    for (final entry in pending) {
      if (entry.mutation.mutationId > acknowledged ||
          (entry.result != null && entry.result is! SyncMutationDuplicate)) {
        continue;
      }
      final matching = baseline
          .where(
            (record) =>
                record.entityType == entry.mutation.entityType &&
                record.naturalKey == entry.mutation.naturalKey,
          )
          .firstOrNull;
      final resolution = matchesIntent(matching, entry.mutation)
          ? SyncReconciliation.outcomeUnavailable
          : SyncReconciliation.intentNotPresent;
      await (_db.update(_db.syncMutations)..where(
            (row) =>
                _scope(row, scope) &
                row.mutationId.equals(entry.mutation.mutationId),
          ))
          .write(
            SyncMutationsCompanion(
              resultJson: Value(
                jsonEncode({'localReconciliation': resolution.name}),
              ),
            ),
          );
    }
    if (project != null) {
      await project(
        await authoritativeRecords(scope),
        await pendingMutations(scope),
      );
    }
    if (!isCurrent()) throw StateError('同步会话已失效');
  });

  /// 保留已处理日志供失败反馈及后继操作取基础版本；不再参与乐观重放。
  Future<SyncJournalEntry?> journalEntry(
    SyncScope scope,
    int mutationId,
  ) async {
    await requireClient(scope);
    final rows =
        await (_db.select(_db.syncMutations)..where(
              (row) => _scope(row, scope) & row.mutationId.equals(mutationId),
            ))
            .getSingleOrNull();
    return rows == null ? null : _entry(rows);
  }

  Future<void> markSuccessful(SyncScope scope) async {
    await requireClient(scope);
    await (_db.update(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(scope.userId))).write(
      SyncClientStatesCompanion(
        lastSuccessfulSyncAt: Value(_now()),
        updatedAt: Value(_now()),
      ),
    );
  }

  Future<List<SyncJournalEntry>> journal(SyncScope scope) async {
    await requireClient(scope);
    final rows =
        await (_db.select(_db.syncMutations)
              ..where((row) => _scope(row, scope))
              ..orderBy([(row) => OrderingTerm.asc(row.mutationId)]))
            .get();
    return rows.map(_entry).toList(growable: false);
  }

  Future<void> saveInitialPlan(SyncScope scope, String planJson) async {
    await requireClient(scope);
    await (_db.update(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(scope.userId))).write(
      SyncClientStatesCompanion(
        initialSyncPlanJson: Value(planJson),
        updatedAt: Value(_now()),
      ),
    );
  }

  Future<void> completeFirstSync(SyncScope scope) async {
    final client = await requireClient(scope);
    if (client.lastIssuedMutationId != client.acknowledgedMutationId) {
      throw StateError('首次同步尚未安全确认');
    }
    await (_db.update(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(scope.userId))).write(
      SyncClientStatesCompanion(
        firstSyncCompleted: const Value(true),
        updatedAt: Value(_now()),
      ),
    );
  }

  /// 新身份重新分配连续编号；调用方先保存选择或明确放弃旧意图。
  Future<SyncScope> renewClient(SyncScope scope, {required bool discardSent}) =>
      _db.transaction(() async {
        final pending = await pendingMutations(scope);
        if (!discardSent && pending.any((entry) => entry.firstSentAt != null)) {
          throw StateError('不能隐式放弃已发送操作');
        }
        await (_db.delete(
          _db.syncMutations,
        )..where((row) => _scope(row, scope))).go();
        final clientId = syncClientId(_createClientId());
        await (_db.update(
          _db.syncClientStates,
        )..where((row) => row.userId.equals(scope.userId))).write(
          SyncClientStatesCompanion(
            clientId: Value(clientId),
            lastIssuedMutationId: const Value(0),
            committedMutationId: const Value(0),
            acknowledgedMutationId: const Value(0),
            initialSyncPlanJson: const Value(null),
            updatedAt: Value(_now()),
          ),
        );
        return SyncScope(userId: scope.userId, clientId: clientId);
      });

  Future<SyncMutationRow> _requireMutation(
    SyncScope scope,
    int mutationId,
  ) async {
    final row =
        await (_db.select(_db.syncMutations)..where(
              (row) => _scope(row, scope) & row.mutationId.equals(mutationId),
            ))
            .getSingleOrNull();
    if (row == null) throw StateError('同步操作不存在 mutationId=$mutationId');
    return row;
  }

  Expression<bool> _scope($SyncMutationsTable row, SyncScope scope) =>
      row.userId.equals(scope.userId) & row.clientId.equals(scope.clientId);

  SyncClientState _client(SyncClientStateRow row) => SyncClientState(
    scope: SyncScope(userId: row.userId, clientId: row.clientId),
    lastIssuedMutationId: row.lastIssuedMutationId,
    committedMutationId: row.committedMutationId,
    acknowledgedMutationId: row.acknowledgedMutationId,
    pullCursor: row.pullCursor,
    bootstrapCompleted: row.bootstrapCompleted,
    firstSyncCompleted: row.firstSyncCompleted,
    initialSyncPlanJson: row.initialSyncPlanJson,
    lastSuccessfulSyncAt: row.lastSuccessfulSyncAt,
  );

  SyncJournalEntry _entry(SyncMutationRow row) {
    final json = row.resultJson == null
        ? null
        : syncObject(jsonDecode(row.resultJson!));
    final local = json?['localReconciliation'];
    final reconciliation = switch (local) {
      null => null,
      'outcomeUnavailable' => SyncReconciliation.outcomeUnavailable,
      'intentNotPresent' => SyncReconciliation.intentNotPresent,
      _ => throw const FormatException('未知本地同步对账结果'),
    };
    return SyncJournalEntry(
      mutation: SyncMutation(
        mutationId: row.mutationId,
        entityType: row.entityType,
        naturalKey: row.naturalKey,
        action: row.action,
        baseVersion: row.baseVersion,
        data: syncObject(jsonDecode(row.dataJson)),
      ),
      predecessorMutationId: row.predecessorMutationId,
      createdAt: row.createdAt,
      firstSentAt: row.firstSentAt,
      result: json == null || reconciliation != null
          ? null
          : SyncMutationResult.fromJson(json),
      reconciliation: reconciliation,
    );
  }
}
