import 'dart:async';

import '../../../services/app_logger.dart';
import '../../community_collections/data/community_collection_repository.dart';
import '../../community_collections/models/community_collection_models.dart';
import '../data/sync_api_client.dart';
import '../data/sync_repository.dart';
import '../domain/collection_subscription_sync_handler.dart';
import '../domain/initial_sync_plan.dart';
import '../domain/sync_local_state.dart';
import '../domain/sync_protocol.dart';
import 'sync_manager.dart';

/// 本机订阅操作未生效的原因，决定界面提示文案。
enum UserSyncFailureReason {
  /// 合集已下架或不存在；订阅保留在本机，但无法同步到其它设备。
  unavailable,

  /// 其它设备先修改了该订阅，本机操作未生效。
  conflict,

  /// 服务端未应用本机操作（被拒绝或处理结果丢失）。
  notApplied,
}

/// 一个合集最近一次同步未生效的操作。
class UserSyncFailure {
  const UserSyncFailure({
    required this.collectionId,
    required this.collectionName,
    required this.reason,
  });

  final String collectionId;

  /// 本机合集名称；合集已不在本机时为 null。
  final String? collectionName;
  final UserSyncFailureReason reason;

  @override
  bool operator ==(Object other) =>
      other is UserSyncFailure &&
      other.collectionId == collectionId &&
      other.collectionName == collectionName &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(collectionId, collectionName, reason);
}

class UserSyncState {
  const UserSyncState({
    this.userId,
    this.phase = SyncPhase.stopped,
    this.awaitingChoice = false,
    this.hasCloudHistory = false,
    this.isInitializing = false,
    this.localCount = 0,
    this.cloudCount = 0,
    this.pendingCount = 0,
    this.failures = const [],
    this.lastSuccess,
    this.error,
  });
  final String? userId;
  final SyncPhase phase;
  final bool awaitingChoice;
  final bool hasCloudHistory;
  final bool isInitializing;
  final int localCount;
  final int cloudCount;
  final int pendingCount;
  final List<UserSyncFailure> failures;
  final DateTime? lastSuccess;
  final Object? error;

  int get failureCount => failures.length;

  @override
  bool operator ==(Object other) =>
      other is UserSyncState &&
      other.userId == userId &&
      other.phase == phase &&
      other.awaitingChoice == awaitingChoice &&
      other.hasCloudHistory == hasCloudHistory &&
      other.isInitializing == isInitializing &&
      other.localCount == localCount &&
      other.cloudCount == cloudCount &&
      other.pendingCount == pendingCount &&
      other.lastSuccess == lastSuccess &&
      identical(other.error, error) &&
      _sameFailures(other.failures, failures);

  @override
  int get hashCode => Object.hash(
    userId,
    phase,
    awaitingChoice,
    hasCloudHistory,
    isInitializing,
    localCount,
    cloudCount,
    pendingCount,
    lastSuccess,
    error,
    Object.hashAll(failures),
  );

  static bool _sameFailures(List<UserSyncFailure> a, List<UserSyncFailure> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}

/// 恢复备份后的数据库不能沿用其中的同步身份：同一 Client ID 可能仍在其它设备使用，
/// 备份中的待传操作也可能早已被处理或被后续操作取代。清空同步状态并释放社区合集
/// 归属，下次登录重新 Bootstrap 并由用户在首次选择中决定本机资料与云端如何合并。
Future<void> resetUserSyncForRestoredDatabase({
  required SyncRepository repository,
  required CommunityCollectionRepository collections,
}) => repository.inSession(() => true, () async {
  await repository.deleteSyncState();
  await collections.releaseSyncOwnership();
});

/// 登录生命周期与首次同步编排；UI 和 Repository 不承担此流程。
class UserSyncService {
  UserSyncService({
    required this._repository,
    required this._collections,
    required this._createRemote,
    required this._currentUserId,
    required this._refreshLocal,
    required this._refreshContent,
    this._enabled = true,
  });

