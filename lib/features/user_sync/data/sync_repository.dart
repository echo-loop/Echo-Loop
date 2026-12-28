import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart';
import '../../../services/app_logger.dart';
import '../domain/favorite_review_sync_model.dart';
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

  /// 只读查询账号的同步客户端；不存在时返回 null，不创建新 Client ID。
  Future<SyncClientState?> clientForUser(String userId) async {
    syncString(userId);
    final existing = await (_db.select(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(userId))).getSingleOrNull();
    return existing == null ? null : _client(existing);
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
  ///
  /// [replaceUnsent] 用于整行替换的实体（学习时长拥有者行）：同键最新一条操作尚未
  /// 发送且动作与基础版本相同时，直接改写它的数据而不新增操作，队列中同一键只保留
  /// 最新快照。已发送的操作不可改写（重试必须使用原信封），此时照常追加新操作。
  Future<SyncMutation> enqueue({
    required SyncScope scope,
    required String entityType,
    required String naturalKey,
    required String action,
    required int? baseVersion,
    required Map<String, Object?> data,
    required Future<void> Function(AppDatabase) writeLocal,
    bool replaceUnsent = false,
  }) async {
    // 在首个 await 前取得独立快照，调用方之后改动 Map 不影响操作内容。
    final frozenData = freezeSyncObject(data);
    var coalesced = false;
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
      if (replaceUnsent &&
          predecessor != null &&
          predecessor.firstSentAt == null &&
          predecessor.action == action &&
          predecessor.baseVersion == baseVersion) {
        await (_db.update(_db.syncMutations)..where(
              (row) =>
                  _scope(row, scope) &
                  row.mutationId.equals(predecessor.mutationId),
            ))
            .write(
              SyncMutationsCompanion(dataJson: Value(jsonEncode(frozenData))),
            );
        coalesced = true;
        return SyncMutation(
          mutationId: predecessor.mutationId,
          entityType: entityType,
          naturalKey: naturalKey,
          action: action,
          baseVersion: baseVersion,
          data: frozenData,
        );
      }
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
    _log(
      coalesced
          ? '本地操作已合并到未发送的同键待传记录 event=mutation_coalesced mutationId=${mutation.mutationId} action=$action'
          : '本地操作与待传记录已提交 event=mutation_enqueued mutationId=${mutation.mutationId} action=$action baseVersion=$baseVersion',
    );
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
        throw const SyncIdentityException('服务端处理水位超过本机历史');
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
        throw const SyncIdentityException('Push 确认了缺失或尚未发送的操作');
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
      'Push 结果已保存 event=push_saved committed=${response.committedMutationId} count=${response.results.length}，等待 Pull 安全确认',
    );
  }

  ///
  /// [replaceSameVersion] 用于服务端返回的记录：同版本的基线可能由本机操作推算而来，
  /// 不含服务端合并的内容（如保留的收藏显示文本），须以服务端内容为准。
  Future<bool> saveAuthoritativeRecord(
    SyncScope scope,
    SyncAuthoritativeRecord record, {
    bool replaceSameVersion = false,
  }) => _db.transaction(() async {
    await requireClient(scope);
    final previous =
        await (_db.select(_db.syncAuthoritativeRecords)..where(
              (row) =>
                  row.userId.equals(scope.userId) &
                  row.entityType.equals(record.entityType) &
                  row.naturalKey.equals(record.naturalKey),
            ))
            .getSingleOrNull();
    if (previous != null &&
        (previous.serverVersion > record.serverVersion ||
            (previous.serverVersion == record.serverVersion &&
                !replaceSameVersion))) {
      _log(
        '权威记录版本检查 event=record_version_check entityType=${record.entityType} '
        'incomingVersion=${record.serverVersion} currentVersion=${previous.serverVersion} '
        'decision=ignored deleted=${record.deleted}',
      );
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
    _log(
      '权威记录版本检查 event=record_version_check entityType=${record.entityType} '
      'incomingVersion=${record.serverVersion} currentVersion=${previous?.serverVersion} '
      'decision=applied deleted=${record.deleted}',
    );
    return true;
  });

  Future<List<SyncAuthoritativeRecord>> authoritativeRecords(
    SyncScope scope, {
    Iterable<String>? entityTypes,
  }) async {
    await requireClient(scope);
    final query = _db.select(_db.syncAuthoritativeRecords)
      ..where((row) => row.userId.equals(scope.userId));
    if (entityTypes != null) {
      query.where((row) => row.entityType.isIn(entityTypes));
    }
    final rows = await query.get();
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
  ///
  /// [replacedEntityTypes] 非 null 表示本页是这些实体的完整快照（Bootstrap）：只替换
  /// 这些实体的基线，快照中没有的记录按已删除保留版本和原有数据（不是服务端删除记录的
  /// 格式，投影删除时只能依赖身份字段）；其它实体（未声明拉取的关闭类别）的基线不受影响。
  /// null 表示增量 Pull。
  ///
  /// [recoveredRecords] 是由已处理的本机操作推算的记录，先于 [records] 保存；同版本时
  /// 以服务端返回的 [records] 为准。
  ///
  /// [appliedMutations] 是本页中由本机操作产生的变更（保留同一来源的全部记录），
  /// 用于恢复响应丢失操作的准确结果；[onIntentFailed] 在本机意图确定未生效时、
  /// 业务投影之前调用，由 Handler 决定如何保留本机资料。
  Future<void> applyRemotePage({
    bool skipIfUnchanged = false,
    required SyncScope scope,
    required List<SyncAuthoritativeRecord> records,
    List<SyncAuthoritativeRecord> recoveredRecords = const [],
    required int cursor,
    required int? serverLastMutationId,
    required int? acknowledgedMutationId,
    required Set<String>? replacedEntityTypes,
    required List<SyncOriginChange> appliedMutations,
    required bool Function(SyncAuthoritativeRecord?, SyncMutation)
    matchesIntent,
    required Future<void> Function(SyncJournalEntry) onIntentFailed,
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
    if (replacedEntityTypes == null && cursor < client.pullCursor) {
      throw StateError('同步 Cursor 不允许倒退');
    }
    final committed = serverLastMutationId ?? client.committedMutationId;
    final acknowledged =
        acknowledgedMutationId ?? client.acknowledgedMutationId;
    if (committed < client.committedMutationId ||
        committed > client.lastIssuedMutationId ||
        acknowledged < client.acknowledgedMutationId ||
        acknowledged > committed) {
      throw const SyncIdentityException('服务端 Mutation 水位与本机历史不一致');
    }
    final pending = await pendingMutations(scope);
    if (pending.length !=
            client.lastIssuedMutationId - client.acknowledgedMutationId ||
        pending.indexed.any(
          (entry) =>
              entry.$2.mutation.mutationId !=
              client.acknowledgedMutationId + entry.$1 + 1,
        )) {
      throw const SyncIdentityException('Mutation 日志缺失或编号不连续');
    }
    // 在事务内复核待传操作，避免漏掉拉取期间入队的本地修改。
    if (skipIfUnchanged &&
        client.bootstrapCompleted &&
        replacedEntityTypes == null &&
        records.isEmpty &&
        appliedMutations.isEmpty &&
        pending.isEmpty &&
        cursor == client.pullCursor &&
        committed == client.committedMutationId &&
        acknowledged == client.acknowledgedMutationId) {
      if (!isCurrent()) throw StateError('同步会话已失效');
      _log('同步状态无变化，跳过本地投影 event=projection_skipped cursor=$cursor');
      return;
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
      throw const SyncIdentityException('服务端确认了缺失或未发送的操作');
    }
    if (replacedEntityTypes != null) {
      final previous = await authoritativeRecords(
        scope,
        entityTypes: replacedEntityTypes,
      );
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
      // Bootstrap 不返回已删除的实体，保留本机已知的删除版本；相同版本的活跃快照仍有效。
      for (final record in records) {
        final key = (record.entityType, record.naturalKey);
        if ((replacement[key]?.serverVersion ?? -1) <= record.serverVersion) {
          replacement[key] = record;
        }
      }
      records = replacement.values.toList();
      await (_db.delete(_db.syncAuthoritativeRecords)..where(
            (row) =>
                row.userId.equals(scope.userId) &
                row.entityType.isIn(replacedEntityTypes),
          ))
          .go();
    }
    for (final record in recoveredRecords) {
      await saveAuthoritativeRecord(scope, record);
    }
    for (final record in records) {
      await saveAuthoritativeRecord(scope, record, replaceSameVersion: true);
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
    await _recoverAppliedResults(scope, pending, appliedMutations, committed);
    final baseline = await authoritativeRecords(scope);
    for (final previous in pending) {
      // 重新读取，包含刚恢复的处理结果。
      final entry = (await journalEntry(scope, previous.mutation.mutationId))!;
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
      _log(
        '响应丢失的操作已对账 event=reconciled '
        'mutationId=${entry.mutation.mutationId} '
        'entityType=${entry.mutation.entityType} action=${entry.mutation.action} '
        'baseVersion=${entry.mutation.baseVersion} '
        'observedVersion=${matching?.serverVersion} outcome=${resolution.name}',
      );
      if (resolution == SyncReconciliation.intentNotPresent) {
        await onIntentFailed(
          (await journalEntry(scope, entry.mutation.mutationId))!,
        );
      }
    }
    await _pruneJournal(scope, acknowledged);
    if (project != null) {
      await project(
        await authoritativeRecords(scope),
        await pendingMutations(scope),
      );
    }
    if (!isCurrent()) throw StateError('同步会话已失效');
  });

  bool _isRelatedReviewDeletion(
    SyncMutation mutation,
    SyncAuthoritativeRecord record,
  ) {
    if (mutation.action != 'delete' ||
        !record.deleted ||
        record.entityType != favoriteReviewEntityType) {
      return false;
    }
    final kind = FavoriteReviewKind.values
        .where((kind) => kind.favoriteEntityType == mutation.entityType)
        .firstOrNull;
    return kind != null &&
        record.naturalKey ==
            FavoriteReviewSubject(kind, mutation.naturalKey).naturalKey;
  }

  /// Pull 中带本机来源编号的变更证明该操作已被应用；原 Push 响应丢失时据此
  /// 恢复准确结果，后继操作才能继承真实版本，而不是退回原版本约束而冲突。
  Future<void> _recoverAppliedResults(
    SyncScope scope,
    List<SyncJournalEntry> pending,
    List<SyncOriginChange> appliedMutations,
    int committed,
  ) async {
    final byId = {
      for (final entry in pending) entry.mutation.mutationId: entry,
    };
    for (final (:mutationId, :record) in appliedMutations) {
      // 已安全确认的操作可能已清理，只恢复仍在队列中的操作。
      final entry = byId[mutationId];
      if (entry == null) continue;
      if (mutationId > committed || entry.firstSentAt == null) {
        throw const SyncIdentityException('服务端来源操作与本机日志不一致');
      }
      // 关联复习删除仍写入基线，但不能用它的版本确认收藏删除。
      if (_isRelatedReviewDeletion(entry.mutation, record)) continue;
      if (entry.mutation.entityType != record.entityType ||
          entry.mutation.naturalKey != record.naturalKey) {
        throw const SyncIdentityException('服务端来源操作与本机日志不一致');
      }
      final result = entry.result;
      if (result is SyncMutationAccepted &&
          result.serverVersion == record.serverVersion) {
        continue;
      }
      if (result != null && result is! SyncMutationDuplicate) {
        throw StateError('服务端来源操作与已保存的处理结果不一致');
      }
      final recovered = SyncMutationResult.fromJson({
        'mutationId': mutationId,
        'status': 'applied',
        'entityId': record.entityId,
        'naturalKey': record.naturalKey,
        'serverVersion': record.serverVersion,
      });
      await (_db.update(_db.syncMutations)..where(
            (row) => _scope(row, scope) & row.mutationId.equals(mutationId),
          ))
          .write(
            SyncMutationsCompanion(
              resultJson: Value(jsonEncode(recovered.toJson())),
            ),
          );
      _log(
        '已从 Pull 恢复丢失的处理结果 event=result_recovered mutationId=$mutationId serverVersion=${record.serverVersion}',
      );
    }
  }

  /// 日志只保留仍有用途的记录：未确认操作，以及未发送后继依赖的成功前驱。
  /// 已安全确认的失败（被拒绝、冲突或未生效）处理结果已在保存时写入业务表，
  /// 失败只通过诊断日志留痕，不再保留在队列中。
  Future<void> _pruneJournal(SyncScope scope, int acknowledged) async {
    final rows =
        await (_db.select(_db.syncMutations)
              ..where((row) => _scope(row, scope))
              ..orderBy([(row) => OrderingTerm.asc(row.mutationId)]))
            .get();
    final entries = rows.map(_entry).toList(growable: false);
    final predecessors = {
      for (final entry in entries)
        if (entry.mutation.mutationId > acknowledged &&
            entry.firstSentAt == null)
          ?entry.predecessorMutationId,
    };
    final obsolete = [
      for (final entry in entries)
        if (entry.mutation.mutationId <= acknowledged &&
            !(entry.result is SyncMutationAccepted &&
                predecessors.contains(entry.mutation.mutationId)))
          entry.mutation.mutationId,
    ];
    if (obsolete.isEmpty) return;
    await (_db.delete(
      _db.syncMutations,
    )..where((row) => _scope(row, scope) & row.mutationId.isIn(obsolete))).go();
    _log(
      '已清理无用日志 event=journal_pruned count=${obsolete.length} retained=${entries.length - obsolete.length}',
    );
  }

  /// 删除账号的同步身份、队列和权威基线；下次启动重新 Bootstrap 并走首次选择。
  Future<void> deleteSyncState({required String userId}) =>
      _db.transaction(() async {
        await (_db.delete(
          _db.syncMutations,
        )..where((row) => row.userId.equals(userId))).go();
        await (_db.delete(
          _db.syncAuthoritativeRecords,
        )..where((row) => row.userId.equals(userId))).go();
        await (_db.delete(
          _db.syncClientStates,
        )..where((row) => row.userId.equals(userId))).go();
        _log('同步身份已重置 event=sync_state_deleted');
      });

  /// 保留已处理日志供后继操作取基础版本；不再参与乐观重放。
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

  Future<SyncClientState?> findClient(String userId) async {
    final row = await (_db.select(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(userId))).getSingleOrNull();
    return row == null ? null : _client(row);
  }

  Future<bool> hasSyncClients() async =>
      (await (_db.select(_db.syncClientStates)..limit(1)).get()).isNotEmpty;

  Future<void> saveInitialPlan(SyncScope scope, String planJson) async {
    await requireClient(scope);
    await (_db.update(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(scope.userId))).write(
      SyncClientStatesCompanion(
        initialSyncPlanJson: Value(planJson),
        initialChoiceDeferred: const Value(false),
        updatedAt: Value(_now()),
      ),
    );
  }

  /// 要求下一次同步重新 Bootstrap 并替换全部基线，与 Cursor 过期的处理相同；
  /// 待传操作、水位与本机资料保留。
  Future<void> requireBootstrap(SyncScope scope) async {
    await requireClient(scope);
    await (_db.update(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(scope.userId))).write(
      SyncClientStatesCompanion(
        bootstrapCompleted: const Value(false),
        updatedAt: Value(_now()),
      ),
    );
    _log('下次同步将重建基线 event=bootstrap_required');
  }

  Future<void> deferInitialChoice(SyncScope scope) async {
    await requireClient(scope);
    await (_db.update(
      _db.syncClientStates,
    )..where((row) => row.userId.equals(scope.userId))).write(
      SyncClientStatesCompanion(
        initialChoiceDeferred: const Value(true),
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
  Future<SyncScope> renewClient(
    SyncScope scope, {
    required bool discardSent,
  }) => _db.transaction(() async {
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
        initialSyncPlanJson: (await requireClient(scope)).firstSyncCompleted
            ? const Value.absent()
            : const Value(null),
        updatedAt: Value(_now()),
      ),
    );
    _log(
      '已更换同步身份 event=client_renewed discarded=${pending.length} discardSent=$discardSent',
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
    initialChoiceDeferred: row.initialChoiceDeferred,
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
