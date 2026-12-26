import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';

import '../../../services/app_logger.dart';
import '../data/sync_api_client.dart';
import '../data/sync_repository.dart';
import '../domain/sync_entity_handler.dart';
import '../domain/sync_local_state.dart';
import '../domain/sync_protocol.dart';

enum SyncPhase {
  stopped,
  syncing,
  idle,
  offline,
  authenticationRequired,
  error,
}

class SyncStatus {
  const SyncStatus(this.phase, {this.error, this.retryAfter});
  final SyncPhase phase;
  final Object? error;
  final Duration? retryAfter;
}

/// 只负责同步协议循环；前台轮询、首次选择及账号 JWT 绑定由接入层负责。
class SyncManager {
  SyncManager({
    required this._repository,
    required this._remote,
    required List<SyncEntityHandler> handlers,
    Set<String>? activeEntityTypes,
    Set<String> deferredEntityTypes = const {},
    this.prepareEntities,
    double Function()? jitter,
    DateTime Function()? now,
    void Function(String)? log,
  }) : _now = now ?? DateTime.now,
       _jitter = jitter ?? Random().nextDouble,
       _log = log ?? ((message) => AppLogger.log('UserSync', message)),
       _deferredEntityTypes = Set.unmodifiable(deferredEntityTypes) {
    for (final handler in handlers) {
      if (_handlers.containsKey(handler.entityType)) {
        throw ArgumentError('同步实体 Handler 重复');
      }
      _handlers[handler.entityType] = handler;
    }
    final active = activeEntityTypes ?? _handlers.keys.toSet();
    if (!_handlers.keys.toSet().containsAll(active)) {
      throw ArgumentError('参与同步的实体缺少 Handler');
    }
    _declaredEntityTypes = Set.unmodifiable(active);
  }

  /// 向服务端声明的实体类型（契约 §2.4），即用户开启同步的实体：只拉取和投影这些类型。
  ///
  /// 其余已注册 Handler 只用于发送关闭前已入队的操作并处理其结果，不再拉取或投影，
  /// 其基线停留在关闭时。接入层关闭某类同步时会把它移出首次计划；重新开启时只为该类
  /// 单独拉取完整快照并补录（见 [_bootstrapAddedEntities]），其它实体不受影响。
  late final Set<String> _declaredEntityTypes;

  /// 延后上传的高频实体（学习时长、学习进度）：学习过程中持续写入，自动触发的同步
  /// 不为它们单独推送，由学习结束、回到前台、用户操作等触发随批次上传。
  final Set<String> _deferredEntityTypes;

  /// 单次 Push 的操作上限。服务端每批最多 200 条、请求体 1 MB，收藏正文较长时也留足余量。
  static const _maxPushBatch = 100;

  /// 在最后一页投影前准备新增实体，同一事务内重新读取入队结果。
  final Future<Set<String>> Function(SyncScope scope, bool complete)?
  prepareEntities;
  final SyncRepository _repository;
  final SyncRemoteDataSource _remote;
  final DateTime Function() _now;
  final double Function() _jitter;
  final void Function(String) _log;
  final Map<String, SyncEntityHandler> _handlers = {};
  final StreamController<SyncStatus> _statuses = StreamController.broadcast();
  SyncStatus _status = const SyncStatus(SyncPhase.stopped);
  SyncStatus get status => _status;
  Stream<SyncStatus> get statuses => _statuses.stream;
  SyncScope? _scope;
  CancelToken? _cancel;
  Timer? _retry;
  DateTime? _retryAfterUntil;
  String? _retryAfterUserId;
  SyncApiException? _retryAfterFailure;
  Future<void>? _running;
  bool _requested = false;

  /// 下一次循环是否上传延后实体；只要有一次触发要求上传即为真。
  bool _uploadDeferred = false;

  /// 合并到下一次循环的触发原因，只用于诊断日志。
  final Set<String> _reasons = {};
  bool _synchronizeLocal = false;
  bool _canSkipUnchangedPull = false;
  bool _paused = false;
  bool _disposed = false;
  int _generation = 0;
  int _failures = 0;
  int _completedCycles = 0;