  final SyncRepository _repository;
  final CommunityCollectionRepository _collections;
  final SyncRemoteDataSource Function(String) _createRemote;
  final String? Function() _currentUserId;
  final Future<void> Function() _refreshLocal;
  final Future<void> Function() _refreshContent;
  final StreamController<UserSyncState> _states = StreamController.broadcast();
  UserSyncState _state = const UserSyncState();
  UserSyncState get state => _state;
  String? get activeUserId => _userId;
  Stream<UserSyncState> get states => _states.stream;
  SyncManager? _manager;
  SyncRemoteDataSource? _remote;
  StreamSubscription<SyncStatus>? _subscription;
  SyncScope? _scope;
  String? _userId;
  int _generation = 0;
  bool _foreground = true;
  bool _enabled;
  bool _disposed = false;
  bool _loggingOut = false;
  Timer? _poll;
  Future<void>? _settling;
  bool _settleRequested = false;

  /// 已整理过的同步循环；状态通知和 requestSync 会对同一循环各触发一次整理。
  int? _settledCycle;

  /// 本地业务数据在上次整理后是否变化；只有变化时才刷新界面与内容。
  bool _localChanged = false;

  /// 本次运行已自动重置过同步身份的账号，避免异常反复触发重置和首次选择。
  final Set<String> _identityResets = {};
  bool _resettingIdentity = false;

  bool get _shouldRun => _foreground && _enabled;

  void _log(String message) => AppLogger.log('UserSyncSession', message);

  bool _isCurrent(int generation, String userId) =>
      !_disposed &&
      generation == _generation &&
      _userId == userId &&
      _currentUserId() == userId;

  void _publish(UserSyncState state) {
    if (state == _state) return;
    _state = state;
    if (!_states.isClosed) _states.add(state);
  }

  Future<void> onSessionChanged(String? userId) async {
    if (_disposed || _loggingOut) return;
    if (userId == _userId &&
        _manager != null &&
        _manager!.status.phase != SyncPhase.authenticationRequired) {
      return;
    }
    await _restartSession(userId);
  }

  Future<void> _restartSession(String? userId) async {
    final generation = ++_generation;
    _userId = userId;
    _poll?.cancel();
    _poll = null;
    final old = _manager;
    final remote = _remote;
    final subscription = _subscription;
    _manager = null;
    _remote = null;
    _scope = null;
    _subscription = null;
    _settledCycle = null;
    old?.stop();
    _publish(const UserSyncState());
    await subscription?.cancel();
    await old?.dispose();
    await _settling;
    if (remote is SyncApiClient) remote.dispose();
    if (userId == null || !_isCurrent(generation, userId)) return;
    try {
      // 非主动失效不清数据；明确进入另一个账号时，先清理其它账号业务投影。
      for (final owner in await _collections.otherSyncOwners(userId)) {
        if (!_isCurrent(generation, userId)) return;
        await _collections.clearOwnedSubscriptions(
          owner,
          isCurrent: () => _isCurrent(generation, userId),
        );
      }
      if (!_isCurrent(generation, userId)) return;
      await _refreshLocal();
      final client = await _repository.getOrCreateClient(userId);
      if (!_isCurrent(generation, userId)) return;
      _scope = client.scope;
      _localChanged = true;
      _log(
        '同步会话建立 event=session_start generation=$generation firstSyncCompleted=${client.firstSyncCompleted} planned=${client.initialSyncPlanJson != null} enabled=$_enabled foreground=$_foreground',
      );
      final api = _createRemote(userId);
      _remote = api;
      final manager = SyncManager(
        repository: _repository,
        remote: api,
        handlers: [
          CollectionSubscriptionSyncHandler(
            writeSubscriptions: (scope, ids) async {
              if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
              final changed = await _collections.projectSubscriptions(
                scope.userId,
                ids,
              );
              if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
              if (changed) _localChanged = true;
            },
            detachSubscription: (scope, id, {required unavailable}) async {
              if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
              final changed = await _collections.detachSubscription(
                scope.userId,
                id,
                unavailable: unavailable,
              );
              if (changed) _localChanged = true;
            },
          ),
        ],
      );
      _manager = manager;
      _subscription = manager.statuses.listen((status) {
        if (!_isCurrent(generation, userId)) return;
        if (status.error is SyncIdentityException) {
          unawaited(_resetIdentity(generation, userId));
          return;
        }
        unawaited(_updateState(generation, userId));
        // 循环失败时已提交的分页同样需要刷新界面，因此在任何结束状态都整理一次。
        if (status.phase != SyncPhase.syncing &&
            status.phase != SyncPhase.stopped) {
          unawaited(_settle(generation, userId));
        }
      });
      if (_shouldRun) {
        _startPolling();
        await manager.start(
          client.scope,
          synchronizeLocal:
              client.firstSyncCompleted || client.initialSyncPlanJson != null,
        );
        if (_isCurrent(generation, userId) &&
            manager.status.phase == SyncPhase.idle) {
          await _settle(generation, userId);
        }
      }
    } catch (error, stackTrace) {
      _report(error, stackTrace, generation, userId);
    }
  }

