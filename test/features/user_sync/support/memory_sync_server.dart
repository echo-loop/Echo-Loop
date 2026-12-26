import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:echo_loop/features/user_sync/domain/sync_json.dart';

const collectionId = '11111111-1111-4111-8111-111111111111';
const otherCollectionId = '22222222-2222-4222-8222-222222222222';

Map<String, Object?> remoteRecord(
  int version, {
  bool deleted = false,
  String id = collectionId,
  String entityType = 'collection_subscription',
}) => {
  'entityType': entityType,
  'entityId': 'server-$id',
  'naturalKey': id,
  'operation': deleted ? 'delete' : 'upsert',
  'data': {_subscriptionKeyFields[entityType]!: id, 'serverVersion': version},
};

class _ServerRecord {
  _ServerRecord({this.version, this.entityType = 'collection_subscription'});
  final String entityType;

  /// null 表示测试直接设定状态，版本取当前全局 seq。
  int? version;
}

/// 拥有者行实体：整行替换，不接受删除（契约 §2.1）。
const _ownerRowEntityTypes = {'study_time_day', 'study_time_stage_day'};

/// 订阅实体及其业务数据中承载自然键的字段。
const _subscriptionKeyFields = {
  'collection_subscription': 'collectionId',
  'podcast_subscription': 'podcastKey',
  'cloud_drive_subscription': 'folderKey',
};

final _subscriptionEntityTypes = _subscriptionKeyFields.keys.toSet();

const _favoriteKeyFields = {
  'favorite_sentence': 'memorySubjectId',
  'favorite_word': 'word',
  'favorite_sense_group': 'phraseText',
};

const _favoriteKinds = {
  'sentence': 'favorite_sentence',
  'word': 'favorite_word',
  'sense_group': 'favorite_sense_group',
};

/// 收藏与学习进度实体的服务端记录：业务载荷与版本。
class _DataRecord {
  _DataRecord(this.payload, this.version);
  final Map<String, Object?> payload;
  final int version;
}

/// 规范化 JSON：键排序、无空白，独立于客户端实现，用于核对两端的排序规则。
String _canonical(Map<String, Object?> payload) {
  final keys = payload.keys.toList()..sort();
  return jsonEncode({for (final key in keys) key: payload[key]});
}

/// 模拟账号共享服务端，与后端同步协议语义一致：
/// 订阅是幂等的集合加入（不比较版本），取消订阅必须版本匹配；
/// Pull 只向产生变更的客户端返回来源 Mutation ID。
class MemoryServer implements SyncRemoteDataSource {
  final Map<String, int> committed = {};

  /// 变更日志；测试可直接追加不带来源的变更。
  final List<Map<String, Object?>> changes = [];
  final List<SyncMutation> sent = [];
  final List<String> calls = [];

  /// 每次 Push 的批次大小，按发送顺序记录。
  final List<int> pushBatches = [];
  final Map<String, _ServerRecord> _records = {};

  /// 收藏与学习进度实体，按（实体类型，自然键）索引。
  final Map<(String, String), _DataRecord> _data = {};

  /// 每次 Bootstrap 或 Pull 声明的实体类型（null 表示未限制类型）。
  final List<Set<String>?> declaredEntityTypes = [];

  /// 每次 Bootstrap（首页）声明的实体类型。
  final List<Set<String>?> bootstrapEntityTypes = [];

  /// 这些合集的订阅返回 COLLECTION_NOT_SUBSCRIBABLE（已下架）。
  final Set<String> unsubscribable = {};
  Object? failure;
  bool unknownEntity = false;
  bool expireAfterPush = false;
  int expiredPulls = 0;

  /// 所有订阅返回 COLLECTION_NOT_FOUND。
  bool reject = false;
  bool hideWatermark = false;
  bool failBeforeCommit = false;
  Future<void> Function()? onSecondBootstrapPage;
  int bootstrapBase = 0;
  void Function(SyncMutation)? beforePush;

  /// 全局 seq，也是 Pull Cursor 的上限。
  int version = 0;
  bool loseResponse = false;
  bool offline = false;
  bool failBootstrapPage = false;
  bool pagedBootstrap = false;
  Completer<void>? pullGate;

