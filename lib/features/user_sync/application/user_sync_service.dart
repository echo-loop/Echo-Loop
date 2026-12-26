import 'dart:async';

import 'package:clock/clock.dart';

import '../../../database/daos/study_statistics_dao.dart';
import '../../../services/app_logger.dart';
import '../../community_collections/data/community_collection_repository.dart';
import '../../community_collections/models/community_collection_models.dart';
import '../data/audio_progress_sync.dart';
import '../data/cloud_drive_subscription_repository.dart';
import '../data/keyed_subscription_repository.dart';
import '../data/podcast_subscription_repository.dart';
import '../../../models/collection.dart';
import '../data/sync_api_client.dart';
import '../data/sync_repository.dart';
import '../data/favorite_review_sync_repository.dart';
import '../data/favorite_sync_repository.dart';
import '../domain/cloud_drive_subscription_sync_handler.dart';
import '../domain/collection_subscription_sync_handler.dart';
import '../domain/favorite_review_sync_model.dart';
import '../domain/favorite_sync_handler.dart';
import '../domain/favorite_sync_model.dart';
import 'favorite_review_sync.dart';
import 'study_time_sync.dart';
import 'favorite_sync_outbox.dart';
import '../domain/initial_sync_plan.dart';
import '../domain/podcast_subscription_sync_handler.dart';
import '../domain/sync_entity_handler.dart';
import '../domain/sync_local_state.dart';
import '../domain/study_time_sync_model.dart';
import '../domain/sync_protocol.dart';
import '../domain/user_sync_settings.dart';
import 'sync_manager.dart';

typedef _InitialEntityPlanner = Future<String?> Function(
  SyncScope scope,
  InitialSyncStrategy strategy,
  List<SyncAuthoritativeRecord> records, {
  required bool isUpgrade,
});

class UserSyncState {
  const UserSyncState({
    this.userId,
    this.phase = SyncPhase.stopped,
    this.awaitingChoice = false,
    this.initialChoiceDeferred = false,
    this.hasCloudHistory = false,
    this.isInitializing = false,
    this.pendingCount = 0,
    this.lastSuccess,
    this.error,
  });
  final String? userId;
  final SyncPhase phase;
  final bool awaitingChoice;
  final bool initialChoiceDeferred;
  final bool hasCloudHistory;
  final bool isInitializing;
  final int pendingCount;
  final DateTime? lastSuccess;
  final Object? error;

  @override
  bool operator ==(Object other) =>
      other is UserSyncState &&
      other.userId == userId &&
      other.phase == phase &&
      other.awaitingChoice == awaitingChoice &&
      other.initialChoiceDeferred == initialChoiceDeferred &&
      other.hasCloudHistory == hasCloudHistory &&
      other.isInitializing == isInitializing &&
      other.pendingCount == pendingCount &&
      other.lastSuccess == lastSuccess &&
      identical(other.error, error);