  /// 成功完成的同步循环数；接入层据此避免对同一循环重复整理。
  int get completedCycles => _completedCycles;

  /// 选择完成之前只能读取云端基线，不投影、不上传本地旧数据。
  Future<void> start(SyncScope scope, {required bool synchronizeLocal}) async {
    if (_disposed) throw StateError('同步管理器已释放');
    if (_declaredEntityTypes.isEmpty) throw StateError('没有参与同步的实体');
    stop();
    final generation = _generation;
    final previous = _running;
    if (previous != null) await previous;
    if (_disposed || _scope != null || _generation != generation) {
      throw StateError('同步管理器启动已被替代');
    }
    if (_retryAfterUserId != scope.userId) {
      _retryAfterUntil = null;
      _retryAfterFailure = null;
      _retryAfterUserId = null;
    }
    _scope = scope;
    _synchronizeLocal = synchronizeLocal;
    _canSkipUnchangedPull = false;
    _paused = false;
    _cancel = CancelToken();
    _failures = 0;
    _log('同步会话启动 event=manager_start synchronizeLocal=$synchronizeLocal');
    await requestSync(reason: 'start');
  }

  /// 进入后台：停止定时器和新的循环，但不取消在途请求。
  ///
  /// 取消已发出的 Push 会让服务端已处理的操作失去响应；保留在途请求，
  /// 由系统挂起或完成，回到前台后 [resume] 继续。
  void pause() {
    if (_scope == null) return;
    _paused = true;
    _requested = false;
    _retry?.cancel();
    _retry = null;
    _log('同步已暂停 event=paused inFlight=${_running != null}');
  }

  Future<void> resume() {
    if (_disposed) throw StateError('同步管理器已释放');
    _paused = false;
    _log('同步已恢复 event=resumed');
    return requestSync(reason: 'resume');
  }

  void stop() {
    _generation++;
    _scope = null;
    _paused = false;
    _requested = false;
    _retry?.cancel();
    _retry = null;
    _cancel?.cancel('同步会话结束');
    _cancel = null;
    _publish(const SyncStatus(SyncPhase.stopped));
  }

  Future<void> stopAndWait() async {
    stop();
    await _running;
  }

  /// [reason] 只用于诊断日志，例如 poll、local_change、resume、manual。
  ///
  /// [uploadDeferred] 为假时（定时轮询、窗口重新获得焦点等自动触发）待传若只有延后上传的实体，
  /// 本轮不推送；其它触发都会把它们随批次一起上传。
  Future<void> requestSync({
    String reason = 'manual',
    bool uploadDeferred = true,
  }) {
    if (_disposed) throw StateError('同步管理器已释放');
    if (_scope == null ||
        _paused ||
        _status.phase == SyncPhase.authenticationRequired) {
      return _running ?? Future.value();
    }
    final notBefore = _retryAfterUntil;
    final now = _now();
    if (notBefore != null && now.isBefore(notBefore)) {
      final remaining = notBefore.difference(now);
      // 服务端冷却是硬边界，轮询、本地操作和前台恢复都不能提前绕过。
      if (!(_retry?.isActive ?? false)) {
        _retry = Timer(remaining, () {
          unawaited(requestSync(reason: 'retry_after'));
        });
      }
      _log(
        '服务端冷却中，推迟同步 event=sync_deferred reason=$reason remainingMs=${remaining.inMilliseconds}',
      );
      _publish(
        SyncStatus(
          SyncPhase.offline,
          error: _retryAfterFailure,
          retryAfter: remaining,
        ),
      );
      return _running ?? Future.value();
    }
    _retryAfterUntil = null;
    _retryAfterFailure = null;
    _retryAfterUserId = null;
    _retry?.cancel();
    _retry = null;
    _requested = true;
    if (uploadDeferred) _uploadDeferred = true;
    _reasons.add(reason);
    return _running ??= _drain().whenComplete(() => _running = null);
  }