  /// 阻塞 Push 处理，模拟请求在途（例如进入后台时仍未返回）。
  Completer<void>? pushGate;
  int activePushes = 0;
  int maxActivePushes = 0;
  int? acknowledgementOverride;

  /// 默认合集的订阅状态；直接设置时版本取当前全局 seq。
  bool get subscribed => isSubscribed(collectionId);
  set subscribed(bool value) => _setRecord(
    collectionId,
    subscribe: value,
    entityType: 'collection_subscription',
  );

  bool isSubscribed(String id) => _records.containsKey(id);

  /// 订阅写入记录；取消订阅删除记录，与服务端物理删除一致，不保留墓碑。
  void _setRecord(
    String id, {
    required bool subscribe,
    required String entityType,
    int? version,
  }) {
    if (subscribe) {
      _records[id] = _ServerRecord(version: version, entityType: entityType);
    } else {
      _records.remove(id);
    }
  }

  /// 模拟其它客户端直接改变订阅（变更没有本机来源编号）。
  void applyRemote(
    String id, {
    required bool subscribe,
    String entityType = 'collection_subscription',
  }) {
    if (isSubscribed(id) == subscribe) return;
    version++;
    _setRecord(
      id,
      subscribe: subscribe,
      entityType: entityType,
      version: version,
    );
    changes.add({
      'seq': version,
      ...remoteRecord(
        version,
        deleted: !subscribe,
        id: id,
        entityType: entityType,
      ),
    });
  }

  int? _versionOf(String id) {
    final record = _records[id];
    if (record == null) return null;
    return record.version ?? version;
  }

  void checkNetwork() {
    final error = failure;
    if (error != null) throw error;
    if (offline) {
      throw DioException.connectionError(
        requestOptions: RequestOptions(),
        reason: '模拟离线',
      );
    }
  }

  @override
  Future<SyncBootstrapResponse> bootstrap({
    String? pageToken,
    int limit = 200,
    Set<String>? entityTypes,
    CancelToken? cancelToken,
  }) async {
    calls.add('bootstrap');
    declaredEntityTypes.add(entityTypes);
    checkNetwork();
    if (pageToken != null && failBootstrapPage) throw StateError('模拟第二页失败');
    if (pageToken == null) {
      bootstrapBase = version;
      bootstrapEntityTypes.add(entityTypes);
    }
    if (pageToken != null) await onSecondBootstrapPage?.call();
    return SyncBootstrapResponse.fromJson({
      'baseCursor': bootstrapBase,
      'items': pageToken == null
          ? [
              for (final MapEntry(key: id, value: record) in _records.entries)
                if (entityTypes == null ||
                    entityTypes.contains(record.entityType))
                  {
                    ...remoteRecord(
                      _versionOf(id)!,
                      id: id,
                      entityType: record.entityType,
                    ),
                    if (unknownEntity) 'entityType': 'future_entity',
                  },
              for (final MapEntry(key: (type, key), value: record)
                  in _data.entries)
                if (entityTypes == null || entityTypes.contains(type))
                  _dataRecord(type, key, record.payload, record.version),
            ]
          : [],
      'nextPageToken': pagedBootstrap && pageToken == null ? 'next' : null,
    });
  }