  @override
  int get hashCode => Object.hash(
    userId,
    phase,
    awaitingChoice,
    initialChoiceDeferred,
    hasCloudHistory,
    isInitializing,
    pendingCount,
    lastSuccess,
    error,
  );
}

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
    Set<UserSyncCategory> categories = const {...UserSyncCategory.values},
    this._podcasts,
    this._refreshPodcasts,
    this._cloudDrives,
    this._refreshCloudDrives,
    this._favorites,
    this._favoriteOutbox,
    this._favoriteSchedules,
    this._favoriteReviews,
    this._favoriteReviewOutbox,
    this._studyTimeOutbox,
    this._studyStatistics,
    this._audioProgress,
  }) : _categories = Set.unmodifiable(categories);

  final FavoriteSyncRepository? _favorites;
  final FavoriteReviewSyncRepository? _favoriteReviews;
  final FavoriteReviewSyncOutbox? _favoriteReviewOutbox;

  /// 当前会话的收藏复习接入；未提供收藏复习依赖时为 null。
  FavoriteReviewSyncRegistration? _favoriteReviewSync;
  final StudyTimeSyncOutbox? _studyTimeOutbox;
  final StudyStatisticsDao? _studyStatistics;
  final AudioProgressSync? _audioProgress;

  /// 当前会话的学习时长接入；未提供学习时长依赖时为 null。
  StudyTimeSyncRegistration? _studyTimeSync;
  final FavoriteSyncOutbox? _favoriteOutbox;

  /// 应用收藏调度变化的入口，在同步事务提交之后调用。
  final Future<void> Function(List<FavoriteScheduleChange>)? _favoriteSchedules;

  /// 本轮收藏投影产生的调度提示，循环结束后应用；应用前以本机数据为准重新判断。
  final List<FavoriteScheduleChange> _favoriteScheduleHints = [];
  bool _favoritesReconciled = false;

  /// 首次选择所依据的基线是否由更早的会话（可能是旧版本）建立。
  bool _baselineFromEarlierSession = false;
  bool _favoriteOutboxReconciled = false;
  final PodcastSubscriptionRepository? _podcasts;
  final Future<void> Function()? _refreshPodcasts;
  final CloudDriveSubscriptionRepository? _cloudDrives;

  /// 补全其它设备同步来、尚未拉取过文件列表的网盘合集。
  final Future<void> Function()? _refreshCloudDrives;

  /// 以客户端派生键同步的订阅来源（播客、网盘目录），未注入的来源不参与同步。
  List<KeyedSubscriptionRepository> get _keyedSubscriptions => [
    ?_podcasts,
    ?_cloudDrives,
  ];
  final SyncRepository _repository;
  final CommunityCollectionRepository _collections;
  final SyncRemoteDataSource Function(String) _createRemote;
  final String? Function() _currentUserId;
  final Future<void> Function() _refreshLocal;

  /// 单合集内容补全入口，只补全仍处于待补全状态的合集；用户同步不触发全量同步。
  final Future<void> Function(String localCollectionId) _refreshContent;
  final StreamController<UserSyncState> _states = StreamController.broadcast();
  UserSyncState _state = const UserSyncState();
  UserSyncState get state => _state;
  String? get activeUserId => _userId;
  bool get syncEnabled => _enabled;

  /// 用户开启同步的内容；只有这些类别的实体会被拉取、投影、规划和上传。
  Set<UserSyncCategory> _categories;

  /// 可注册 Handler 的实体类型，由注入的依赖决定；未提供依赖的类别（例如测试设备）不在其中。
  Set<String> get _registeredEntityTypes => {
    'collection_subscription',
    for (final source in _keyedSubscriptions) source.entityType,
    if (_favorites != null) ...{
      favoriteSentenceEntityType,
      favoriteWordEntityType,
      favoriteSenseGroupEntityType,
      if (_favoriteReviews != null && _favoriteReviewOutbox != null)
        favoriteReviewEntityType,
    },
    if (_studyTimeOutbox != null && _studyStatistics != null)
      ...UserSyncCategory.studyTime.entityTypes,
    if (_audioProgress != null) ...AudioProgressSync.types,
  };

  /// 当前参与同步的实体类型：用户开启的类别与已注册实体的交集。
  Set<String> get _activeEntityTypes =>
      {for (final category in _categories) ...category.entityTypes}
          .intersection(_registeredEntityTypes);
  Stream<UserSyncState> get states => _states.stream;
  SyncManager? _manager;
  SyncRemoteDataSource? _remote;
  StreamSubscription<SyncStatus>? _subscription;
  SyncScope? _scope;
  Map<String, _InitialEntityPlanner> _entityPlanners = const {};
  String? _userId;
  int _generation = 0;
  bool _foreground = true;
  bool _enabled;
  bool _disposed = false;
  bool _loggingOut = false;
  Timer? _poll;
  Future<void>? _settling;
  bool _settleRequested = false;
  int? _autoPreparingGeneration;
  Future<void>? _autoPreparation;

  /// 最近一次同步循环开始的时间，用于限制窗口重新获得焦点时的补同步频率。
  DateTime? _lastSyncStartedAt;

  /// 已整理过的同步循环；状态通知和 requestSync 会对同一循环各触发一次整理。
  int? _settledCycle;

  /// 合集内容补全后可能有新素材到达，需要再整理一次，补上等待这些素材的收藏与进度。
  bool _materialsRefreshed = false;

  /// 上次整理后本地业务数据发生变化的来源；非空时才刷新界面与内容，来源写入诊断日志。
  final Set<String> _localChanges = {};

  /// 手动重置同步状态进行中，期间拒绝其它同步状态变更。
  bool _resettingSyncState = false;

  /// 没有任何参与同步的实体时不运行：空声明会被服务端当作「全部实体」。
  bool get _shouldRun =>
      _foreground && _enabled && _activeEntityTypes.isNotEmpty;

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
    _materialsRefreshed = false;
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
      for (final source in _keyedSubscriptions) {
        await source.clearOwners(
          except: userId,
          isCurrent: () => _isCurrent(generation, userId),
        );
      }
      if (!_isCurrent(generation, userId)) return;
      await _refreshLocal();
      final client = await _rebuildOutdatedBaseline(
        await _excludeDisabledEntities(
          await _repository.getOrCreateClient(userId),
          generation,
          userId,
        ),
        generation,
        userId,
      );
      if (!_isCurrent(generation, userId)) return;
      await _recordLegacyFavoriteDeletes(client, generation, userId);
      if (!_isCurrent(generation, userId)) return;
      _scope = client.scope;
      _localChanges.add('session');
      // 登录前（或尚无同步身份时）记在占位拥有者下的学习时长归入本设备身份。
      await _studyTimeOutbox?.adoptLocalRows(
        client.scope,
        isCurrent: () => _isCurrent(generation, userId),
      );
      if (!_isCurrent(generation, userId)) return;
      _log(
        '同步会话建立 event=session_start generation=$generation firstSyncCompleted=${client.firstSyncCompleted} planned=${client.initialSyncPlanJson != null} enabled=$_enabled foreground=$_foreground',
      );
      _favoritesReconciled = false;
      _favoriteOutboxReconciled = false;
      final api = _createRemote(userId);
      _remote = api;
      final registrations = <(SyncEntityHandler, _InitialEntityPlanner)>[
        (
          CollectionSubscriptionSyncHandler(
            writeSubscriptions: (scope, ids) async {
              if (!_isCurrent(generation, userId)) {
                throw StateError('同步账号已变化');
              }
              final changed = await _collections.projectSubscriptions(
                scope.userId,
                ids,
              );
              if (!_isCurrent(generation, userId)) {
                throw StateError('同步账号已变化');
              }
              if (changed) _localChanges.add('collections');
            },
            detachSubscription: (scope, id, {required unavailable}) async {
              if (!_isCurrent(generation, userId)) {
                throw StateError('同步账号已变化');
              }
              final changed = await _collections.detachSubscription(
                scope.userId,
                id,
                unavailable: unavailable,
              );
              if (changed) _localChanges.add('collections');
            },
          ),
          _planCommunity,
        ),
        for (final source in _keyedSubscriptions)
          (
            _keyedSubscriptionHandler(source, generation, userId),
            (scope, strategy, records, {required isUpgrade}) => _planKeyed(
              source,
              scope,
              strategy,
              records,
              isUpgrade: isUpgrade,
            ),
          ),
      ];
      final favorites = _favorites;
      if (favorites != null) {
        registrations.addAll(
          _favoriteRegistrations(generation, userId, favorites),
        );
      }
      _favoriteReviewSync = null;
      final reviews = _favoriteReviews;
      final reviewOutbox = _favoriteReviewOutbox;
      if (favorites != null && reviews != null && reviewOutbox != null) {
        final reviewSync = FavoriteReviewSyncRegistration(
          repository: _repository,
          reviews: reviews,
          outbox: reviewOutbox,
          ensureCurrent: () {
            if (!_isCurrent(generation, userId)) {
              throw StateError('同步账号已变化');
            }
          },
          onLocalChanged: () => _localChanges.add('favorite_reviews'),
        );
        _favoriteReviewSync = reviewSync;
        registrations.add((reviewSync.snapshotHandler, reviewSync.plan));
      }
      _studyTimeSync = null;
      final studyTimeOutbox = _studyTimeOutbox;
      final statistics = _studyStatistics;
      if (studyTimeOutbox != null && statistics != null) {
        final studyTimeSync = StudyTimeSyncRegistration(
          repository: _repository,
          statistics: statistics,
          outbox: studyTimeOutbox,
          ensureCurrent: () {
            if (!_isCurrent(generation, userId)) {
              throw StateError('同步账号已变化');
            }
          },
          onLocalChanged: () => _localChanges.add('study_time'),
        );
        _studyTimeSync = studyTimeSync;
        for (final handler in studyTimeSync.handlers) {
          registrations.add((
            handler,
            (
              SyncScope scope,
              InitialSyncStrategy strategy,
              List<SyncAuthoritativeRecord> records, {
              required bool isUpgrade,
            }) => studyTimeSync.plan(
              handler.entityType,
              scope,
              strategy,
              records,
              isUpgrade: isUpgrade,
            ),
          ));
        }
      }
      final audioProgress = _audioProgress;
      if (audioProgress != null) {
        for (final handler in audioProgress.handlers) {
          registrations.add((
            handler,
            (scope, strategy, records, {required isUpgrade}) =>
                audioProgress.reconcile(handler.entityType, scope, records),
          ));
        }
      }
      final registered = {
        for (final (handler, _) in registrations) handler.entityType,
      };
      if (registered.length != _registeredEntityTypes.length ||
          !registered.containsAll(_registeredEntityTypes)) {
        throw StateError('同步实体注册与依赖不一致');
      }
      final active = _activeEntityTypes;
      // 所有 Handler 都注册，以便发送关闭某类同步前已入队的操作；只有开启的类别参与
      // 首次选择与补录规划，关闭的类别不在计划中，出站入口据此只写本机。
      _entityPlanners = {
        for (final (handler, planner) in registrations)
          if (active.contains(handler.entityType)) handler.entityType: planner,
      };
      _log(
        '同步内容 event=session_categories active=${active.length} registered=${_registeredEntityTypes.length} categories=${_categoryNames(_categories)}',
      );
      final manager = SyncManager(
        repository: _repository,
        remote: api,
        handlers: [for (final (handler, _) in registrations) handler],
        activeEntityTypes: active,
        deferredEntityTypes: const {
          studyTimeDayEntityType,
          studyTimeStageDayEntityType,
          favoriteReviewEntityType,
          ...AudioProgressSync.types,
        },
        prepareEntities: (scope, complete) =>
            _prepareAddedEntities(generation, userId, scope, complete),
      );
      _manager = manager;
      _subscription = manager.statuses.listen((status) {
        if (!_isCurrent(generation, userId)) return;
        if (status.phase == SyncPhase.syncing) _lastSyncStartedAt = clock.now();
        if (status.error is SyncIdentityException) {
          // 身份不一致时只暂停并保留本机数据：无法区分身份复制与本机记录缺失，
          // 自动清空会丢掉未上传的修改；恢复只能通过手动重置（见 resetSyncState）。
          _log(
            '同步身份与云端不一致，已暂停同步，本机数据与待上传修改保留 event=identity_halted generation=$generation',
          );
          unawaited(_updateState(generation, userId));
          return;
        }
        unawaited(_updateState(generation, userId));
        // 循环失败时已提交的分页同样需要刷新界面，因此在任何结束状态都整理一次。
        if (status.phase != SyncPhase.syncing &&
            status.phase != SyncPhase.stopped) {
          unawaited(_settleAndPrepare(generation, userId));
        }
      });
      if (_shouldRun) {
        await _queueAudioProgress();
        if (!_isCurrent(generation, userId) || !_shouldRun) return;
        await _uploadFavoritesBeforeBootstrap(client);
        if (!_isCurrent(generation, userId) || !_shouldRun) return;
        _startPolling();
        await manager.start(
          client.scope,
          synchronizeLocal:
              client.firstSyncCompleted || client.initialSyncPlanJson != null,
        );
        if (_isCurrent(generation, userId) &&
            manager.status.phase == SyncPhase.idle) {
          await _settleAndPrepare(generation, userId);
        }
      }
    } catch (error, stackTrace) {
      _report(error, stackTrace, generation, userId);
    }
  }

  /// 前台兜底轮询间隔。用户很少同时在多台设备上学习，切换设备时由启动、回到前台和
  /// 窗口重新获得焦点触发同步，轮询只兜底长时间停留在前台的情况。
  static const _pollInterval = Duration(minutes: 5);

  /// 窗口重新获得焦点时补同步的最短间隔，避免桌面端频繁切换窗口时反复请求。
  static const _refocusSyncInterval = Duration(minutes: 1);

  void _startPolling() {
    _poll?.cancel();
    _poll = Timer.periodic(_pollInterval, (_) {
      unawaited(requestSync(reason: 'poll', uploadDeferred: false));
    });
  }

  Future<void> setForeground(bool foreground) async {
    if (_disposed) return;
    if (_foreground == foreground) {
      // 桌面端窗口失去焦点只是 inactive，不算进入后台；重新获得焦点时补一次同步，
      // 从其它设备切回来能看到最新数据。
      if (foreground) await _syncOnRefocus();
      return;
    }
    _foreground = foreground;
    _log('前后台变化 event=foreground_changed foreground=$foreground');
    await _applyRunState();
  }

  Future<void> _syncOnRefocus() async {
    final last = _lastSyncStartedAt;
    if (last != null && clock.now().difference(last) < _refocusSyncInterval) {
      return;
    }
    await requestSync(reason: 'focus', uploadDeferred: false);
  }

  /// 远程配置开关；关闭时不请求同步、不提示首次选择，本地操作仍正常入队。
  ///
  /// 同步开关由远程配置、用户总开关和会员权益共同决定。关闭期间收藏照常入队，
  /// 学习时长与复习进度不入队，重新开启时要求再做一次会话对账补传。
  Future<void> setEnabled(bool enabled) async {
    if (_enabled == enabled || _disposed) return;
    _enabled = enabled;
    if (enabled) {
      _favoritesReconciled = false;
      _favoriteOutboxReconciled = false;
    }
    _log('同步开关变化 event=sync_enabled_changed enabled=$enabled');
    await _applyRunState();
  }

  /// 调整参与同步的内容。
  ///
  /// 会话随之重建，重建时关闭的类别移出首次计划（见 [_excludeDisabledEntities]）：
  /// 出站入口据此只写本机，同步不再拉取和投影该类实体，关闭前已入队的操作仍会发送。
  /// 重新开启的类别不在计划中，下一次同步只为该类单独拉取完整快照，并以合并方式补录
  /// 本机数据（与升级新增实体相同）；其它类别的基线和 Cursor 不受影响。
  Future<void> setCategories(Set<UserSyncCategory> categories) async {
    if (_disposed) return;
    final next = Set<UserSyncCategory>.unmodifiable(categories);
    if (next.length == _categories.length && next.containsAll(_categories)) {
      return;
    }
    _log(
      '同步内容变化 event=sync_categories_changed from=${_categoryNames(_categories)} to=${_categoryNames(next)}',
    );
    _categories = next;
    final userId = _userId;
    final generation = _generation;
    if (userId == null || _loggingOut) return;
    try {
      _poll?.cancel();
      _poll = null;
      await _manager?.stopAndWait();
      await _settling;
      if (!_isCurrent(generation, userId)) return;
      await _restartSession(userId);
    } catch (error, stackTrace) {
      _report(error, stackTrace, generation, userId);
    }
  }

  /// 计划只保留开启类别的实体。关闭的类别不在 Pull 声明中，若仍留在计划里，出站入口和
  /// 会话对账会继续为它入队，而这些操作的结果永远不会经 Pull 写回基线，每次回到前台都
  /// 重复上传同一批数据。早于类别开关的旧计划、未登录时关闭的类别都在会话建立时收敛。
  Future<SyncClientState> _excludeDisabledEntities(
    SyncClientState client,
    int generation,
    String userId,
  ) async {
    final planJson = client.initialSyncPlanJson;
    if (planJson == null) return client;
    final plan = InitialSyncPlan.decode(planJson);
    final disabledTypes = {
      for (final category in UserSyncCategory.values.toSet().difference(
        _categories,
      ))
        ...category.entityTypes,
    };
    final excluded = plan.excludeEntities(disabledTypes);
    if (excluded.entityTypes.length == plan.entityTypes.length) return client;
    await _repository.inSession(
      () => _isCurrent(generation, userId),
      () => _repository.saveInitialPlan(client.scope, excluded.encode()),
    );
    _log(
      '已停止同步的实体移出计划 event=entities_excluded count=${plan.entityTypes.length - excluded.entityTypes.length}',
    );
    return _repository.requireClient(client.scope);
  }

  /// 旧版本建立的基线缺少本版本新支持的音频来源（见 [InitialSyncPlan.audioSources]）：
  /// 要求重新 Bootstrap，并在同一事务把计划标记为已覆盖。
  ///
  /// 尚未完成首次选择时没有计划可标记，记入 [_baselineFromEarlierSession]，选择时再重建。
  Future<SyncClientState> _rebuildOutdatedBaseline(
    SyncClientState client,
    int generation,
    String userId,
  ) async {
    final planJson = client.initialSyncPlanJson;
    final plan = switch (planJson) {
      final json? => InitialSyncPlan.decode(json),
      null when client.firstSyncCompleted => InitialSyncPlan.legacy,
      null => null,
    };
    _baselineFromEarlierSession = plan == null && client.bootstrapCompleted;
    if (plan == null || plan.coversAudioSources) return client;
    await _repository.inSession(
      () => _isCurrent(generation, userId),
      () async {
        await _repository.requireBootstrap(client.scope);
        await _repository.saveInitialPlan(
          client.scope,
          plan.withCurrentAudioSources().encode(),
        );
      },
    );
    _log(
      '基线缺少新支持的音频来源，将重新拉取 event=baseline_outdated '
      'from=${plan.audioSources.length} to=${syncedAudioSources.length}',
    );
    return _repository.requireClient(client.scope);
  }

  static String _categoryNames(Set<UserSyncCategory> categories) =>
      (categories.map((category) => category.name).toList()..sort()).join(',');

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
      await _queueAudioProgress();
      if (!_isCurrent(generation, userId) || !_shouldRun) return;
      _startPolling();
      final client = await _repository.requireClient(scope);
      if (!_isCurrent(generation, userId) || !_shouldRun) return;
      await _reconcileFavoriteOutbox(client);
      await _uploadFavoritesBeforeBootstrap(client);
      if (!_isCurrent(generation, userId) || !_shouldRun) return;
      if (manager.status.phase
          case SyncPhase.stopped || SyncPhase.authenticationRequired) {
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
  ///
  /// [uploadDeferred] 为假的自动触发（轮询、窗口重新获得焦点）不为学习时长与学习进度单独推送，
  /// 它们在学习结束、回到前台或随其它操作一起批量上传。
  Future<void> requestSync({
    String reason = 'manual',
    bool uploadDeferred = true,
  }) async {
    if (!_shouldRun || _disposed || _loggingOut) return;
    final manager = _manager;
    if (manager == null) {
      await onSessionChanged(_currentUserId());
      return;
    }
    await _queueAudioProgress();
    await manager.requestSync(reason: reason, uploadDeferred: uploadDeferred);
    final userId = _userId;
    if (userId != null && manager.status.phase == SyncPhase.idle) {
      await _settleAndPrepare(_generation, userId);
    }
  }

  /// 清除当前账号在本机的同步身份与待传状态，保留本机资料并重新初始化同步。
  Future<void> resetSyncState({String? expectedUserId}) async {
    final userId = _requireUser();
    final generation = _generation;
    if (expectedUserId != null && userId != expectedUserId) {
      throw StateError('重置同步状态时登录身份已变化');
    }
    if (_resettingSyncState) throw StateError('同步状态正在重置');

    _resettingSyncState = true;
    try {
      _log('开发者手动重置同步状态 event=manual_reset');
      _poll?.cancel();
      _poll = null;
      await _manager?.stopAndWait();
      await _settling;
      if (!_isCurrent(generation, userId)) {
        throw StateError('重置同步状态时登录身份已变化');
      }
      await _repository.inSession(
        () => _isCurrent(generation, userId),
        () async {
          await _repository.deleteSyncState(userId: userId);
          await _collections.releaseSyncOwnership(userId: userId);
          for (final source in _keyedSubscriptions) {
            await source.releaseOwnership(userId: userId);
          }
        },
      );
      if (!_isCurrent(generation, userId)) {
        throw StateError('重置同步状态时登录身份已变化');
      }
      await _restartSession(userId);
    } finally {
      _resettingSyncState = false;
    }
  }

  Future<void> _updateState(int generation, String userId) async {
    final scope = _scope;
    try {
      if (scope == null || !_isCurrent(generation, userId)) return;
      final client = await _repository.requireClient(scope);
      final pending = await _repository.pendingMutations(scope);
      final automatic = await _automaticInitialStrategy(client);
      if (!_isCurrent(generation, userId) ||
          _scope?.clientId != scope.clientId) {
        return;
      }
      _publish(
        UserSyncState(
          userId: userId,
          phase: _manager?.status.phase ?? SyncPhase.stopped,
          // 只有同步已启用、Bootstrap 已完成、首次同步尚未完成且没有保存计划，
          // 并且下方规则无法自动选出策略时，才进入待用户选择状态。
          awaitingChoice:
              _enabled &&
              automatic == null &&
              client.bootstrapCompleted &&
              !client.firstSyncCompleted &&
              client.initialSyncPlanJson == null,
          initialChoiceDeferred: client.initialChoiceDeferred,
          hasCloudHistory: client.pullCursor > 0,
          isInitializing:
              !client.firstSyncCompleted && client.initialSyncPlanJson != null,
          pendingCount: pending.length,
          lastSuccess: client.lastSuccessfulSyncAt,
          error: _manager?.status.error,
        ),
      );
    } catch (error, stackTrace) {
      if (_scope?.clientId != scope?.clientId) return;
      _report(error, stackTrace, generation, userId);
    }
  }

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
      final records = await _repository.authoritativeRecords(scope!);
      if ((await _repository.pendingMutations(scope!)).isNotEmpty) {
        final previous = scope!.clientId;
        scope = await _repository.renewClient(scope!, discardSent: false);
        // 旧身份尚未保存首次计划，从未上传学习时长，整体归入新身份。
        await _studyTimeOutbox?.renameOwner(
          from: previous,
          to: scope!.clientId,
        );
      }
      final planners = _entityPlanners;
      for (final entityType in initialSyncOrder(planners.keys)) {
        final summary = await planners[entityType]!(
          scope!,
          strategy,
          records,
          isUpgrade: false,
        );
        if (summary != null) choiceSummary = '$choiceSummary $summary'.trim();
      }
      await _repository.saveInitialPlan(
        scope!,
        InitialSyncPlan(
          strategy: strategy,
          entityTypes: planners.keys.toSet(),
        ).encode(),
      );
      if (_baselineFromEarlierSession) {
        await _repository.requireBootstrap(scope!);
      }
    });
    _baselineFromEarlierSession = false;
    if (!_isCurrent(generation, userId)) return;
    _scope = scope;
    _localChanges.add('initial_choice');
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

  /// 用户推迟首次同步时保持待处理状态，同时关闭后续自动弹窗。
  Future<void> deferInitialChoice({String? expectedUserId}) async {
    final userId = _requireUser();
    if (expectedUserId != null && userId != expectedUserId) {
      throw StateError('推迟首次同步选择时登录身份已变化');
    }
    final generation = _generation;
    final scope = _scope;
    if (scope == null) throw StateError('云端检查尚未完成');
    await _repository.inSession(() => _isCurrent(generation, userId), () async {
      final client = await _repository.requireClient(scope);
      if (!client.bootstrapCompleted ||
          client.firstSyncCompleted ||
          client.initialSyncPlanJson != null) {
        return;
      }
      await _repository.deferInitialChoice(scope);
    });
    if (!_isCurrent(generation, userId)) return;
    _log('首次同步提示已推迟 event=initial_choice_deferred');
    await _updateState(generation, userId);
  }

  Future<void> _settleAndPrepare(int generation, String userId) async {
    await _settle(generation, userId);
    if (!_isCurrent(generation, userId) || !_shouldRun) return;
    if (_autoPreparingGeneration == generation) {
      await _autoPreparation;
      return;
    }
    final scope = _scope;
    if (scope == null || _manager?.status.phase != SyncPhase.idle) return;
    _autoPreparingGeneration = generation;
    _autoPreparation = _prepareAutomatically(generation, userId, scope);
    await _autoPreparation;
  }

  Future<void> _prepareAutomatically(
    int generation,
    String userId,
    SyncScope scope,
  ) async {
    try {
      final client = await _repository.requireClient(scope);
      if (!_isCurrent(generation, userId) ||
          !client.bootstrapCompleted ||
          client.firstSyncCompleted ||
          client.initialSyncPlanJson != null) {
        return;
      }
      final strategy = await _automaticInitialStrategy(client);
      if (strategy != null && _shouldRun && _isCurrent(generation, userId)) {
        await chooseInitialStrategy(strategy, expectedUserId: userId);
      }
    } catch (error, stackTrace) {
      _report(error, stackTrace, generation, userId);
    } finally {
      if (_autoPreparingGeneration == generation) {
        _autoPreparingGeneration = null;
        _autoPreparation = null;
      }
    }
  }

  /// 能否安全自动选择首次同步策略；返回 null 时由用户选择。
  ///
  /// 任一端没有数据时三种策略没有取舍可言，自动合并：云端无历史时上传本机数据，本机
  /// 没有可同步的数据时下载云端数据。使用合并而不是以云端为准，检查之后新增的本机数据
  /// 也不会被清除。两端都有数据时必须询问；数量相同不代表集合相同，不作为判断依据。
  Future<InitialSyncStrategy?> _automaticInitialStrategy(
    SyncClientState client,
  ) async {
    if (client.pullCursor == 0) return InitialSyncStrategy.merge;
    if (!client.bootstrapCompleted ||
        client.firstSyncCompleted ||
        client.initialSyncPlanJson != null ||
        // 用户主动推迟过，由用户自己启动。
        client.initialChoiceDeferred ||
        await _hasLocalDataSubjectToChoice(client.scope)) {
      return null;
    }
    return InitialSyncStrategy.merge;
  }

  /// 本机是否有受首次策略影响的数据：订阅、可同步的收藏，以及选择前已入队的操作。
  /// 学习时长与学习进度不随策略取舍，总是合并。
  Future<bool> _hasLocalDataSubjectToChoice(SyncScope scope) async {
    if ((await _repository.pendingMutations(scope)).isNotEmpty) return true;
    final active = _activeEntityTypes;
    if (active.contains(_communityEntityType) &&
        (await _collections.subscriptions(
          scope.userId,
          includeLegacy: true,
        )).isNotEmpty) {
      return true;
    }
    for (final source in _keyedSubscriptions) {
      if (!active.contains(source.entityType)) continue;
      final rows = await source.subscriptions(
        scope.userId,
        includeLegacy: true,
      );
      if (rows.any((row) => source.syncKeyOf(row) != null)) return true;
    }
    final favorites = _favorites;
    return favorites != null &&
        (await favorites.syncableLocalItems()).any(
          (item) => active.contains(item.entityType),
        );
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
      final hasSyncChanges =
          cycle == null || cycle != _settledCycle || _localChanges.isNotEmpty;
      if (!hasSyncChanges && !_materialsRefreshed) return;
      _materialsRefreshed = false;
      _settledCycle = cycle;
      final scope = _scope!;
      var client = await _repository.requireClient(scope);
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
          if (!_isCurrent(generation, userId)) return;
          client = await _repository.requireClient(scope);
          _log('首次同步已确认 event=first_sync_completed');
        }
      }
      if (!_isCurrent(generation, userId)) return;
      if (!_favoritesReconciled && client.firstSyncCompleted) {
        // 只对账计划中的实体；未纳入计划的类别（用户关闭或尚待补录）只写本机。
        final planned = InitialSyncPlan.decode(client.initialSyncPlanJson!)
            .entityTypes;
        await _reconcileFavoriteOutbox(client);
        if (planned.contains(favoriteReviewEntityType)) {
          await _favoriteReviewSync?.reconcile(scope);
        }
        final studyTimeSync = _studyTimeSync;
        if (studyTimeSync != null &&
            planned.containsAll(UserSyncCategory.studyTime.entityTypes)) {
          await _repository.inSession(
            () => _isCurrent(generation, userId),
            () => studyTimeSync.reconcile(scope),
          );
        }
        if (!_isCurrent(generation, userId)) return;
        _favoritesReconciled = true;
        // 对账在同步循环结束后进行，补传的操作不属于刚结束的这一轮；立即请求下一轮，
        // 不等定时轮询。
        final pending = await _repository.pendingMutations(scope);
        if (!_isCurrent(generation, userId)) return;
        _log(
          '会话对账完成 event=session_reconciled cycle=$cycle pending=${pending.length}',
        );
        if (pending.isNotEmpty) {
          unawaited(requestSync(reason: 'reconcile'));
        }
      }
      // 先于进度：进度会为网盘文件写入占位条目，收藏须先随占位条目写入（见
      // FavoriteSyncRepository.ensureLocalAudio）。
      // 首次选择前没有计划，云端收藏不写入本机。
      if (_plansAllFavorites(client)) {
        await _reprojectFavorites(generation, userId, scope);
      }
      await _backfillFavoriteTexts(generation, userId);
      final audio = _audioProgress;
      if (audio != null && client.firstSyncCompleted) {
        await _repository.inSession(
          () => _isCurrent(generation, userId),
          () async {
            await audio.projectNewMaterials(scope);
          },
        );
      }
      if (audio?.changed == true) _localChanges.add('audio_progress');
      audio?.changed = false;
      final sources = (_localChanges.toList()..sort()).join(',');
      _localChanges.clear();
      await _applyFavoriteSchedules();
      if (sources.isNotEmpty) {
        await _collections.cleanupRemovedFiles();
        if (!_isCurrent(generation, userId)) return;
        _log('本地数据已变化，刷新列表 event=local_refresh cycle=$cycle sources=$sources');
        await _refreshLocal();
      }
      await _updateState(generation, userId);
      // 仅由内容补全触发的整理不再请求内容，避免补全失败时循环请求。
      if (!hasSyncChanges) return;
      // 同步失败（离线、限流等）时内容请求同样会失败，等下次成功循环再补全。
      if (!_foreground ||
          !_isCurrent(generation, userId) ||
          (_manager != null && _manager!.status.phase != SyncPhase.idle)) {
        return;
      }
      for (final refresh in [?_refreshPodcasts, ?_refreshCloudDrives]) {
        unawaited(_refreshMaterials(refresh, generation, userId));
      }
      // 详情补全失败由现有内容同步结果暴露，不阻止关系同步 Cursor。
      // 本地数据变化（含其它设备订阅的投影）只补全待补全的合集，不触发全量同步。
      final pendingIds = await _collections.pendingContentIds(userId);
      if (pendingIds.isEmpty) return;
      _log(
        '触发内容补全 event=content_refresh reason=${sources.isNotEmpty ? 'changed' : 'pending_content'} targets=${pendingIds.length}',
      );
      unawaited(
        _refreshMaterials(
          () => _refreshPendingContent(pendingIds),
          generation,
          userId,
        ),
      );
    } catch (error, stackTrace) {
      _report(error, stackTrace, generation, userId);
    }
  }

  /// 旧版本不记录同步暂停或退出登录期间的取消收藏，会话建立时补记一次。
  ///
  /// 不论同步是否暂停都在会话建立时进行，且先于任何 Pull：Pull 会按基线恢复没有待传
  /// 操作的收藏，之后就看不出用户取消过。
  Future<void> _recordLegacyFavoriteDeletes(
    SyncClientState client,
    int generation,
    String userId,
  ) async {
    final outbox = _favoriteOutbox;
    final planJson = client.initialSyncPlanJson;
    if (outbox == null || planJson == null) return;
    final plan = InitialSyncPlan.decode(planJson);
    if (plan.recordsPausedFavorites) return;
    await _repository.inSession(
      () => _isCurrent(generation, userId),
      () async {
        // 收藏不参与同步时云端保持不变，只标记已处理。
        if (_plansAllFavorites(client)) {
          await outbox.recordUnrecordedDeletes(client.scope);
        }
        await _repository.saveInitialPlan(
          client.scope,
          plan.withPausedFavoritesRecorded().encode(),
        );
      },
    );
  }

  /// 收藏出站对账先于同步开启后的第一次 Pull：只留在本机的收藏须先入队，投影才会跳过
  /// 它们，不被基线中同名收藏的记录覆盖。
  Future<void> _reconcileFavoriteOutbox(SyncClientState client) async {
    // 旧版本完成首次同步时未保存计划，计划在下一次同步循环中补建；届时由循环后的对账处理。
    if (_favoriteOutboxReconciled ||
        !client.firstSyncCompleted ||
        client.initialSyncPlanJson == null) {
      return;
    }
    if (_plansAllFavorites(client)) {
      await _favoriteOutbox?.reconcile(client.scope);
    }
    _favoriteOutboxReconciled = true;
  }

  /// 重建基线会按完整快照投影收藏。旧版本认为来源不可同步、只留在本机的收藏须先入队，
  /// 否则会被基线中同名收藏的删除记录清除。会话启动与恢复运行都可能触发重建，均须先调用。
  Future<void> _uploadFavoritesBeforeBootstrap(SyncClientState client) async {
    if (client.bootstrapCompleted || !_plansAllFavorites(client)) return;
    await _favoriteOutbox?.reconcile(client.scope);
  }

  bool _plansAllFavorites(SyncClientState client) {
    final planJson = client.initialSyncPlanJson;
    return planJson != null &&
        InitialSyncPlan.decode(planJson).entityTypes.containsAll(const {
          favoriteSentenceEntityType,
          favoriteWordEntityType,
          favoriteSenseGroupEntityType,
        });
  }

  static const _communityEntityType = 'collection_subscription';

  /// 本机修改是否随同步入队：首次选择前照常入队（选择时以本机快照重建队列），
  /// 之后取决于首次计划是否纳入该实体，即用户是否开启了对应类别。
  Future<bool> _syncsEntity(String userId, String entityType) async {
    final planJson = (await _repository.findClient(userId))
        ?.initialSyncPlanJson;
    return planJson == null ||
        InitialSyncPlan.decode(planJson).entityTypes.contains(entityType);
  }

  /// 本机取消订阅会删除只属于该合集的音频，其收藏句随之级联删除；删除前在同一事务内
  /// 入队云端删除，其它设备同步移除。必须在订阅的入队之前调用：订阅入队的本地写入
  /// 回调内不能再入队（两者会分到同一个操作编号）。
  Future<void> _favoriteSentencesRemovedWithAudios(
    Set<String> audioItemIds,
  ) async {
    await _favoriteOutbox?.sentencesRemovedWithAudios(audioItemIds);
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
      if (!await _syncsEntity(userId, _communityEntityType)) {
        id = await _collections.createSubscription(
          userId: userId,
          remoteId: remoteId,
          metadata: metadata,
          localOnly: true,
        );
        _log('社区合集同步已关闭，订阅只保存在本机 event=subscribe_local_only');
        return;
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
    _requestSubscriptionContent(id);
    return id;
  }

  /// 补全合集内容，完成后立即整理一次：收藏与进度可能先于素材到达，不能等到下一轮同步才显示。
  Future<void> _refreshMaterials(
    Future<void> Function() refresh,
    int generation,
    String userId,
  ) async {
    try {
      await refresh();
    } catch (error, stackTrace) {
      if (_isCurrent(generation, userId)) {
        _log(
          '合集内容补全失败 event=content_refresh_failed '
          'errorType=${error.runtimeType}\n$stackTrace',
        );
      }
    }
    // 部分合集可能已补全，失败时同样整理。
    if (!_isCurrent(generation, userId)) return;
    _materialsRefreshed = true;
    await _settle(generation, userId);
  }

  /// 逐个补全待补全的合集，每个都走单合集同步，不会触发全量扫描。
  Future<void> _refreshPendingContent(List<String> localCollectionIds) async {
    for (final localCollectionId in localCollectionIds) {
      await _refreshContent(localCollectionId);
    }
  }

  /// 加入订阅后只补全这一个合集。全量同步可能已在途且快照早于本次加入，
  /// 复用它会漏掉新合集，因此不走 syncAll；后台时交给回前台后的待补全重试。
  void _requestSubscriptionContent(String localCollectionId) {
    if (!_foreground) {
      _log('订阅已保存，回到前台后补全资料 event=subscribe_content_deferred');
      return;
    }
    _log('订阅后补全该合集资料 event=subscribe_content_requested');
    final userId = _userId;
    if (userId == null) return;
    unawaited(
      _refreshMaterials(
        () => _refreshContent(localCollectionId),
        _generation,
        userId,
      ),
    );
  }

  /// 取消订阅：本地事务写入即完成，云端推送在后台进行。重复取消同一合集是幂等的。
  Future<void> unsubscribe(String localId) async {
    final userId = _requireUser();
    final generation = _generation;
    final stopwatch = Stopwatch()..start();
    final client = await _repository.getOrCreateClient(userId);
    final bool removed;
    try {
      removed = await _repository.inSession(
        () => _isCurrent(generation, userId),
        () async {
          final local = await _collections.getById(localId);
          if (local == null) {
            // 上一次取消已经移除本地合集（例如界面未及时刷新时重复点击），无需再处理。
            _log('取消的合集已不存在，忽略重复取消 event=unsubscribe_already_removed');
            return false;
          }
          if (local.source != 'community' ||
              local.remoteId == null ||
              local.syncOwnerUserId != null &&
                  local.syncOwnerUserId != userId) {
            throw StateError('社区订阅不存在或属于其它账号');
          }
          await _favoriteSentencesRemovedWithAudios(
            await _collections.audioIdsRemovedWith(localId),
          );
          if (local.syncOwnerUserId == null) {
            // 仅本机合集（首次同步前的旧订阅或未能同步的订阅）不在云端，直接删除本机资料。
            await _collections.removeDatabase(localId);
            _log('移除仅本机合集，不生成云端取消 event=local_only_removed');
            return true;
          }
          if (!await _syncsEntity(userId, _communityEntityType)) {
            // 社区合集同步已关闭：只移除本机，重新开启时按合并补录。
            await _collections.removeDatabase(localId);
            _log('社区合集同步已关闭，只移除本机订阅 event=unsubscribe_local_only');
            return true;
          }
          final baseline = (await _repository.authoritativeRecords(
            client.scope,
          )).where((record) => record.naturalKey == local.remoteId).firstOrNull;
          await _enqueue(
            client.scope,
            local.remoteId!,
            false,
            baseline?.serverVersion,
            () => _collections.removeDatabase(localId),
          );
          return true;
        },
      );
    } catch (error) {
      _log(
        '取消订阅事务未提交 event=unsubscribe_rolled_back '
        'errorType=${error.runtimeType} elapsedMs=${stopwatch.elapsedMilliseconds}',
      );
      rethrow;
    }
    if (!removed) return;
    _log(
      '取消订阅本地提交 event=unsubscribe_committed elapsedMs=${stopwatch.elapsedMilliseconds}',
    );
    await _refreshLocal();
    _log(
      '取消订阅列表已刷新 event=unsubscribe_refreshed elapsedMs=${stopwatch.elapsedMilliseconds}',
    );
    unawaited(_updateState(generation, userId));
    unawaited(requestSync(reason: 'local_change'));
    await _collections.cleanupRemovedFiles();
    _log(
      '取消订阅文件清理完成 event=unsubscribe_cleanup_done elapsedMs=${stopwatch.elapsedMilliseconds}',
    );
  }

  Future<String> _planCommunity(
    SyncScope scope,
    InitialSyncStrategy strategy,
    List<SyncAuthoritativeRecord> records, {
    required bool isUpgrade,
  }) async {
    // 重新开启社区合集同步属于补录：两端合并，不删除任一端的订阅。
    if (isUpgrade) strategy = InitialSyncStrategy.merge;
    final userId = scope.userId;
    final locals = await _collections.subscriptions(
      userId,
      includeLegacy: true,
    );
    final local = locals.map((row) => row.remoteId).whereType<String>().toSet();
    final baseline = records.where(
      (record) => record.entityType == 'collection_subscription',
    );
    final cloud = {
      for (final record in baseline)
        if (!record.deleted) record.naturalKey,
    };
    final target = initialSubscriptionTarget(strategy, local, cloud);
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
        scope,
        key,
        synced.contains(key),
        record?.serverVersion,
        () async {},
      );
    }
    await _collections.projectSubscriptions(userId, synced);
    return 'local=${local.length} cloud=${cloud.length} uploads=$uploads cancels=$cancels localOnly=${localOnly.length} claimed=$claimed';
  }

  /// 播客与网盘订阅的投影入口；投影与解除归属都校验会话仍属当前账号。
  SyncEntityHandler _keyedSubscriptionHandler(
    KeyedSubscriptionRepository source,
    int generation,
    String userId,
  ) {
    void ensureCurrent() {
      if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
    }

    Future<void> write(SyncScope scope, Set<String> keys) async {
      ensureCurrent();
      if (await source.project(scope.userId, keys)) _localChanges.add('feeds');
      ensureCurrent();
    }

    Future<void> detach(SyncScope scope, String key) async {
      ensureCurrent();
      if (await source.detach(scope.userId, key)) _localChanges.add('feeds');
    }

    return switch (source) {
      PodcastSubscriptionRepository() => PodcastSubscriptionSyncHandler(
        write,
        detach,
      ),
      CloudDriveSubscriptionRepository() => CloudDriveSubscriptionSyncHandler(
        write,
        detach,
      ),
      _ => throw StateError('未知订阅来源：${source.source}'),
    };
  }

  Future<String?> _planKeyed(
    KeyedSubscriptionRepository source,
    SyncScope scope,
    InitialSyncStrategy strategy,
    List<SyncAuthoritativeRecord> records, {
    required bool isUpgrade,
  }) async {
    final pendingKeys = isUpgrade
        ? {
            for (final entry in await _repository.pendingMutations(scope))
              if (entry.mutation.entityType == source.entityType)
                entry.mutation.naturalKey,
          }
        : const <String>{};
    final local = <String>{};
    for (final row in await source.subscriptions(
      scope.userId,
      includeLegacy: true,
    )) {
      final key = source.syncKeyOf(row);
      if (key == null || pendingKeys.contains(key) || !local.add(key)) {
        continue;
      }
      if (!isUpgrade) await source.setOwner(row.id, scope.userId);
    }
    final baseline = {
      for (final record in records)
        if (record.entityType == source.entityType) record.naturalKey: record,
    };
    final cloud = {
      for (final record in baseline.values)
        if (!record.deleted) record.naturalKey,
    };
    final target = isUpgrade
        ? {...local, ...cloud}
        : initialSubscriptionTarget(strategy, local, cloud);
    for (final key in {...target, ...cloud}) {
      if (target.contains(key) == cloud.contains(key)) continue;
      await _enqueueKeyed(
        source,
        scope,
        key,
        target.contains(key),
        baseline[key]?.serverVersion,
        () async {},
      );
    }
    if (!isUpgrade) await source.project(scope.userId, target);
    return null;
  }

  /// 收藏的三个实体注册到同一套同步核心，每个实体只规划自己的类型。
  List<(SyncEntityHandler, _InitialEntityPlanner)> _favoriteRegistrations(
    int generation,
    String userId,
    FavoriteSyncRepository favorites,
  ) {
    Future<void> project(
      SyncScope scope,
      List<SyncAuthoritativeRecord> records,
    ) async {
      if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
      // 本机仍有未确认的同一收藏操作时不接收远端投影：该操作推送后会成为云端结果。
      // 否则远端内容会覆盖本机待上传的内容，两端最终不一致。
      final pending = {
        for (final entry in await _repository.pendingMutations(scope))
          (entry.mutation.entityType, entry.mutation.naturalKey),
      };
      _recordFavoriteProjections(
        await favorites.projectRecords([
          for (final record in records)
            if (!pending.contains((record.entityType, record.naturalKey)))
              record,
        ]),
      );
    }

    Future<void> restore(String entityType, String naturalKey) async {
      if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
      _recordFavoriteProjections([
        await favorites.restoreLocal(entityType, naturalKey),
      ]);
    }

    return [
      for (final entityType in const [
        favoriteSentenceEntityType,
        favoriteWordEntityType,
        favoriteSenseGroupEntityType,
      ])
        (
          FavoriteSyncHandler(
            entityType: entityType,
            projectRecords: project,
            restoreLocal: restore,
          ),
          (
            SyncScope scope,
            InitialSyncStrategy strategy,
            List<SyncAuthoritativeRecord> records, {
            required bool isUpgrade,
          }) => _planFavorites(
            entityType,
            scope,
            strategy,
            records,
            isUpgrade: isUpgrade,
          ),
        ),
    ];
  }

  /// 记录收藏投影的本机变化与调度提示。
  void _recordFavoriteProjections(List<FavoriteProjection> projections) {
    for (final projection in projections) {
      if (projection.changesLocalData) _localChanges.add('favorites');
      final change = projection.scheduleChange;
      if (change != null) _favoriteScheduleHints.add(change);
    }
  }

  /// 收藏的首次选择与补录，只处理 [entityType] 这一类收藏。
  ///
  /// 收藏跟随首次选择的策略：合并与补录上传本机独有的收藏；以云端为准时本机独有的收藏软删除；
  /// 以本机为准时云端独有的收藏改为删除。仅本机收藏（音频不可同步）不参与比较。
  Future<String?> _planFavorites(
    String entityType,
    SyncScope scope,
    InitialSyncStrategy strategy,
    List<SyncAuthoritativeRecord> records, {
    required bool isUpgrade,
  }) async {
    final favorites = _favorites;
    final outbox = _favoriteOutbox;
    if (favorites == null || outbox == null) return null;
    final local = {
      for (final item in await favorites.syncableLocalItems())
        if (item.entityType == entityType) item.naturalKey: item,
    };
    final cloudLive = {
      for (final record in records)
        if (record.entityType == entityType && !record.deleted)
          record.naturalKey: record,
    };
    for (final entry in local.entries) {
      if (cloudLive.containsKey(entry.key)) continue;
      if (!isUpgrade && strategy == InitialSyncStrategy.cloud) {
        _recordFavoriteProjections([
          await favorites.projectRecord(
            _favoriteDeletedRecord(entityType, entry.key),
          ),
        ]);
        continue;
      }
      await outbox.enqueueUpsert(
        scope,
        entityType,
        entry.key,
        entry.value.data,
      );
    }
    if (isUpgrade) return null;
    if (strategy == InitialSyncStrategy.local) {
      for (final naturalKey in cloudLive.keys) {
        if (!local.containsKey(naturalKey)) {
          await outbox.enqueueDelete(scope, entityType, naturalKey);
        }
      }
    } else {
      _recordFavoriteProjections(
        await favorites.projectRecords(cloudLive.values.toList()),
      );
    }
    return null;
  }

  SyncAuthoritativeRecord _favoriteDeletedRecord(
    String entityType,
    String naturalKey,
  ) => SyncAuthoritativeRecord(
    entityType: entityType,
    naturalKey: naturalKey,
    entityId: null,
    serverVersion: 0,
    deleted: true,
    data: favoriteDeleteData(entityType, naturalKey),
  );

  /// 音频到达后补投影待挂载的收藏。
  Future<void> _reprojectFavorites(
    int generation,
    String userId,
    SyncScope scope,
  ) async {
    final favorites = _favorites;
    if (favorites == null) return;
    final records = (await _repository.authoritativeRecords(scope))
        .where((record) => isFavoriteEntityType(record.entityType))
        .toList();
    final projections = await _repository.inSession(
      () => _isCurrent(generation, userId),
      () => favorites.reprojectPending(records),
    );
    _recordFavoriteProjections(projections);
    if (projections.isNotEmpty) {
      _log(
        '待挂载收藏已补投影 event=favorites_reprojected count=${projections.length} '
        'changed=${projections.where((item) => item.changesLocalData).length}',
      );
    }
    final reviewSync = _favoriteReviewSync;
    if (reviewSync != null &&
        projections.any((projection) => projection.changesLocalData)) {
      // 收藏晚到：收藏投影后补投影其复习快照。
      await _repository.inSession(
        () => _isCurrent(generation, userId),
        () => reviewSync.reproject(scope),
      );
    }
  }

  /// 从本地字幕补全收藏的句子文字，在同步事务之外进行。
  Future<void> _backfillFavoriteTexts(int generation, String userId) async {
    final favorites = _favorites;
    if (favorites == null) return;
    final filled = await _repository.inSession(
      () => _isCurrent(generation, userId),
      favorites.backfillTexts,
    );
    if (filled > 0) _localChanges.add('favorite_texts');
  }

  /// 应用本轮收藏的调度提示。应用前由 [applyFavoriteScheduleChanges] 以本机数据为准判断。
  Future<void> _applyFavoriteSchedules() async {
    if (_favoriteScheduleHints.isEmpty) return;
    final changes = List<FavoriteScheduleChange>.of(_favoriteScheduleHints);
    _favoriteScheduleHints.clear();
    final apply = _favoriteSchedules;
    if (apply != null) await apply(changes);
  }

  Future<Set<String>> _prepareAddedEntities(
    int generation,
    String userId,
    SyncScope scope,
    bool complete,
  ) async {
    if (!_isCurrent(generation, userId)) throw StateError('同步账号已变化');
    final client = await _repository.requireClient(scope);
    final plan = client.initialSyncPlanJson == null
        ? const InitialSyncPlan(strategy: InitialSyncStrategy.merge)
        : InitialSyncPlan.decode(client.initialSyncPlanJson!);
    final missing = _entityPlanners.keys.toSet().difference(plan.entityTypes);
    if (!complete || missing.isEmpty) return missing;
    final records = await _repository.authoritativeRecords(scope);
    final planners = _entityPlanners;
    for (final entityType in initialSyncOrder(missing)) {
      final planner = planners[entityType];
      if (planner == null) throw StateError('同步实体缺少准备入口：$entityType');
      await planner(scope, plan.strategy, records, isUpgrade: true);
    }
    await _repository.saveInitialPlan(
      scope,
      plan.includeEntities(missing).encode(),
    );
    _log('新增同步实体已规划 event=entity_backfill_planned count=${missing.length}');
    return const {};
  }

  Future<SyncMutation> _enqueueKeyed(
    KeyedSubscriptionRepository source,
    SyncScope scope,
    String key,
    bool subscribed,
    int? version,
    Future<void> Function() writeLocal,
  ) => _repository.enqueue(
    scope: scope,
    entityType: source.entityType,
    naturalKey: key,
    action: subscribed ? 'subscribe' : 'unsubscribe',
    baseVersion: version,
    data: {source.keyField: key},
    writeLocal: (_) => writeLocal(),
  );

  /// 订阅播客：本机写入与入队同事务，后台同步。
  Future<void> subscribePodcast(Collection collection) =>
      _subscribeKeyed(_podcasts!, collection);

  /// 订阅网盘目录：本机写入与入队同事务，后台同步。
  Future<void> subscribeCloudDrive(Collection collection) =>
      _subscribeKeyed(_cloudDrives!, collection);

  /// 取消订阅播客或网盘合集，按合集来源选择对应的同步实体。
  Future<void> unsubscribeFeedCollection(String id) async {
    final row = await _collections.getById(id);
    if (row == null) return;
    final source = _keyedSubscriptions
        .where((source) => source.source == row.source)
        .firstOrNull;
    if (source == null) throw StateError('合集不是播客或网盘订阅');
    await _unsubscribeKeyed(source, id);
  }

  Future<void> _subscribeKeyed(
    KeyedSubscriptionRepository source,
    Collection collection,
  ) async {
    final key = source.syncKeyOfCollection(collection);
    final scope = _scope;
    final generation = _generation;
    final user = _currentUserId();
    // 与社区订阅一致：同步暂停时照常入队，恢复后发送；用户关闭合集同步时只写本机。
    final syncScope =
        key != null &&
            user != null &&
            scope?.userId == user &&
            await _syncsEntity(user, source.entityType)
        ? scope
        : null;
    await _repository.inSession(
      () =>
          !_disposed &&
          !_loggingOut &&
          generation == _generation &&
          user == _currentUserId(),
      () async {
        if (syncScope == null || key == null) {
          await source.insert(collection);
          return;
        }
        await _enqueueKeyed(
          source,
          syncScope,
          key,
          true,
          null,
          () => source.insert(collection, userId: syncScope.userId),
        );
      },
    );
    _log(
      '订阅已写入本机 event=feed_subscribed entityType=${source.entityType} '
      'synced=${syncScope != null} syncable=${key != null}',
    );
    await _refreshLocal();
    if (syncScope != null) {
      unawaited(requestSync(reason: 'local_feed_change'));
    }
  }

  Future<void> _unsubscribeKeyed(
    KeyedSubscriptionRepository source,
    String id,
  ) async {
    final scope = _scope;
    final generation = _generation;
    final user = _currentUserId();
    final removed = await _repository.inSession(
      () =>
          !_disposed &&
          !_loggingOut &&
          generation == _generation &&
          user == _currentUserId(),
      () async {
        final row = await source.getById(id);
        if (row == null) return null;
        if (row.source != source.source ||
            (row.syncOwnerUserId != null && row.syncOwnerUserId != user)) {
          throw StateError('订阅属于其它账号或来源');
        }
        await _favoriteSentencesRemovedWithAudios(
          await source.audioIdsRemovedWith(id),
        );
        final key = source.syncKeyOf(row);
        if (row.syncOwnerUserId == null ||
            key == null ||
            !await _syncsEntity(row.syncOwnerUserId!, source.entityType)) {
          await source.removeDatabase(id);
          return false;
        }
        final activeScope = scope != null && scope.userId == user
            ? scope
            : (await _repository.getOrCreateClient(user!)).scope;
        final baseline = (await _repository.authoritativeRecords(activeScope))
            .where(
              (record) =>
                  record.entityType == source.entityType &&
                  record.naturalKey == key,
            )
            .firstOrNull;
        await _enqueueKeyed(
          source,
          activeScope,
          key,
          false,
          baseline?.serverVersion,
          () => source.removeDatabase(id),
        );
        return true;
      },
    );
    if (removed == null) return;
    _log(
      '取消订阅本地提交 event=feed_unsubscribed entityType=${source.entityType} '
      'synced=$removed',
    );
    await _refreshLocal();
    await source.cleanupRemovedFiles();
    unawaited(requestSync(reason: 'local_feed_change'));
  }

  Future<void> _queueAudioProgress() async {
    final audio = _audioProgress;
    final scope = _scope;
    final generation = _generation;
    if (_enabled && audio != null && scope != null) {
      await _repository.inSession(
        () => _isCurrent(generation, scope.userId),
        () async {
          final client = await _repository.requireClient(scope);
          if (!client.firstSyncCompleted ||
              client.initialSyncPlanJson == null) {
            return;
          }
          final planned = InitialSyncPlan.decode(client.initialSyncPlanJson!)
              .entityTypes;
          final records = await _repository.authoritativeRecords(
            scope,
            entityTypes: AudioProgressSync.types,
          );
          for (final type in AudioProgressSync.types.where(planned.contains)) {
            await audio.reconcile(type, scope, records);
          }
        },
      );
    }
  }

  /// 当前账号待传操作数量（含首次选择前的操作），用于诊断与测试。
  Future<int> pendingCount() async {
    final userId = _userId;
    if (userId == null) return 0;
    final scope = _scope ?? (await _repository.getOrCreateClient(userId)).scope;
    await _queueAudioProgress();
    return (await _repository.pendingMutations(scope)).length;
  }

  /// 退出登录前需要提醒的未同步修改数量。
  ///
  /// 同步未运行（总开关关闭、非会员或远程关闭）或首次选择尚未保存时返回 0：这些修改
  /// 无法在退出前同步，保留在本机队列中，同一账号再次登录后继续同步。
  Future<int> unsyncedCountBeforeSignOut() async {
    final userId = _userId;
    if (userId == null || !_shouldRun) return 0;
    final client = await _repository.findClient(userId);
    if (client == null || client.initialSyncPlanJson == null) return 0;
    await _queueAudioProgress();
    return (await _repository.pendingMutations(client.scope)).length;
  }

  /// 主动退出登录：只清除登录凭证，本机数据、同步身份和待传队列全部保留。
  ///
  /// [syncFirst] 为真时先同步，仍有未同步修改则抛出并保留登录状态；为假时直接退出，
  /// 未同步修改留在本机，同一账号再次登录后继续上传。登录其它账号前会清空本机数据。
  Future<void> signOut({
    required bool syncFirst,
    required Future<void> Function() signOut,
    String? expectedUserId,
  }) async {
    if (_userId == null && !_loggingOut && !_disposed) {
      // 账号尚未绑定同步会话（例如登录了其它账号、等待确认清空本机数据）：只清除凭证。
      _log('退出未绑定同步的账号 event=sign_out_unbound');
      await signOut();
      return;
    }
    final userId = _requireUser();
    final generation = _generation;
    if (expectedUserId != null && userId != expectedUserId) {
      throw StateError('退出账号已变化');
    }
    final pending = await unsyncedCountBeforeSignOut();
    if (!_isCurrent(generation, userId)) throw StateError('退出期间登录身份已变化');
    _log('主动退出 event=sign_out syncFirst=$syncFirst pending=$pending');
    if (syncFirst && pending > 0) {
      await requestSync(reason: 'sign_out');
      if (!_isCurrent(generation, userId)) throw StateError('退出期间登录身份已变化');
      final remaining = await unsyncedCountBeforeSignOut();
      if (remaining > 0) {
        _log('退出前同步未完成，保留登录 event=sign_out_sync_incomplete pending=$remaining');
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
      _userId = null;
      _scope = null;
      _publish(const UserSyncState());
      _log('已退出登录，保留本机数据与同步状态 event=signed_out');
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
        error: error,
      ),
    );
  }

  /// 替换数据库（清空本机数据）前停止同步并等待在途事务结束；之后由 Provider 重建实例。
  Future<void> suspendForDatabaseReplacement() async {
    _log('替换数据库前停止同步 event=suspended_for_database_replacement');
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
