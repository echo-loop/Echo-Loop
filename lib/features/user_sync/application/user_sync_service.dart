import 'dart:async';

import '../../../database/app_database.dart';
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
    this.failureCount = 0,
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
  final int failureCount;
  final DateTime? lastSuccess;
  final Object? error;
}

/// 登录生命周期与首次同步编排；UI 和 Repository 不承担此流程。
class UserSyncService {
  UserSyncService({
    required AppDatabase database,
    required this._repository,
    required this._collections,
    required this._createRemote,
    required this._currentUserId,
    required this._refreshLocal,
    required this._refreshContent,
  }) : _db = database;

  final AppDatabase _db;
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
  bool _disposed = false;
  bool _loggingOut = false;
  Timer? _poll;
  Future<void>? _settling;
  bool _settleRequested = false;

  bool _isCurrent(int generation, String userId) =>
      !_disposed &&
      generation == _generation &&
      _userId == userId &&
      _currentUserId() == userId;

  void _publish(UserSyncState state) {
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
    old?.stop();
    _publish(const UserSyncState());
    await subscription?.cancel();
    await old?.dispose();
    await _settling;
    if (remote is SyncApiClient) remote.dispose();
    if (userId == null || !_isCurrent(generation, userId)) return;
    try {
      // 非主动失效不清数据；明确进入另一个账号时，先清理其它账号业务投影。
      final owners = (await _db.select(_db.collections).get())
          .where(
            (row) =>
                row.source == 'community' &&
                row.syncOwnerUserId != null &&
                row.syncOwnerUserId != userId,
          )
          .map((row) => row.syncOwnerUserId!)
          .toSet();
      for (final owner in owners) {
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
      final api = _createRemote(userId);
      _remote = api;
      final manager = SyncManager(
        repository: _repository,
        remote: api,
        handlers: [
          CollectionSubscriptionSyncHandler(
            writeSubscriptions: (scope, ids) async {
              if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
              await _collections.projectSubscriptions(scope.userId, ids);
              if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
            },
          ),
        ],
      );
      _manager = manager;
      _subscription = manager.statuses.listen((status) {
        if (!_isCurrent(generation, userId)) return;
        unawaited(_updateState(generation, userId));
        if (status.phase == SyncPhase.idle) {
          unawaited(_settle(generation, userId));
        }
      });
      if (_foreground) {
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

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(seconds: 30), (_) {
      unawaited(requestSync());
    });
  }

  Future<void> setForeground(bool foreground) async {
    final userId = _userId;
    final generation = _generation;
    try {
      await _setForeground(foreground);
    } catch (error, stackTrace) {
      if (userId != null) _report(error, stackTrace, generation, userId);
    }
  }

  Future<void> _setForeground(bool foreground) async {
    if (_foreground == foreground || _disposed) return;
    _foreground = foreground;
    if (!foreground) {
      _poll?.cancel();
      _poll = null;
      _manager?.stop();
      return;
    }
    final userId = _userId;
    final scope = _scope;
    final manager = _manager;
    if (userId == null || scope == null || manager == null) return;
    final generation = _generation;
    final client = await _repository.requireClient(scope);
    if (!_isCurrent(generation, userId) || !_foreground) return;
    _startPolling();
    await manager.start(
      scope,
      synchronizeLocal:
          client.firstSyncCompleted || client.initialSyncPlanJson != null,
    );
  }

  Future<void> requestSync() async {
    if (!_foreground || _disposed || _loggingOut) return;
    final manager = _manager;
    if (manager == null) {
      await onSessionChanged(_currentUserId());
      return;
    }
    await manager.requestSync();
    final userId = _userId;
    if (userId != null && manager.status.phase == SyncPhase.idle) {
      await _settle(_generation, userId);
    }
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
      final journal = await _repository.journal(scope);
      final latest = <String, SyncJournalEntry>{
        for (final entry in journal) entry.mutation.naturalKey: entry,
      };
      final failures = latest.values.where(_failed).length;
      if (!_isCurrent(generation, userId) ||
          _scope?.clientId != scope.clientId) {
        return;
      }
      _publish(
        UserSyncState(
          userId: userId,
          phase: _manager?.status.phase ?? SyncPhase.stopped,
          awaitingChoice:
              client.bootstrapCompleted &&
              !client.firstSyncCompleted &&
              client.initialSyncPlanJson == null,
          hasCloudHistory: client.pullCursor > 0,
          isInitializing:
              !client.firstSyncCompleted && client.initialSyncPlanJson != null,
          localCount: locals.length,
          cloudCount: records.where((record) => !record.deleted).length,
          pendingCount: pending.length,
          failureCount: failures,
          lastSuccess: client.lastSuccessfulSyncAt,
          error: _manager?.status.error,
        ),
      );
    } catch (error, stackTrace) {
      if (_scope?.clientId != scope?.clientId) return;
      _report(error, stackTrace, generation, userId);
    }
  }

  bool _failed(SyncJournalEntry entry) =>
      entry.result is SyncMutationConflict ||
      entry.result is SyncMutationRejected ||
      entry.reconciliation == SyncReconciliation.intentNotPresent;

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
    await _repository.inSession(() => _isCurrent(generation, userId), () async {
      final client = await _repository.requireClient(scope!);
      if (!client.bootstrapCompleted ||
          client.firstSyncCompleted ||
          client.initialSyncPlanJson != null) {
        throw StateError('首次同步选择状态已变化');
      }
      final local = (await _collections.subscriptions(
        userId,
        includeLegacy: true,
      )).map((row) => row.remoteId).whereType<String>().toSet();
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
      if ((await _repository.pendingMutations(scope!)).isNotEmpty) {
        scope = await _repository.renewClient(scope!, discardSent: false);
      }
      await _collections.claimLegacy(userId);
      final ids = <int>{};
      for (final key in {...target, ...cloud}) {
        if (target.contains(key) == cloud.contains(key)) continue;
        final record = baseline
            .where((record) => record.naturalKey == key)
            .firstOrNull;
        final mutation = await _enqueue(
          scope!,
          key,
          target.contains(key),
          record?.serverVersion,
          (_) async {},
        );
        ids.add(mutation.mutationId);
      }
      await _repository.saveInitialPlan(
        scope!,
        InitialSyncPlan(
          strategy: strategy,
          target: target,
          mutationIds: ids,
        ).encode(),
      );
      await _collections.projectSubscriptions(userId, target);
    });
    if (!_isCurrent(generation, userId)) return;
    _scope = scope;
    AppLogger.log(
      'UserSyncSession',
      '首次选择已保存 event=initial_choice_saved strategy=${strategy.name}',
    );
    await _refreshLocal();
    if (_foreground && manager != null) {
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
      while (_isCurrent(generation, userId)) {
        final scope = _scope!;
        final client = await _repository.requireClient(scope);
        final encoded = client.initialSyncPlanJson;
        if (!client.firstSyncCompleted &&
            encoded != null &&
            _manager?.status.phase == SyncPhase.idle) {
          final plan = InitialSyncPlan.decode(encoded);
          final journal = await _repository.journal(scope);
          final latest = <String, SyncJournalEntry>{
            for (final entry in journal) entry.mutation.naturalKey: entry,
          };
          var retried = false;
          var completedInitialization = false;
          await _repository.inSession(
            () => _isCurrent(generation, userId),
            () async {
              final ids = {...plan.mutationIds};
              final keys = {...plan.retriedKeys};
              for (final entry in latest.values) {
                final result = entry.result;
                final key = entry.mutation.naturalKey;
                if (plan.mutationIds.contains(entry.mutation.mutationId) &&
                    entry.mutation.baseVersion == null &&
                    entry.mutation.action == 'subscribe' &&
                    result is SyncMutationConflict &&
                    result.currentState == 'unsubscribed' &&
                    !keys.contains(key) &&
                    plan.target.contains(key)) {
                  final mutation = await _enqueue(
                    scope,
                    key,
                    true,
                    result.currentServerVersion,
                    (_) async {},
                  );
                  keys.add(key);
                  ids.add(mutation.mutationId);
                  retried = true;
                }
              }
              if (retried) {
                await _repository.saveInitialPlan(
                  scope,
                  InitialSyncPlan(
                    strategy: plan.strategy,
                    target: plan.target,
                    mutationIds: ids,
                    retriedKeys: keys,
                  ).encode(),
                );
              } else if (latest.values.every((entry) => !_failed(entry)) &&
                  (await _repository.pendingMutations(scope)).isEmpty) {
                await _repository.completeFirstSync(scope);
                completedInitialization = true;
              }
            },
          );
          if (completedInitialization) {
            AppLogger.log(
              'UserSyncSession',
              '首次同步已确认 event=first_sync_completed',
            );
          }
          if (retried) {
            await _manager?.requestSync();
            continue;
          }
        }
        if (!_isCurrent(generation, userId)) return;
        await _collections.cleanupRemovedFiles();
        if (!_isCurrent(generation, userId)) return;
        await _refreshLocal();
        await _updateState(generation, userId);
        // 详情补全失败由现有内容同步结果暴露，不阻止关系同步 Cursor。
        if (_foreground) unawaited(_refreshContent());
        return;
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
    Future<void> Function(AppDatabase) writeLocal,
  ) {
    collectionSubscriptionKey(key);
    return _repository.enqueue(
      scope: scope,
      entityType: 'collection_subscription',
      naturalKey: key,
      action: subscribed ? 'subscribe' : 'unsubscribe',
      baseVersion: version,
      data: {'collectionId': key},
      writeLocal: writeLocal,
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
      final existing = await _db.collectionDao.getByRemoteId(remoteId);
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
      await _enqueue(client.scope, remoteId, true, baseline?.serverVersion, (
        _,
      ) async {
        id = await _collections.createSubscription(
          userId: userId,
          remoteId: remoteId,
          metadata: metadata,
        );
      });
    });
    await _refreshLocal();
    unawaited(_updateState(generation, userId));
    unawaited(requestSync());
    if (_foreground) unawaited(_refreshContent());
    return id;
  }

  Future<void> unsubscribe(String localId) async {
    final userId = _requireUser();
    final generation = _generation;
    final client = await _repository.getOrCreateClient(userId);
    await _repository.inSession(() => _isCurrent(generation, userId), () async {
      final local = await _db.collectionDao.getById(localId);
      if (local == null ||
          local.source != 'community' ||
          local.remoteId == null ||
          local.syncOwnerUserId != null && local.syncOwnerUserId != userId) {
        throw StateError('社区订阅不存在或属于其它账号');
      }
      final baseline = (await _repository.authoritativeRecords(client.scope))
          .where((record) => record.naturalKey == local.remoteId)
          .firstOrNull;
      await _enqueue(
        client.scope,
        local.remoteId!,
        false,
        baseline?.serverVersion,
        (_) => _collections.removeDatabase(localId),
      );
    });
    await _refreshLocal();
    unawaited(_updateState(generation, userId));
    unawaited(requestSync());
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
    if (!discardPending && pending.isNotEmpty) {
      await requestSync();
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
    AppLogger.log(
      'UserSyncSession',
      '同步业务失败 generation=$generation errorType=${error.runtimeType}',
    );
    _publish(
      UserSyncState(
        phase: SyncPhase.error,
        pendingCount: _state.pendingCount,
        failureCount: _state.failureCount,
        error: error,
      ),
    );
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
    await _states.close();
  }
}