  Future<void> _drain() async {
    final scope = _scope!;
    final generation = _generation;
    bool isCurrent() =>
        !_disposed && _generation == generation && _scope == scope;
    final cancel = _cancel!;
    while (_requested && isCurrent()) {
      _requested = false;
      final reasons = _reasons.join(',');
      _reasons.clear();
      final uploadDeferred = _uploadDeferred;
      _uploadDeferred = false;
      final stopwatch = Stopwatch()..start();
      _publish(const SyncStatus(SyncPhase.syncing));
      _log('同步循环开始 event=cycle_start generation=$generation reasons=$reasons');
      try {
        await _synchronize(
          scope,
          cancel,
          isCurrent,
          uploadDeferred: uploadDeferred,
        );
        if (!isCurrent()) return;
        await _repository.inSession(
          isCurrent,
          () => _repository.markSuccessful(scope),
        );
        if (!isCurrent()) return;
        _failures = 0;
        _canSkipUnchangedPull = _synchronizeLocal;
        _completedCycles++;
        _publish(const SyncStatus(SyncPhase.idle));
        _log(
          '同步循环完成 event=cycle_done generation=$generation cycle=$_completedCycles durationMs=${stopwatch.elapsedMilliseconds}',
        );
      } catch (error) {
        // 编排边界统一暴露失败；持久化和协议层保留原始异常，不伪装成功。
        if (!isCurrent()) return;
        _canSkipUnchangedPull = false;
        _requested = false;
        final statusCode = switch (error) {
          SyncApiException(:final statusCode) => statusCode,
          DioException(:final response) => response?.statusCode,
          _ => null,
        };
        final authentication = statusCode == 401;
        final retryable =
            error is DioException &&
                {
                  DioExceptionType.connectionTimeout,
                  DioExceptionType.sendTimeout,
                  DioExceptionType.receiveTimeout,
                  DioExceptionType.connectionError,
                  DioExceptionType.unknown,
                }.contains(error.type) ||
            statusCode == 429 ||
            (statusCode != null && statusCode >= 500);
        Duration? delay;
        if (retryable && !_paused) {
          const seconds = [1, 2, 4, 8, 16, 30];
          final base = seconds[min(_failures++, seconds.length - 1)];
          delay = error is SyncApiException && error.retryAfter != null
              ? error.retryAfter
              : Duration(
                  milliseconds: (base * 1000 * (1 + _jitter() * .2)).round(),
                );
          if (error is SyncApiException && error.retryAfter != null) {
            _retryAfterUntil = _now().add(delay!);
            _retryAfterUserId = scope.userId;
            _retryAfterFailure = error;
          }
          _retry = Timer(delay!, () {
            unawaited(requestSync(reason: 'retry'));
          });
        }
        final phase = authentication
            ? SyncPhase.authenticationRequired
            : retryable
            ? SyncPhase.offline
            : SyncPhase.error;
        _publish(SyncStatus(phase, error: error, retryAfter: delay));
        // detail 只输出代码中的固定说明，不含业务数据。
        final detail = switch (error) {
          SyncIdentityException(:final message) => message,
          FormatException(:final message) => message,
          StateError(:final message) => message,
          _ => null,
        };
        _log(
          '同步循环暂停 event=cycle_failed generation=$generation phase=${phase.name} errorType=${error.runtimeType} code=${error is SyncApiException ? error.code : null} status=$statusCode retryMs=${delay?.inMilliseconds} detail=$detail',
        );
        return;
      }
    }
  }

  SyncEntityHandler _handler(String entityType) =>
      _handlers[entityType] ?? (throw const FormatException('未知同步实体，需要升级客户端'));