  @override
  Future<SyncPullResponse> pull({
    required String clientId,
    required int cursor,
    int limit = 100,
    Set<String>? entityTypes,
    CancelToken? cancelToken,
  }) async {
    calls.add('pull');
    declaredEntityTypes.add(entityTypes);
    checkNetwork();
    if (expiredPulls > 0) {
      expiredPulls--;
      throw const SyncApiException(
        statusCode: 410,
        code: 'SYNC_CURSOR_EXPIRED',
        message: '模拟过期',
      );
    }
    await pullGate?.future;
    // 未声明的实体类型不下发，但 Cursor 仍越过它们前进。
    final remaining = changes
        .where(
          (change) =>
              syncInteger(change['seq']) > cursor &&
              (entityTypes == null ||
                  entityTypes.contains(change['entityType'])),
        )
        .toList();
    final page = remaining.take(1).toList();
    final more = remaining.length > page.length;
    // 最后一页时 Cursor 前进到已扫描的最新变更（含未声明而跳过的类型）。
    final scanned = changes
        .map((change) => syncInteger(change['seq']))
        .where((seq) => seq > cursor)
        .fold<int>(cursor, (max, seq) => seq > max ? seq : max);
    final next = page.isEmpty
        ? version
        : more
        ? page.last['seq']
        : scanned;
    return SyncPullResponse.fromJson({
      'changes': [
        for (final change in page)
          {
            for (final MapEntry(:key, :value) in change.entries)
              if (key != 'originClientId') key: value,
            'originMutationId': change['originClientId'] == clientId
                ? change['originMutationId']
                : null,
          },
      ],
      'nextCursor': next,
      'hasMore': more,
      'serverLastMutationId': hideWatermark ? null : committed[clientId],
      'acknowledgedMutationId':
          !committed.containsKey(clientId) || hideWatermark
          ? null
          : acknowledgementOverride ?? (more ? null : committed[clientId]),
    });
  }

  Map<String, Object?> _apply(
    String clientId,
    SyncMutation mutation,
    bool subscribe,
  ) {
    final id = mutation.naturalKey;
    version++;
    _setRecord(
      id,
      subscribe: subscribe,
      entityType: mutation.entityType,
      version: version,
    );
    changes.add({
      'seq': version,
      ...remoteRecord(
        version,
        deleted: !subscribe,
        id: id,
        entityType: mutation.entityType,
      ),
      'originClientId': clientId,
      'originMutationId': mutation.mutationId,
    });
    return {
      'mutationId': mutation.mutationId,
      'status': 'applied',
      'naturalKey': id,
      'entityId': 'server-$id',
      'serverVersion': version,
    };
  }

  Map<String, Object?> _process(String clientId, SyncMutation mutation) {
    if (!_subscriptionEntityTypes.contains(mutation.entityType)) {
      return _processData(clientId, mutation);
    }
    final id = mutation.naturalKey;
    final subscribe = mutation.action == 'subscribe';
    final current = _versionOf(id);
    if (subscribe == isSubscribed(id)) {
      return {
        'mutationId': mutation.mutationId,
        'status': 'noop',
        'naturalKey': id,
        'entityId': current == null ? null : 'server-$id',
        'serverVersion': current,
      };
    }
    if (subscribe) {
      if (reject || unsubscribable.contains(id)) {
        return {
          'mutationId': mutation.mutationId,
          'status': 'rejected',
          'naturalKey': id,
          'code': reject
              ? 'COLLECTION_NOT_FOUND'
              : 'COLLECTION_NOT_SUBSCRIBABLE',
          'message': '模拟不可订阅',
        };
      }
      // 订阅不比较基础版本。
      return _apply(clientId, mutation, true);
    }
    if (mutation.baseVersion != current) {
      return {
        'mutationId': mutation.mutationId,
        'status': 'conflict',
        'naturalKey': id,
        'entityId': 'server-$id',
        'currentState': 'subscribed',
        'currentServerVersion': current,
      };
    }
    return _apply(clientId, mutation, false);
  }

  /// 服务端当前的业务载荷（不含版本）；不存在时为 null。
  Map<String, Object?>? dataOf(String entityType, String naturalKey) =>
      _data[(entityType, naturalKey)]?.payload;

  /// 某类实体当前的全部自然键。
  Set<String> keysOf(String entityType) => {
    for (final (type, key) in _data.keys)
      if (type == entityType) key,
  };

  /// 模拟其它客户端直接写入（变更没有本机来源编号）。
  void applyRemoteData(
    String entityType,
    String naturalKey,
    Map<String, Object?>? payload,
  ) {
    if (payload == null) {
      _deleteData(entityType, naturalKey, origin: null);
    } else {
      _writeData(entityType, naturalKey, payload, origin: null);
    }
  }

  Map<String, Object?> _dataRecord(
    String entityType,
    String naturalKey,
    Map<String, Object?> payload,
    int version, {
    bool deleted = false,
  }) => {
    'entityType': entityType,
    'entityId': 'server-$entityType-$naturalKey',
    'naturalKey': naturalKey,
    'operation': deleted ? 'delete' : 'upsert',
    'data': {...payload, 'serverVersion': version},
  };

