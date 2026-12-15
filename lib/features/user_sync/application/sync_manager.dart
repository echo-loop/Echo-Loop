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
    this.prepareEntities,
    double Function()? jitter,
    DateTime Function()? now,
    void Function(String)? log,
  }) : _now = now ?? DateTime.now,
       _jitter = jitter ?? Random().nextDouble,
       _log = log ?? ((message) => AppLogger.log('UserSync', message)) {
    for (final handler in handlers) {
      if (_handlers.containsKey(handler.entityType)) {
        throw ArgumentError('同步实体 Handler 重复');
      }
      _handlers[handler.entityType] = handler;
    }
    _declaredEntityTypes = Set.unmodifiable(_handlers.keys);
  }

  /// 向服务端声明的实体类型（契约 §2.4），由已注册的 Handler 派生：
  /// 只声明能解析的类型，服务端不会下发本机无法处理的实体。
  late final Set<String> _declaredEntityTypes;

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

  /// 合并到下一次循环的触发原因，只用于诊断日志。
  final Set<String> _reasons = {};
  bool _synchronizeLocal = false;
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

  /// [reason] 只用于诊断日志，例如 poll、local_change、network、manual。
  Future<void> requestSync({String reason = 'manual'}) {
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
      final stopwatch = Stopwatch()..start();
      _publish(const SyncStatus(SyncPhase.syncing));
      _log('同步循环开始 event=cycle_start generation=$generation reasons=$reasons');
      try {
        await _synchronize(scope, cancel, isCurrent);
        if (!isCurrent()) return;
        await _repository.inSession(
          isCurrent,
          () => _repository.markSuccessful(scope),
        );
        if (!isCurrent()) return;
        _failures = 0;
        _completedCycles++;
        _publish(const SyncStatus(SyncPhase.idle));
        _log(
          '同步循环完成 event=cycle_done generation=$generation cycle=$_completedCycles durationMs=${stopwatch.elapsedMilliseconds}',
        );
      } catch (error) {
        // 编排边界统一暴露失败；持久化和协议层保留原始异常，不伪装成功。
        if (!isCurrent()) return;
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
      if (deferred.contains(handler.entityType)) continue;
      final handlerRecords = records.values
          .where((record) => record.entityType == handler.entityType)
          .toList(growable: false);
      try {
        await handler.project(scope, handlerRecords);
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
    bool Function() isCurrent,
  ) async {
    var client = await _repository.requireClient(scope);
    if (!isCurrent()) return;
    try {
      if (!client.bootstrapCompleted ||
          await _needsEntityBootstrap(scope, isCurrent)) {
        await _bootstrap(scope, cancel, isCurrent);
      } else {
        await _pull(scope, cancel, isCurrent);
      }
    } on SyncApiException catch (error) {
      if (error.code != 'SYNC_CURSOR_EXPIRED') rethrow;
      if (!isCurrent()) return;
      _log('同步 Cursor 已过期，重新 Bootstrap event=cursor_expired');
      await _bootstrap(scope, cancel, isCurrent);
    }
    if (!_synchronizeLocal || !isCurrent()) return;
    while (isCurrent()) {
      client = await _repository.requireClient(scope);
      final pending = await _repository.pendingMutations(scope);
      if (!isCurrent()) return;
      final unsent = pending.where(
        (entry) => entry.mutation.mutationId > client.committedMutationId,
      );
      if (unsent.isEmpty) {
        if (client.lastIssuedMutationId != client.committedMutationId) {
          throw const SyncIdentityException('Mutation 日志缺失');
        }
        return;
      }
      final entry = unsent.first;
      if (entry.mutation.mutationId != client.committedMutationId + 1) {
        throw const SyncIdentityException('Mutation 编号存在缺口');
      }
      int? baseVersion;
      if (entry.firstSentAt == null && entry.predecessorMutationId != null) {
        final predecessor = await _repository.journalEntry(
          scope,
          entry.predecessorMutationId!,
        );
        final result = predecessor?.result;
        if (result is SyncMutationAccepted) baseVersion = result.serverVersion;
        // 响应丢失的结果由 Pull 中的来源编号恢复；仍未知时保留原版本约束，接受 conflict。
      }
      if (!isCurrent()) return;
      final mutation = await _repository.inSession(
        isCurrent,
        () => _repository.prepareToSend(
          scope,
          entry.mutation.mutationId,
          baseVersion: baseVersion,
        ),
      );
      if (!isCurrent()) return;
      _log(
        '发送待传操作 event=push_sent mutationId=${mutation.mutationId} action=${mutation.action} baseVersion=${mutation.baseVersion} resend=${entry.firstSentAt != null}',
      );
      final SyncPushResponse response;
      try {
        response = await _remote.push(
          clientId: scope.clientId,
          mutations: [mutation],
          cancelToken: cancel,
        );
      } on SyncApiException catch (error) {
        if (error.code != 'MUTATION_GAP') rethrow;
        throw const SyncIdentityException('服务端期望的 Mutation 编号与本机不连续');
      }
      if (!isCurrent()) return;
      if (response.results.length != 1 ||
          response.results.single.mutationId != mutation.mutationId) {
        throw const FormatException('Push 处理结果与操作不匹配');
      }
      final result = response.results.single;
      _log(
        'Push 处理结果 event=push_result mutationId=${result.mutationId} status=${result.status} committed=${response.committedMutationId}${switch (result) {
          SyncMutationRejected(:final code) => ' code=$code',
          SyncMutationConflict(:final currentState) => ' currentState=$currentState',
          _ => '',
        }}',
      );
      await _repository.inSession(isCurrent, () async {
        await _repository.savePushResponse(scope, response);
        // 与保存结果同一事务处理失败，后续投影不会误删本机资料。
        final saved = await _repository.journalEntry(
          scope,
          mutation.mutationId,
        );
        if (saved != null && saved.isFailed) {
          await _onIntentFailed(scope, saved);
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

  /// 升级后新增的实体从未随旧 Cursor 下发，增量 Pull 拿不到其它设备的存量记录；
  /// 计划尚未纳入这些实体时改为完整 Bootstrap，在最后一页事务内补录并更新计划。
  Future<bool> _needsEntityBootstrap(
    SyncScope scope,
    bool Function() isCurrent,
  ) async {
    final prepare = prepareEntities;
    if (!_synchronizeLocal || prepare == null) return false;
    final missing = await prepare(scope, false);
    if (missing.isEmpty || !isCurrent()) return false;
    _log('新增同步实体需要完整拉取 event=entity_bootstrap count=${missing.length}');
    return true;
  }

  bool _matchesIntent(
    SyncAuthoritativeRecord? baseline,
    SyncMutation mutation,
  ) => _handler(mutation.entityType).matchesIntent(baseline, mutation);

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
  Map<int, SyncAuthoritativeRecord> _appliedMutations(
    Iterable<SyncChange> changes,
  ) => {
    for (final change in changes)
      if (change.originMutationId case final mutationId?)
        mutationId: _handler(change.record.entityType).decode(change.record),
  };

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
    bool Function() isCurrent,
  ) async {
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
      await _repository.applyRemotePage(
        scope: scope,
        records: [...recovered, ...records],
        cursor: page.nextCursor,
        serverLastMutationId: page.serverLastMutationId,
        acknowledgedMutationId: page.acknowledgedMutationId,
        replaceBaseline: false,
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

  Future<void> _bootstrap(
    SyncScope scope,
    CancelToken cancel,
    bool Function() isCurrent,
  ) async {
    final records = <(String, String), SyncAuthoritativeRecord>{
      for (final record in await _resultRecords(scope))
        (record.entityType, record.naturalKey): record,
    };
    String? token;
    int? baseCursor;
    final seenTokens = <String>{};
    do {
      if (!isCurrent()) return;
      final page = await _remote.bootstrap(
        pageToken: token,
        entityTypes: _declaredEntityTypes,
        cancelToken: cancel,
      );
      if (!isCurrent()) return;
      baseCursor ??= page.baseCursor;
      if (baseCursor != page.baseCursor) {
        throw const FormatException('Bootstrap 基准 Cursor 不一致');
      }
      for (final item in page.items) {
        final record = _handler(item.entityType).decode(item);
        final key = (record.entityType, record.naturalKey);
        if ((records[key]?.serverVersion ?? -1) < record.serverVersion) {
          records[key] = record;
        }
      }
      token = page.nextPageToken;
      if (token != null && !seenTokens.add(token)) {
        throw const FormatException('Bootstrap 分页 Token 重复');
      }
    } while (token != null);
    var cursor = baseCursor;
    final applied = <int, SyncAuthoritativeRecord>{};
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
        final record = _handler(change.record.entityType).decode(change.record);
        final key = (record.entityType, record.naturalKey);
        if ((records[key]?.serverVersion ?? -1) < record.serverVersion) {
          records[key] = record;
        }
      }
      cursor = page.nextCursor;
    } while (page.hasMore);
    await _repository.applyRemotePage(
      scope: scope,
      records: records.values.toList(),
      cursor: cursor,
      serverLastMutationId: page.serverLastMutationId,
      acknowledgedMutationId: page.acknowledgedMutationId,
      replaceBaseline: true,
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