  Future<void> _project(
    SyncScope scope,
    List<SyncAuthoritativeRecord> baseline,
    List<SyncJournalEntry> pending, {
    required bool complete,
  }) async {
    final prepare = prepareEntities;
    final deferred = prepare == null
        ? const <String>{}
        : await prepare(scope, complete);
    if (prepare != null && complete) {
      pending = await _repository.pendingMutations(scope);
    }
    final records = <(String, String), SyncAuthoritativeRecord>{
      for (final record in baseline)
        (record.entityType, record.naturalKey): record,
    };
    for (final record in baseline) {
      _handler(record.entityType);
    }
    for (final entry in pending) {
      if (entry.result is SyncMutationConflict ||
          entry.result is SyncMutationRejected) {
        continue;
      }
      final mutation = entry.mutation;
      final key = (mutation.entityType, mutation.naturalKey);
      records[key] = _handler(mutation.entityType)
          .replay(records[key], mutation);
    }
    for (final handler in _handlers.values) {
      if (!_declaredEntityTypes.contains(handler.entityType) ||
          deferred.contains(handler.entityType)) {
        continue;
      }
      final handlerRecords = records.values
          .where((record) => record.entityType == handler.entityType)
          .toList(growable: false);
      final replayed = pending
          .where(
            (entry) =>
                entry.mutation.entityType == handler.entityType &&
                entry.result is! SyncMutationConflict &&
                entry.result is! SyncMutationRejected,
          )
          .length;
      try {
        await handler.project(scope, handlerRecords);
        _log(
          '本地投影完成 event=projection_applied entityType=${handler.entityType} '
          'records=${handlerRecords.length} pendingReplayed=$replayed complete=$complete',
        );
      } on FormatException catch (error) {
        final unsentCount = pending
            .where((entry) => entry.firstSentAt == null)
            .length;
        _log(
          '同步投影失败 event=projection_failed phase=post_pull '
          'entityType=${handler.entityType} records=${handlerRecords.length} '
          'pending=${pending.length} unsent=$unsentCount pushForCycle=not_reached '
          'errorType=${error.runtimeType} detail=${error.message}',
        );
        rethrow;
      }
    }
  }