  int _writeData(
    String entityType,
    String naturalKey,
    Map<String, Object?> payload, {
    required (String, int)? origin,
  }) {
    version++;
    _data[(entityType, naturalKey)] = _DataRecord(
      Map.unmodifiable(payload),
      version,
    );
    changes.add({
      'seq': version,
      ..._dataRecord(entityType, naturalKey, payload, version),
      if (origin != null) 'originClientId': origin.$1,
      if (origin != null) 'originMutationId': origin.$2,
    });
    return version;
  }

  int _deleteData(
    String entityType,
    String naturalKey, {
    required (String, int)? origin,
  }) {
    _data.remove((entityType, naturalKey));
    final deletedVersion = ++version;
    changes.add({
      'seq': deletedVersion,
      ..._dataRecord(
        entityType,
        naturalKey,
        _deletePayload(entityType, naturalKey),
        deletedVersion,
        deleted: true,
      ),
      if (origin != null) 'originClientId': origin.$1,
      if (origin != null) 'originMutationId': origin.$2,
    });
    // 收藏删除时在同一事务内级联删除其复习快照（契约 §4.1）。
    final kind = _favoriteKinds.entries
        .where((entry) => entry.value == entityType)
        .firstOrNull
        ?.key;
    if (kind != null &&
        _data.containsKey(('favorite_review', '$kind/$naturalKey'))) {
      _deleteData('favorite_review', '$kind/$naturalKey', origin: null);
    }
    // 返回本次删除自身的版本（级联删除在其后另占一个版本）。
    return deletedVersion;
  }

  Map<String, Object?> _deletePayload(String entityType, String naturalKey) {
    final keyField = _favoriteKeyFields[entityType];
    if (keyField != null) return {keyField: naturalKey};
    if (entityType == 'favorite_review') {
      final slash = naturalKey.indexOf('/');
      return {
        'favoriteKind': naturalKey.substring(0, slash),
        'favoriteKey': naturalKey.substring(slash + 1),
      };
    }
    throw StateError('模拟服务端不支持删除 $entityType');
  }

  Map<String, Object?> _result(
    SyncMutation mutation,
    String status, {
    int? serverVersion,
  }) => {
    'mutationId': mutation.mutationId,
    'status': status,
    'naturalKey': mutation.naturalKey,
    'entityId': serverVersion == null
        ? null
        : 'server-${mutation.entityType}-${mutation.naturalKey}',
    'serverVersion': serverVersion,
  };

  Map<String, Object?> _conflict(
    SyncMutation mutation,
    String currentState,
    int currentVersion,
  ) => {
    'mutationId': mutation.mutationId,
    'status': 'conflict',
    'naturalKey': mutation.naturalKey,
    'entityId': 'server-${mutation.entityType}-${mutation.naturalKey}',
    'currentState': currentState,
    'currentServerVersion': currentVersion,
  };

  Map<String, Object?> _rejected(SyncMutation mutation, String code) => {
    'mutationId': mutation.mutationId,
    'status': 'rejected',
    'naturalKey': mutation.naturalKey,
    'code': code,
    'message': '模拟拒绝',
  };