  /// 本机同步身份与服务端不一致（例如系统级备份恢复后两台设备共用同一身份）：
  /// 丢弃该账号的同步记录，资料保留为仅本机，重新 Bootstrap 并让用户重新选择。
  Future<void> _resetIdentity(int generation, String userId) async {
    if (_resettingIdentity || !_isCurrent(generation, userId)) return;
    if (!_identityResets.add(userId)) {
      // 同一次运行再次发生说明不是身份复制问题，保留错误状态供排查，不循环重置。
      _log('同步身份再次异常，保留错误状态不再自动重置 event=identity_reset_skipped');
      unawaited(_updateState(generation, userId));
      return;
    }
    _resettingIdentity = true;
    try {
      _log('同步身份与服务端不一致，重置后重新首次同步 event=identity_reset');
      _poll?.cancel();
      _poll = null;
      await _manager?.stopAndWait();
      await _settling;
      await _repository.inSession(
        () => _isCurrent(generation, userId),
        () async {
          await _repository.deleteSyncState(userId: userId);
          await _collections.releaseSyncOwnership(userId: userId);
        },
      );
      if (!_isCurrent(generation, userId)) return;
      await _restartSession(userId);
    } catch (error, stackTrace) {
      _report(error, stackTrace, generation, userId);
    } finally {
      _resettingIdentity = false;
    }
  }

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(requestSync(reason: 'poll'));
    });
  }

  Future<void> setForeground(bool foreground) async {
    if (_foreground == foreground || _disposed) return;
    _foreground = foreground;
    _log('前后台变化 event=foreground_changed foreground=$foreground');
    await _applyRunState();
  }

  /// 远程配置开关；关闭时不请求同步、不提示首次选择，本地操作仍正常入队。
  Future<void> setEnabled(bool enabled) async {
    if (_enabled == enabled || _disposed) return;
    _enabled = enabled;
    _log('同步开关变化 event=sync_enabled_changed enabled=$enabled');
    await _applyRunState();
  }

  Future<void> _applyRunState() async {
    final userId = _userId;
    final generation = _generation;
    try {
      final manager = _manager;
      if (!_shouldRun) {
        _poll?.cancel();
        _poll = null;
        // 只暂停调度，不取消已发出的请求，避免服务端已处理的操作丢失响应。
        manager?.pause();
        return;
      }
      final scope = _scope;
      if (userId == null || scope == null || manager == null) return;
      _startPolling();
      if (manager.status.phase
          case SyncPhase.stopped || SyncPhase.authenticationRequired) {
        final client = await _repository.requireClient(scope);
        if (!_isCurrent(generation, userId) || !_shouldRun) return;
        await manager.start(
          scope,
          synchronizeLocal:
              client.firstSyncCompleted || client.initialSyncPlanJson != null,
        );
      } else {
        await manager.resume();
      }
    } catch (error, stackTrace) {
      if (userId != null) _report(error, stackTrace, generation, userId);
    }
  }

  /// [reason] 只用于诊断日志，记录本次同步的触发来源。
  Future<void> requestSync({String reason = 'manual'}) async {
    if (!_shouldRun || _disposed || _loggingOut) return;
    final manager = _manager;
    if (manager == null) {
      await onSessionChanged(_currentUserId());
      return;
    }
    await manager.requestSync(reason: reason);
    final userId = _userId;
    if (userId != null && manager.status.phase == SyncPhase.idle) {
      await _settle(_generation, userId);
    }
  }

  /// 用户确认知晓同步失败后清除提示。
  Future<void> dismissFailures() async {
    final userId = _requireUser();
    final generation = _generation;
    final scope = _scope;
    if (scope == null) return;
    await _repository.dismissFailures(scope);
    await _updateState(generation, userId);
  }

  Future<void> _updateState(int generation, String userId) async {
    final scope = _scope;
    try {
      if (scope == null || !_isCurrent(generation, userId)) return;
      final client = await _repository.requireClient(scope);
      final pending = await _repository.pendingMutations(scope);
      final records = await _repository.authoritativeRecords(scope);
      final locals = await _collections.subscriptions(
        userId,
        includeLegacy: true,
      );
      final failures = <UserSyncFailure>[];
      for (final entry in await _repository.failedMutations(scope)) {
        final collectionId = entry.mutation.naturalKey;
        failures.add(
          UserSyncFailure(
            collectionId: collectionId,
            collectionName: (await _collections.getByRemoteId(collectionId))
                ?.name,
            reason: _failureReason(entry),
          ),
        );
      }
      if (!_isCurrent(generation, userId) ||
          _scope?.clientId != scope.clientId) {
        return;
      }
      if (!UserSyncState._sameFailures(failures, _state.failures)) {
        _log(
          '同步失败提示变化 event=failures_changed count=${failures.length} reasons=${failures.map((failure) => failure.reason.name).join(',')}',
        );
      }
      _publish(
        UserSyncState(
          userId: userId,
          phase: _manager?.status.phase ?? SyncPhase.stopped,
          awaitingChoice:
              _enabled &&
              client.bootstrapCompleted &&
              !client.firstSyncCompleted &&
              client.initialSyncPlanJson == null,
          hasCloudHistory: client.pullCursor > 0,
          isInitializing:
              !client.firstSyncCompleted && client.initialSyncPlanJson != null,
          localCount: locals.length,
          cloudCount: records.where((record) => !record.deleted).length,
          pendingCount: pending.length,
          failures: List.unmodifiable(failures),
          lastSuccess: client.lastSuccessfulSyncAt,
          error: _manager?.status.error,
        ),
      );
    } catch (error, stackTrace) {
      if (_scope?.clientId != scope?.clientId) return;
      _report(error, stackTrace, generation, userId);
    }
  }

  UserSyncFailureReason _failureReason(SyncJournalEntry entry) =>
      switch (entry.result) {
        SyncMutationRejected(:final code)
            when code == 'COLLECTION_NOT_SUBSCRIBABLE' ||
                code == 'COLLECTION_NOT_FOUND' =>
          UserSyncFailureReason.unavailable,
        SyncMutationConflict() => UserSyncFailureReason.conflict,
        _ => UserSyncFailureReason.notApplied,
      };

  Future<void> chooseInitialStrategy(
    InitialSyncStrategy strategy, {
    String? expectedUserId,
  }) async {
    final userId = _requireUser();
    if (expectedUserId != null && userId != expectedUserId) {
      throw StateError('首次选择的账号已变化');
    }
    final generation = _generation;
    final manager = _manager;
    // 等待旧的只读检查退出，选择快照与后续正常操作以数据库事务为界。
    await manager?.stopAndWait();
    await _settling;
    var scope = _scope;
    if (scope == null) throw StateError('云端检查尚未完成');
    var choiceSummary = '';
    await _repository.inSession(() => _isCurrent(generation, userId), () async {
      final client = await _repository.requireClient(scope!);
      if (!client.bootstrapCompleted ||
          client.firstSyncCompleted ||
          client.initialSyncPlanJson != null) {
        throw StateError('首次同步选择状态已变化');
      }
      final locals = await _collections.subscriptions(
        userId,
        includeLegacy: true,
      );
      final local = locals
          .map((row) => row.remoteId)
          .whereType<String>()
          .toSet();
      final baseline = await _repository.authoritativeRecords(scope!);
      final cloud = {
        for (final record in baseline)
          if (!record.deleted) record.naturalKey,
      };
      final target = switch (strategy) {
        InitialSyncStrategy.cloud => cloud,
        InitialSyncStrategy.merge => {...local, ...cloud},
        InitialSyncStrategy.local => local,
      };
      // 已下架合集无法在云端订阅：保留为仅本机，不上传也不纳入云端投影，
      // 避免上传被拒后被当作云端没有的订阅而删除学习记录。
      final localOnly = {
        for (final row in locals)
          if (row.deprecatedAt != null &&
              row.remoteId != null &&
              target.contains(row.remoteId) &&
              !cloud.contains(row.remoteId))
            row.remoteId!,
      };
      final synced = target.difference(localOnly);
      if ((await _repository.pendingMutations(scope!)).isNotEmpty) {
        scope = await _repository.renewClient(scope!, discardSent: false);
      }
      for (final key in localOnly) {
        await _collections.detachSubscription(userId, key, unavailable: true);
      }
      final claimed = await _collections.claimLegacy(userId, except: localOnly);
      var uploads = 0;
      var cancels = 0;
      for (final key in {...synced, ...cloud}) {
        if (synced.contains(key) == cloud.contains(key)) continue;
        synced.contains(key) ? uploads++ : cancels++;
        final record = baseline
            .where((record) => record.naturalKey == key)
            .firstOrNull;
        await _enqueue(
          scope!,
          key,
          synced.contains(key),
          record?.serverVersion,
          () async {},
        );
      }
      await _repository.saveInitialPlan(
        scope!,
        InitialSyncPlan(strategy: strategy).encode(),
      );
      await _collections.projectSubscriptions(userId, synced);
      choiceSummary =
          'local=${local.length} cloud=${cloud.length} uploads=$uploads cancels=$cancels localOnly=${localOnly.length} claimed=$claimed';
    });
    if (!_isCurrent(generation, userId)) return;
    _scope = scope;
    _localChanged = true;
    _log(
      '首次选择已保存 event=initial_choice_saved strategy=${strategy.name} $choiceSummary',
    );
    await _refreshLocal();
    if (_shouldRun && manager != null) {
      await manager.start(scope!, synchronizeLocal: true);
      if (manager.status.phase == SyncPhase.idle) {
        await _settle(generation, userId);
      }
    }
  }

  Future<void> _settle(int generation, String userId) {
    _settleRequested = true;
    final existing = _settling;
    if (existing != null) return existing;
    return _settling =
        (() async {
          do {
            _settleRequested = false;
            await _settleCycle(generation, userId);
          } while (_settleRequested && _isCurrent(generation, userId));
        })().whenComplete(() {
          _settling = null;
        });
  }

  Future<void> _settleCycle(int generation, String userId) async {
    try {
      if (!_isCurrent(generation, userId)) return;
      // 循环进行中只提交了部分分页，结束时会再次整理，避免用半截结果刷新界面。
      if (_manager?.status.phase == SyncPhase.syncing) return;
      final cycle = _manager?.completedCycles;
      if (cycle != null && cycle == _settledCycle && !_localChanged) return;
      _settledCycle = cycle;
      final scope = _scope!;
      final client = await _repository.requireClient(scope);
      if (!client.firstSyncCompleted &&
          client.initialSyncPlanJson != null &&
          _manager?.status.phase == SyncPhase.idle) {
        // 首次选择生成的操作全部安全确认后即完成；未生效的操作作为失败提示展示，
        // 不阻塞首次同步，否则一个下架合集会让初始化永远无法结束。
        final completed = await _repository.inSession(
          () => _isCurrent(generation, userId),
          () async {
            if ((await _repository.pendingMutations(scope)).isNotEmpty) {
              return false;
            }
            await _repository.completeFirstSync(scope);
            return true;
          },
        );
        if (completed) {
          _log('首次同步已确认 event=first_sync_completed');
        }
      }
      if (!_isCurrent(generation, userId)) return;
      final changed = _localChanged;
      _localChanged = false;
      if (changed) {
        await _collections.cleanupRemovedFiles();
        if (!_isCurrent(generation, userId)) return;
        _log('本地数据已变化，刷新列表 event=local_refresh cycle=$cycle');
        await _refreshLocal();
      }
      await _updateState(generation, userId);
      // 同步失败（离线、限流等）时内容请求同样会失败，等下次成功循环再补全。
      if (!_foreground ||
          !_isCurrent(generation, userId) ||
          (_manager != null && _manager!.status.phase != SyncPhase.idle)) {
        return;
      }
      // 详情补全失败由现有内容同步结果暴露，不阻止关系同步 Cursor。
      final pendingContent =
          !changed && await _collections.hasPendingContent(userId);
      if (changed || pendingContent) {
        _log(
          '触发内容补全 event=content_refresh reason=${changed ? 'changed' : 'pending_content'}',
        );
        unawaited(_refreshContent());
      }
    } catch (error, stackTrace) {
      _report(error, stackTrace, generation, userId);
    }
  }

  String _requireUser() {
    final userId = _currentUserId();
    if (userId == null || userId != _userId || _disposed || _loggingOut) {
      throw StateError('社区订阅需要当前登录账号');
    }
    return userId;
  }

  Future<SyncMutation> _enqueue(
    SyncScope scope,
    String key,
    bool subscribed,
    int? version,
    Future<void> Function() writeLocal,
  ) {
    collectionSubscriptionKey(key);
    return _repository.enqueue(
      scope: scope,
      entityType: 'collection_subscription',
      naturalKey: key,
      action: subscribed ? 'subscribe' : 'unsubscribe',
      baseVersion: version,
      data: {'collectionId': key},
      writeLocal: (_) => writeLocal(),
    );
  }

  Future<String> subscribe(
    String remoteId, {
    PublicCollectionCatalogEntry? metadata,
  }) async {
    final userId = _requireUser();
    collectionSubscriptionKey(remoteId);
    if (metadata != null && metadata.id != remoteId) {
      throw ArgumentError('合集元数据与订阅 ID 不一致');
    }
    final generation = _generation;
    final client = await _repository.getOrCreateClient(userId);
    var id = '';
    await _repository.inSession(() => _isCurrent(generation, userId), () async {
      final existing = await _collections.getByRemoteId(remoteId);
      if (existing != null) {
        if (existing.syncOwnerUserId != null &&
            existing.syncOwnerUserId != userId) {
          throw StateError('社区订阅属于其它账号');
        }
        throw CommunityCollectionAlreadyEnrolledError(
          remoteId: remoteId,
          localId: existing.id,
        );
      }
      final records = await _repository.authoritativeRecords(client.scope);
      final baseline = records
          .where((record) => record.naturalKey == remoteId)
          .firstOrNull;
      await _enqueue(
        client.scope,
        remoteId,
        true,
        baseline?.serverVersion,
        () async {
          id = await _collections.createSubscription(
            userId: userId,
            remoteId: remoteId,
            metadata: metadata,
          );
        },
      );
    });
    await _refreshLocal();
    unawaited(_updateState(generation, userId));
    unawaited(requestSync(reason: 'local_change'));
    if (_foreground) unawaited(_refreshContent());
    return id;
  }

  Future<void> unsubscribe(String localId) async {
    final userId = _requireUser();
    final generation = _generation;
    final client = await _repository.getOrCreateClient(userId);
    await _repository.inSession(() => _isCurrent(generation, userId), () async {
      final local = await _collections.getById(localId);
      if (local == null ||
          local.source != 'community' ||
          local.remoteId == null ||
          local.syncOwnerUserId != null && local.syncOwnerUserId != userId) {
        throw StateError('社区订阅不存在或属于其它账号');
      }
      if (local.syncOwnerUserId == null) {
        // 仅本机合集（首次同步前的旧订阅或未能同步的订阅）不在云端，直接删除本机资料。
        await _collections.removeDatabase(localId);
        _log('移除仅本机合集，不生成云端取消 event=local_only_removed');
        return;
      }
      final baseline = (await _repository.authoritativeRecords(client.scope))
          .where((record) => record.naturalKey == local.remoteId)
          .firstOrNull;
      await _enqueue(
        client.scope,
        local.remoteId!,
        false,
        baseline?.serverVersion,
        () => _collections.removeDatabase(localId),
      );
    });
    await _refreshLocal();
    unawaited(_updateState(generation, userId));
    unawaited(requestSync(reason: 'local_change'));
    await _collections.cleanupRemovedFiles();
  }

  Future<int> pendingCount() async {
    final userId = _userId;
    if (userId == null) return 0;
    final scope = _scope ?? (await _repository.getOrCreateClient(userId)).scope;
    return (await _repository.pendingMutations(scope)).length;
  }

  Future<void> signOut({
    required bool discardPending,
    required Future<void> Function() signOut,
    String? expectedUserId,
  }) async {
    final userId = _requireUser();
    final generation = _generation;
    if (expectedUserId != null && userId != expectedUserId) {
      throw StateError('退出账号已变化');
    }
    final scope = (await _repository.getOrCreateClient(userId)).scope;
    final pending = await _repository.pendingMutations(scope);
    if (!_isCurrent(generation, userId)) throw StateError('退出期间登录身份已变化');
    _log(
      '主动退出 event=sign_out discardPending=$discardPending pending=${pending.length}',
    );
    if (!discardPending && pending.isNotEmpty) {
      await requestSync(reason: 'sign_out');
      if (!_isCurrent(generation, userId)) throw StateError('退出期间登录身份已变化');
      if ((await _repository.pendingMutations(scope)).isNotEmpty) {
        throw StateError('仍有未同步修改，保留登录状态');
      }
    }
    if (!_isCurrent(generation, userId)) throw StateError('退出期间登录身份已变化');
    _loggingOut = true;
    _generation++;
    _poll?.cancel();
    _manager?.stop();
    await _subscription?.cancel();
    await _manager?.dispose();
    await _settling;
    final remote = _remote;
    _remote = null;
    _manager = null;
    _subscription = null;
    if (remote is SyncApiClient) remote.dispose();
    try {
      if (_currentUserId() != userId) throw StateError('发送退出请求前账号已变化');
      await signOut();
      if (discardPending) {
        await _repository.renewClient(scope, discardSent: true);
      }
      await _collections.clearOwnedSubscriptions(userId);
      await _refreshLocal();
      _userId = null;
      _scope = null;
      _publish(const UserSyncState());
    } catch (_) {
      _loggingOut = false;
      await onSessionChanged(_currentUserId());
      rethrow;
    } finally {
      _loggingOut = false;
    }
  }

  void _report(
    Object error,
    StackTrace stackTrace,
    int generation,
    String userId,
  ) {
    if (!_isCurrent(generation, userId)) return;
    _log(
      '同步业务失败 event=service_error generation=$generation errorType=${error.runtimeType}',
    );
    _publish(
      UserSyncState(
        phase: SyncPhase.error,
        pendingCount: _state.pendingCount,
        failures: _state.failures,
        error: error,
      ),
    );
  }

  /// 替换数据库（恢复备份）前停止同步并等待在途事务结束；之后由 Provider 重建实例。
  Future<void> suspendForDatabaseReplacement() async {
    _log('替换数据库前停止同步 event=suspended_for_restore');
    _disposed = true;
    _generation++;
    _poll?.cancel();
    _poll = null;
    await _manager?.stopAndWait();
    await _settling;
  }

  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    _poll?.cancel();
    _manager?.stop();
    await _subscription?.cancel();
    await _manager?.dispose();
    final remote = _remote;
    if (remote is SyncApiClient) remote.dispose();
    if (!_states.isClosed) await _states.close();
  }
}