  Future<void> _synchronize(
    SyncScope scope,
    CancelToken cancel,
    bool Function() isCurrent, {
    required bool uploadDeferred,
  }) async {
    var client = await _repository.requireClient(scope);
    if (!isCurrent()) return;
    try {
      if (!client.bootstrapCompleted) {
        await _bootstrap(scope, cancel, isCurrent);
      } else {
        final added = await _addedEntityTypes(scope);
        if (added.isNotEmpty) {
          await _bootstrapAddedEntities(scope, cancel, isCurrent, added);
        }
        await _pull(
          scope,
          cancel,
          isCurrent,
          allowSkip: _canSkipUnchangedPull && added.isEmpty,
        );
      }
    } on SyncApiException catch (error) {
      if (error.code != 'SYNC_CURSOR_EXPIRED') rethrow;
      if (!isCurrent()) return;
      _log('同步 Cursor 已过期，重新 Bootstrap event=cursor_expired');
      await _bootstrap(scope, cancel, isCurrent);
    }
    if (!_synchronizeLocal || !isCurrent()) return;
    // 本轮只推送开始推送前已入队的操作，之后入队的留给下一次触发：用户操作会立即
    // 请求同步，学习过程中的高频写入不会让一轮接一轮地推送下去。
    // Pull 投影期间的补录会入队，因此在 Pull 之后读取上限。
    client = await _repository.requireClient(scope);
    final pushLimit = client.lastIssuedMutationId;
    if (!isCurrent()) return;
    if (!uploadDeferred) {
      final candidates = (await _repository.pendingMutations(scope)).where(
        (entry) =>
            entry.mutation.mutationId > client.committedMutationId &&
            entry.mutation.mutationId <= pushLimit,
      );
      if (!isCurrent()) return;
      if (candidates.isNotEmpty &&
          candidates.every(
            (entry) => _deferredEntityTypes.contains(entry.mutation.entityType),
          )) {
        _log(
          '待传只有延后上传的实体，本轮不推送 event=push_deferred reason=deferred_entities '
          'count=${candidates.length}',
        );
        return;
      }
    }
    while (isCurrent()) {
      client = await _repository.requireClient(scope);
      final pending = await _repository.pendingMutations(scope);
      if (!isCurrent()) return;
      final unsent = pending
          .where(
            (entry) => entry.mutation.mutationId > client.committedMutationId,
          )
          .toList();
      if (unsent.isEmpty) {
        if (client.lastIssuedMutationId != client.committedMutationId) {
          throw const SyncIdentityException('Mutation 日志缺失');
        }
        return;
      }
      if (unsent.first.mutation.mutationId != client.committedMutationId + 1) {
        throw const SyncIdentityException('Mutation 编号存在缺口');
      }
      if (unsent.first.mutation.mutationId > pushLimit) {
        _log(
          '本轮推送开始后入队的操作留到下一轮 event=push_deferred reason=after_limit '
          'next=${unsent.first.mutation.mutationId} limit=$pushLimit',
        );
        return;
      }
      final batch = _nextPushBatch(unsent, pushLimit);
      final mutations = <SyncMutation>[];
      for (final entry in batch) {
        int? baseVersion;
        if (entry.firstSentAt == null && entry.predecessorMutationId != null) {
          final predecessor = await _repository.journalEntry(
            scope,
            entry.predecessorMutationId!,
          );
          final result = predecessor?.result;
          if (result is SyncMutationAccepted) {
            baseVersion = result.serverVersion;
          }
          // 响应丢失的结果由 Pull 中的来源编号恢复；仍未知时保留原版本约束，接受 conflict。
        }
        if (!isCurrent()) return;
        mutations.add(
          await _repository.inSession(
            isCurrent,
            () => _repository.prepareToSend(
              scope,
              entry.mutation.mutationId,
              baseVersion: baseVersion,
            ),
          ),
        );
        if (!isCurrent()) return;
      }
      _log(
        '批量推送 event=push_batch first=${mutations.first.mutationId} '
        'count=${mutations.length} '
        'resend=${batch.where((entry) => entry.firstSentAt != null).length}',
      );
      for (var index = 0; index < mutations.length; index++) {
        final mutation = mutations[index];
        _log(
          '发送待传操作 event=push_sent mutationId=${mutation.mutationId} action=${mutation.action} baseVersion=${mutation.baseVersion} resend=${batch[index].firstSentAt != null}',
        );
      }
      final SyncPushResponse response;
      final pushTimer = Stopwatch()..start();
      var received = false;
      try {
        response = await _remote.push(
          clientId: scope.clientId,
          mutations: mutations,
          cancelToken: cancel,
        );
        received = true;
      } on SyncApiException catch (error) {
        if (error.code != 'MUTATION_GAP') rethrow;
        throw const SyncIdentityException('服务端期望的 Mutation 编号与本机不连续');
      } finally {
        _log(
          '推送请求结束 event=push_request first=${mutations.first.mutationId} '
          'count=${mutations.length} received=$received durationMs=${pushTimer.elapsedMilliseconds}',
        );
      }
      if (!isCurrent()) return;
      if (response.results.length != mutations.length ||
          [
            for (var index = 0; index < mutations.length; index++)
              response.results[index].mutationId == mutations[index].mutationId,
          ].contains(false)) {
        throw const FormatException('Push 处理结果与操作不匹配');
      }
      for (var index = 0; index < mutations.length; index++) {
        final mutation = mutations[index];
        final result = response.results[index];
        _log(
          'Push 处理结果 event=push_result mutationId=${result.mutationId} '
          'entityType=${mutation.entityType} action=${mutation.action} '
          'baseVersion=${mutation.baseVersion} status=${result.status} '
          'committed=${response.committedMutationId}${switch (result) {
            SyncMutationAccepted(:final serverVersion) => ' serverVersion=$serverVersion',
            SyncMutationConflict(:final currentState, :final currentServerVersion) => ' currentState=$currentState currentServerVersion=$currentServerVersion',
            SyncMutationRejected(:final code) => ' code=$code',
            _ => '',
          }}',
        );
      }
      await _repository.inSession(isCurrent, () async {
        await _repository.savePushResponse(scope, response);
        // 与保存结果同一事务处理失败，后续投影不会误删本机资料。
        for (final mutation in mutations) {
          final saved = await _repository.journalEntry(
            scope,
            mutation.mutationId,
          );
          if (saved != null && saved.isFailed) {
            await _onIntentFailed(scope, saved);
          }
        }
      });
      if (!isCurrent()) return;
      try {
        await _pull(scope, cancel, isCurrent);
      } on SyncApiException catch (error) {
        if (error.code != 'SYNC_CURSOR_EXPIRED') rethrow;
        if (!isCurrent()) return;
        _log('同步 Cursor 已过期，重新 Bootstrap event=cursor_expired');
        await _bootstrap(scope, cancel, isCurrent);
      }
    }
  }

  /// 从队首取连续的待传操作组成一批。前驱在本批中且尚未发送过的后继操作停在批外：
  /// 前驱结果返回后才能确定其基础版本（见首发冻结信封），留到下一批发送。
  List<SyncJournalEntry> _nextPushBatch(
    List<SyncJournalEntry> unsent,
    int pushLimit,
  ) {
    final batch = <SyncJournalEntry>[];
    final batchIds = <int>{};
    for (final entry in unsent) {
      final mutationId = entry.mutation.mutationId;
      if (batch.length == _maxPushBatch || mutationId > pushLimit) break;
      if (batch.isNotEmpty &&
          mutationId != batch.last.mutation.mutationId + 1) {
        throw const SyncIdentityException('Mutation 编号存在缺口');
      }
      if (entry.firstSentAt == null &&
          batchIds.contains(entry.predecessorMutationId)) {
        break;
      }
      batch.add(entry);
      batchIds.add(mutationId);
    }
    return batch;
  }

  /// 计划尚未纳入的已开启实体：升级新增，或用户重新开启的类别。共享 Cursor 早已越过
  /// 这些实体的历史变化，增量 Pull 拿不到其它设备的存量记录，需要单独拉取完整快照。
  Future<Set<String>> _addedEntityTypes(SyncScope scope) async {
    final prepare = prepareEntities;
    if (!_synchronizeLocal || prepare == null) return const {};
    final added = await prepare(scope, false);
    if (!_declaredEntityTypes.containsAll(added)) {
      throw StateError('待补录的实体未声明拉取');
    }
    return added;
  }

  /// 响应丢失时按基线判断本机意图是否生效。未声明的实体（关闭的类别）不随 Pull 更新，
  /// 基线停留在关闭时，无法据此断定意图未生效，按结果未知处理，不触发失败处理。
  bool _matchesIntent(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  ) =>
      !_declaredEntityTypes.contains(mutation.entityType) ||
      _handler(mutation.entityType).matchesIntent(baseline, mutation);

  /// 本机操作确定未生效：失败不向用户展示，只记入诊断日志；本机资料由 Handler 处理。
  /// 日志不含实体 Natural Key（合集 UUID），便于在不泄露合集的前提下定位原因。
  Future<void> _onIntentFailed(SyncScope scope, SyncJournalEntry entry) async {
    _log(
      '同步操作未生效 event=mutation_failed mutationId=${entry.mutation.mutationId} entityType=${entry.mutation.entityType} cause=${_failureCause(entry)}',
    );
    await _handler(entry.mutation.entityType).onLocalIntentFailed(scope, entry);
  }

  String _failureCause(SyncJournalEntry entry) => switch (entry.result) {
    SyncMutationRejected(:final code) => 'rejected code=$code',
    SyncMutationConflict() => 'conflict',
    _ => 'intentNotPresent',
  };

  /// 本机操作产生的变更，用于恢复响应丢失操作的结果。
  List<SyncOriginChange> _appliedMutations(Iterable<SyncChange> changes) => [
    for (final change in changes)
      if (change.originMutationId case final mutationId?)
        (
          mutationId: mutationId,
          record: _handler(change.record.entityType).decode(change.record),
        ),
  ];

  Future<List<SyncAuthoritativeRecord>> _resultRecords(SyncScope scope) async =>
      [
        for (final entry in await _repository.pendingMutations(scope))
          if (_handler(entry.mutation.entityType).recordFromResult(entry)
              case final record?)
            record,
      ];

  Future<void> _pull(
    SyncScope scope,
    CancelToken cancel,
    bool Function() isCurrent, {
    bool allowSkip = false,
  }) async {
    var cursor = (await _repository.requireClient(scope)).pullCursor;
    while (isCurrent()) {
      final page = await _remote.pull(
        clientId: scope.clientId,
        cursor: cursor,
        entityTypes: _declaredEntityTypes,
        cancelToken: cancel,
      );
      if (!isCurrent()) return;
      _validatePage(page, cursor);
      final recovered = await _resultRecords(scope);
      if (!isCurrent()) return;
      final applied = _appliedMutations(page.changes);
      final records = page.changes
          .map(
            (change) =>
                _handler(change.record.entityType).decode(change.record),
          )
          .toList();
      final changeSummary = [
        for (var index = 0; index < page.changes.length; index++)
          '${page.changes[index].seq}:${records[index].entityType}:'
              '${page.changes[index].record.operation.name}:'
              'v${records[index].serverVersion}:'
              'origin=${page.changes[index].originMutationId ?? "remote"}',
      ].join(',');
      if (changeSummary.isNotEmpty) {
        _log('Pull 变更明细 event=pull_changes $changeSummary');
      }
      await _repository.applyRemotePage(
        scope: scope,
        records: records,
        recoveredRecords: recovered,
        skipIfUnchanged: allowSkip && !page.hasMore,
        cursor: page.nextCursor,
        serverLastMutationId: page.serverLastMutationId,
        acknowledgedMutationId: page.acknowledgedMutationId,
        replacedEntityTypes: null,
        appliedMutations: applied,
        matchesIntent: _matchesIntent,
        onIntentFailed: (entry) => _onIntentFailed(scope, entry),
        isCurrent: isCurrent,
        project: _synchronizeLocal
            ? (records, pending) =>
                  _project(scope, records, pending, complete: !page.hasMore)
            : null,
      );
      _log(
        'Pull 原子提交 event=pull_page from=$cursor cursor=${page.nextCursor} count=${records.length} own=${applied.length} serverLast=${page.serverLastMutationId} acknowledged=${page.acknowledgedMutationId} hasMore=${page.hasMore}',
      );
      // 分页末尾即使为空也要完成前面页面延后的投影。
      allowSkip = false;
      cursor = page.nextCursor;
      if (!page.hasMore) return;
    }
  }

  void _validatePage(SyncPullResponse page, int cursor) {
    if (page.nextCursor < cursor ||
        page.changes.any((change) => change.seq <= cursor)) {
      throw const FormatException('Pull Cursor 无效');
    }
  }

  /// 拉取 [entityTypes] 的完整快照，按版本合并进 [records]；返回快照的基准 Cursor，
  /// 会话失效时返回 null。
  Future<int?> _fetchSnapshot(
    Set<String> entityTypes,
    Map<(String, String), SyncAuthoritativeRecord> records,
    CancelToken cancel,
    bool Function() isCurrent,
  ) async {
    String? token;
    int? baseCursor;
    final seenTokens = <String>{};
    do {
      if (!isCurrent()) return null;
      final page = await _remote.bootstrap(
        pageToken: token,
        entityTypes: entityTypes,
        cancelToken: cancel,
      );
      if (!isCurrent()) return null;
      baseCursor ??= page.baseCursor;
      if (baseCursor != page.baseCursor) {
        throw const FormatException('Bootstrap 基准 Cursor 不一致');
      }
      for (final item in page.items) {
        _keepNewer(records, _handler(item.entityType).decode(item));
      }
      token = page.nextPageToken;
      if (token != null && !seenTokens.add(token)) {
        throw const FormatException('Bootstrap 分页 Token 重复');
      }
    } while (token != null);
    return baseCursor;
  }

  void _keepNewer(
    Map<(String, String), SyncAuthoritativeRecord> records,
    SyncAuthoritativeRecord record,
  ) {
    final key = (record.entityType, record.naturalKey);
    if ((records[key]?.serverVersion ?? -1) < record.serverVersion) {
      records[key] = record;
    }
  }

  /// 首次同步或 Cursor 过期：为全部声明实体重建基线并移动共享 Cursor。
  Future<void> _bootstrap(
    SyncScope scope,
    CancelToken cancel,
    bool Function() isCurrent,
  ) async {
    final recovered = await _resultRecords(scope);
    final records = <(String, String), SyncAuthoritativeRecord>{};
    final baseCursor = await _fetchSnapshot(
      _declaredEntityTypes,
      records,
      cancel,
      isCurrent,
    );
    if (baseCursor == null) return;
    var cursor = baseCursor;
    final applied = <SyncOriginChange>[];
    SyncPullResponse page;
    do {
      if (!isCurrent()) return;
      page = await _remote.pull(
        clientId: scope.clientId,
        cursor: cursor,
        entityTypes: _declaredEntityTypes,
        cancelToken: cancel,
      );
      if (!isCurrent()) return;
      _validatePage(page, cursor);
      applied.addAll(_appliedMutations(page.changes));
      for (final change in page.changes) {
        _keepNewer(
          records,
          _handler(change.record.entityType).decode(change.record),
        );
      }
      cursor = page.nextCursor;
    } while (page.hasMore);
    // 推算的记录最后合并：同版本时以服务端返回的内容为准。
    for (final record in recovered) {
      _keepNewer(records, record);
    }
    await _repository.applyRemotePage(
      scope: scope,
      records: records.values.toList(),
      cursor: cursor,
      serverLastMutationId: page.serverLastMutationId,
      acknowledgedMutationId: page.acknowledgedMutationId,
      replacedEntityTypes: _declaredEntityTypes,
      appliedMutations: applied,
      matchesIntent: _matchesIntent,
      onIntentFailed: (entry) => _onIntentFailed(scope, entry),
      isCurrent: isCurrent,
      project: _synchronizeLocal
          ? (records, pending) =>
                _project(scope, records, pending, complete: true)
          : null,
    );
    _log(
      'Bootstrap 整体提交 event=bootstrap_done baseCursor=$baseCursor cursor=$cursor records=${records.length} own=${applied.length} acknowledged=${page.acknowledgedMutationId} synchronizeLocal=$_synchronizeLocal',
    );
  }

  /// 只为新开启的实体拉取完整快照并替换其基线，其它实体的基线和共享 Cursor 不变，
  /// 也不重新下载。随后的增量 Pull 从原 Cursor 继续：快照之前的旧变化版本不高于快照，
  /// 被版本守卫忽略；快照之后的变化照常应用。补录规划在本次提交的投影中完成。
  Future<void> _bootstrapAddedEntities(
    SyncScope scope,
    CancelToken cancel,
    bool Function() isCurrent,
    Set<String> entityTypes,
  ) async {
    _log('新增同步实体需要完整拉取 event=entity_bootstrap count=${entityTypes.length}');
    final recovered = await _resultRecords(scope);
    final records = <(String, String), SyncAuthoritativeRecord>{};
    final baseCursor = await _fetchSnapshot(
      entityTypes,
      records,
      cancel,
      isCurrent,
    );
    if (baseCursor == null) return;
    // 推算的记录最后合并：同版本时以服务端返回的内容为准。
    for (final record in recovered) {
      if (entityTypes.contains(record.entityType)) _keepNewer(records, record);
    }
    final cursor = (await _repository.requireClient(scope)).pullCursor;
    await _repository.applyRemotePage(
      scope: scope,
      records: records.values.toList(),
      cursor: cursor,
      serverLastMutationId: null,
      acknowledgedMutationId: null,
      replacedEntityTypes: entityTypes,
      appliedMutations: const [],
      matchesIntent: _matchesIntent,
      onIntentFailed: (entry) => _onIntentFailed(scope, entry),
      isCurrent: isCurrent,
      project: (records, pending) =>
          _project(scope, records, pending, complete: true),
    );
    _log(
      '新增实体快照已提交 event=entity_bootstrap_done baseCursor=$baseCursor cursor=$cursor records=${records.length}',
    );
  }

  void _publish(SyncStatus status) {
    _status = status;
    if (!_statuses.isClosed) _statuses.add(status);
  }

  Future<void> dispose() async {
    stop();
    _disposed = true;
    await _running;
    await _statuses.close();
  }
}