  /// 收藏（后写入者胜出）、收藏复习快照（排序键 LWW）与
  /// 学习时长（拥有者行）的处理规则。
  Map<String, Object?> _processData(String clientId, SyncMutation mutation) {
    final type = mutation.entityType;
    final key = mutation.naturalKey;
    final origin = (clientId, mutation.mutationId);
    final current = _data[(type, key)];
    if (mutation.action == 'delete') {
      if (_ownerRowEntityTypes.contains(type)) {
        return _rejected(mutation, 'UNSUPPORTED_ACTION');
      }
      if (current == null) return _result(mutation, 'noop');
      if (mutation.baseVersion != current.version) {
        return _conflict(
          mutation,
          _favoriteKeyFields.containsKey(type) ? 'favorited' : 'present',
          current.version,
        );
      }
      return _result(
        mutation,
        'applied',
        serverVersion: _deleteData(type, key, origin: origin),
      );
    }
    // 与后端一致：载荷不带显示文本时保留云端已有的编辑。
    final keptDisplayText = _favoriteKeyFields.containsKey(type)
        ? current?.payload['displayText']
        : null;
    final payload = {
      ...mutation.data,
      if (mutation.data['displayText'] == null) 'displayText': ?keptDisplayText,
    };
    final sameContent =
        current != null && _canonical(current.payload) == _canonical(payload);
    if (sameContent) {
      return _result(mutation, 'noop', serverVersion: current.version);
    }
    switch (type) {
      case 'favorite_sentence' || 'favorite_word' || 'favorite_sense_group':
        break;
      case 'favorite_review':
        final favoriteType = _favoriteKinds[payload['favoriteKind']];
        if (favoriteType == null ||
            !_data.containsKey((favoriteType, payload['favoriteKey']))) {
          return _rejected(mutation, 'FAVORITE_NOT_FOUND');
        }
        if (current != null && !_isNewerReview(payload, current.payload)) {
          return _conflict(mutation, 'present', current.version);
        }
      case 'study_time_day' || 'study_time_stage_day':
        // 拥有者行整行替换；只有拥有该行的设备（本次 Push 的客户端）可以写入。
        if (payload['clientId'] != clientId) {
          return _rejected(mutation, 'INVALID_MUTATION_DATA');
        }
      default:
        return _rejected(mutation, 'UNKNOWN_ENTITY_TYPE');
    }
    return _result(
      mutation,
      'applied',
      serverVersion: _writeData(type, key, payload, origin: origin),
    );
  }

  /// 主排序键 reviewCount，次排序键 lastReviewedAt（缺失最小），最后比较规范化 JSON。
  bool _isNewerReview(
    Map<String, Object?> submitted,
    Map<String, Object?> stored,
  ) {
    final byCount = (submitted['reviewCount']! as int).compareTo(
      stored['reviewCount']! as int,
    );
    if (byCount != 0) return byCount > 0;
    final a = submitted['lastReviewedAt'] as String?;
    final b = stored['lastReviewedAt'] as String?;
    if (a != b) {
      if (a == null) return false;
      if (b == null) return true;
      return a.compareTo(b) > 0;
    }
    return _canonical(submitted).compareTo(_canonical(stored)) > 0;
  }

  @override
  Future<SyncPushResponse> push({
    required String clientId,
    required List<SyncMutation> mutations,
    CancelToken? cancelToken,
  }) async {
    calls.add('push');
    checkNetwork();
    activePushes++;
    if (activePushes > maxActivePushes) maxActivePushes = activePushes;
    try {
      sent.addAll(mutations);
      for (final mutation in mutations) {
        beforePush?.call(mutation);
      }
      pushBatches.add(mutations.length);
      await pushGate?.future;
      if (failBeforeCommit) {
        failBeforeCommit = false;
        throw DioException.connectionError(
          requestOptions: RequestOptions(),
          reason: '模拟请求尚未提交',
        );
      }
      hideWatermark = false;
      final results = <Map<String, Object?>>[];
      for (final mutation in mutations) {
        final last = committed[clientId] ?? 0;
        if (mutation.mutationId <= last) {
          results.add({
            'mutationId': mutation.mutationId,
            'status': 'duplicate',
          });
          continue;
        }
        if (mutation.mutationId != last + 1) {
          throw const SyncApiException(
            statusCode: 409,
            code: 'MUTATION_GAP',
            message: '模拟编号缺口',
          );
        }
        results.add(_process(clientId, mutation));
        committed[clientId] = mutation.mutationId;
      }
      if (expireAfterPush) {
        expiredPulls++;
        expireAfterPush = false;
      }
      if (loseResponse) {
        loseResponse = false;
        throw DioException.connectionError(
          requestOptions: RequestOptions(),
          reason: '模拟提交后响应丢失',
        );
      }
      return SyncPushResponse.fromJson({
        'committedMutationId': committed[clientId],
        'results': results,
      });
    } finally {
      activePushes--;
    }
  }
}
