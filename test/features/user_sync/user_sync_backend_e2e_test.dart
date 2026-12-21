import 'dart:async';
import 'dart:io';

import 'package:echo_loop/features/community_collections/data/community_collection_api.dart';
import 'package:echo_loop/features/user_sync/domain/sync_json.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:flutter/material.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/features/user_sync/application/sync_manager.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

import 'support/backend_sync_remote.dart';
import 'support/sync_device.dart';
import 'support/sync_scenario.dart';
import 'support/sync_server_view.dart';

/// 用户同步联调：真实客户端同步流程与界面，服务端状态只经由公开同步接口核对。
///
/// 需要 `USER_SYNC_E2E_API`、`USER_SYNC_E2E_TOKEN`、`USER_SYNC_E2E_USER_ID` 三个环境变量；
/// 未配置时整组跳过。数据只经由同步接口写入专用测试账号；每个场景开始前通过接口取消该账号的
/// 全部订阅，断言只针对场景开始后的新变更，不依赖账号历史。
const _observerClientId = 'e2e-observer';

/// 从公开目录分页取合集 ID，直到凑够 [minimum] 个或没有下一页。
///
/// 目录与 App 用户看到的列表一致，因此候选合集无需了解服务端的数据表。
Future<List<String>> _catalogCollectionIds(
  String apiBaseUrl, {
  required int minimum,
}) async {
  final api = CommunityCollectionApi(baseUrl: apiBaseUrl);
  final ids = <String>[];
  String? cursor;
  do {
    final page = await api.getCollections(cursor: cursor);
    ids.addAll(page.items.map((item) => item.id));
    cursor = page.nextCursor;
  } while (cursor != null && ids.length < minimum);
  return ids;
}

void main() {
  final config = BackendSyncConfig.fromEnvironment();

  setUpAll(() {
    // flutter_test 默认拦截所有 HTTP 请求；联调需要访问本地后端。
    HttpOverrides.global = null;
  });

  tearDownAll(() async {
    if (config != null) await resetBackendAccount(config);
  });

  group('用户同步联调', skip: config == null ? '未配置联调环境变量' : null, () {
    late BackendSyncRemote observer;
    late SyncServerView view;
    late List<String> published;

    setUpAll(() async {
      observer = BackendSyncRemote(
        config!,
        expectedUserId: config.userId,
        currentUserId: () => config.userId,
      );
      view = SyncServerView(observer, observerClientId: _observerClientId);
      published = await _catalogCollectionIds(config.apiBaseUrl, minimum: 14);
      if (published.length < 14) {
        fail('联调需要公开目录中至少 14 个合集');
      }
    });

    tearDownAll(() => observer.dispose());

    void scenario(
      String description,
      Future<void> Function(_BackendScenario s) body,
    ) {
      testWidgets(description, (tester) async {
        final scenario = _BackendScenario(tester, config!, view);
        try {
          await scenario.resetAccount();
          await body(scenario);
        } finally {
          await scenario.dispose();
        }
      });
    }

    scenario('播客订阅与退订经公开接口在两台设备间收敛', (s) async {
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      await s.firstSync(b);
      final inputUrl = 'https://example.com/${const Uuid().v4()}/feed.xml';
      await s.act(
        () => a.service.subscribePodcast(
          Collection(
            id: 'podcast-a',
            name: '播客',
            createdDate: DateTime.utc(2026),
            source: CollectionSource.podcast,
            podcastInputUrl: inputUrl,
            podcastFeedUrl: inputUrl,
          ),
        ),
      );
      await s.act(() => a.service.requestSync());
      await s.act(() => b.service.requestSync());
      expect(
        (await s.act(() => b.podcasts.subscriptions(s.userId)))
            .single
            .podcastInputUrl,
        inputUrl,
      );
      await s.act(() => a.service.unsubscribeFeedCollection('podcast-a'));
      await s.act(() => a.service.requestSync());
      await s.act(() => b.service.requestSync());
      expect(await s.act(() => b.podcasts.subscriptions(s.userId)), isEmpty);
    });

    scenario('首次合并：可订阅的上传，不存在的被拒并保留为仅本机', (s) async {
      final open = published[0];
      // 随机 UUID 在服务端不存在，返回 NOT_FOUND。私有或已停用的合集返回
      // NOT_SUBSCRIBABLE，由后端数据库测试覆盖；客户端对两种拒绝的处理相同。
      final hidden = const Uuid().v4();
      final knownHidden = const Uuid().v4();
      final missing = const Uuid().v4();
      final a = await s.device('A');
      await s.act(() async {
        await a.addCommunity('open', open, audios: ['audio-open']);
        await a.addCommunity('hidden', hidden, audios: ['audio-hidden']);
        await a.addCommunity('missing', missing);
        await a.addCommunity(
          'known-hidden',
          knownHidden,
          deprecatedAt: DateTime.utc(2026),
        );
      });
      await s.show();
      final mark = s.logs.mark;
      await s.firstSync(a);

      expect(
        s.logs.first('initial_choice_saved', from: mark)!.fields,
        containsPair('uploads', '3'),
      );
      expect(s.sentKeys(a), {open, hidden, missing});
      expect(
        s.logs.count(
          'push_result',
          where: {'status': 'rejected', 'code': 'COLLECTION_NOT_FOUND'},
          from: mark,
        ),
        2,
      );

      // 数据库：只有已发布合集被订阅，变更记录来源客户端与操作编号。
      final changes = await s.changes();
      expect(changes, hasLength(1));
      final change = changes.single;
      expect(change.collectionId, open);
      expect(change.operation, 'upsert');
      expect(change.serverVersion, change.seq);
      expect(await s.server((v) => v.activeSubscriptions()), {open});
      final row = await s.server(
        (v) => v.subscription(open, afterSeq: s.baseSeq),
      );
      expect(row!.serverVersion, change.seq);
      expect(row.entityId, change.entityId);
      for (final key in [hidden, missing, knownHidden]) {
        expect(
          (await s.server((v) => v.subscription(key, afterSeq: s.baseSeq)))
              ?.isActive,
          isNot(true),
        );
      }
      expect(await s.server((v) => v.lastSeq()), change.seq);

      // 本机：被拒和本机已知下架的合集转为仅本机，学习记录保留。
      expect((await s.collectionOf(a, open))!.syncOwnerUserId, s.userId);
      for (final key in [hidden, missing, knownHidden]) {
        expect((await s.collectionOf(a, key))!.syncOwnerUserId, isNull);
      }
      expect((await s.collectionOf(a, hidden))!.deprecatedAt, isNotNull);
      expect(await s.learning(a, 'audio-hidden'), isTrue);
      expect(await s.learning(a, 'audio-open'), isTrue);
      expect(s.logs.count('mutation_failed', from: mark), 2);

      // 之后的轮询不会因云端没有这些订阅而删除本机资料。
      final poll = s.logs.mark;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      await s.until('cycle_done', from: poll);
      expect(s.logs.count('subscriptions_projected', from: poll), 0);
      expect(await s.learning(a, 'audio-hidden'), isTrue);
    });

    scenario('两台设备：订阅镜像到另一台，远端取消后硬删除本机资料', (s) async {
      final target = published[1];
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      final localA = await s.subscribe(a, target);
      final subscribed = (await s.changes()).single;
      expect(subscribed.operation, 'upsert');

      final joined = s.logs.mark;
      await s.firstSync(b, option: '合并两端');
      expect(
        s.logs.first('bootstrap_done', from: joined)!.fields['records'],
        '1',
      );
      final mirrored = await s.collectionOf(b, target);
      expect(mirrored!.syncOwnerUserId, s.userId);
      await s.act(() => b.addStudiedAudio(mirrored.id, 'audio-b'));

      // 无变化轮询不投影、不刷新。
      final idle = s.logs.mark;
      await s.act(() async {
        await b.service.requestSync(reason: 'poll');
        await b.service.requestSync(reason: 'poll');
      });
      await s.until('cycle_done', from: idle);
      expect(s.logs.count('subscriptions_projected', from: idle), 0);
      expect(s.logs.count('local_refresh', from: idle), 0);

      await s.unsubscribe(a, localA);
      final changes = await s.changes();
      expect(changes, hasLength(2));
      final removed = changes.last;
      expect(removed.operation, 'delete');
      expect(removed.entityId, subscribed.entityId);
      final row = await s.server(
        (v) => v.subscription(target, afterSeq: s.baseSeq),
      );
      expect(row!.isActive, isFalse);
      expect(row.serverVersion, removed.seq);

      // 另一台设备拉到不带来源编号的删除，硬删除合集、音频和学习记录。
      final pulled = s.logs.mark;
      await s.act(() => b.service.requestSync(reason: 'poll'));
      // 投影在 Pull 事务内执行，事务提交后才记录 pull_page。
      s.logs.expectInOrder([
        ('subscriptions_projected', {'added': '0', 'removed': '1'}),
        ('pull_page', {'count': '1', 'own': '0'}),
        ('local_refresh', {}),
      ], from: pulled);
      expect(await s.collectionOf(b, target), isNull);
      expect(await s.learning(b, 'audio-b'), isFalse);
      await s.expectSynced(b);
    });

    scenario('Push 已提交但响应丢失：从 Pull 来源编号恢复，紧接的取消不冲突', (s) async {
      final target = published[2];
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      s.remoteOf(a).loseNextPushResponse = true;
      final mark = s.logs.mark;
      await s.act(() async {
        final id = await a.service.subscribe(target);
        await a.service.unsubscribe(id);
      });
      await s.until('cycle_failed', where: {'phase': 'offline'}, from: mark);
      // 服务端已提交订阅，客户端尚不知道结果。
      final committed = await s.changes();
      expect(committed, hasLength(1));

      await s.act(() => a.service.requestSync(reason: 'network'));
      await s.until(
        'push_result',
        where: {'mutationId': '2', 'status': 'applied'},
        from: mark,
      );
      final version = '${committed.single.seq}';
      s.logs.expectInOrder([
        ('push_sent', {'mutationId': '1', 'baseVersion': 'null'}),
        ('cycle_failed', {'phase': 'offline'}),
        ('result_recovered', {'mutationId': '1', 'serverVersion': version}),
        ('push_sent', {'mutationId': '2', 'baseVersion': version}),
        ('push_result', {'mutationId': '2', 'status': 'applied'}),
      ], from: mark);

      final changes = await s.changes();
      expect(changes.map((change) => change.operation), ['upsert', 'delete']);
      expect(await s.server((v) => v.activeSubscriptions()), isEmpty);
      expect(await s.collectionOf(a, target), isNull);
      expect(await s.act(a.service.pendingCount), 0);
    });

    scenario('过期视图取消订阅：服务端返回冲突且不写变更，本机恢复订阅并提示', (s) async {
      final target = published[3];
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      final localA = await s.subscribe(a, target);
      await s.firstSync(b, option: '合并两端');

      // A 取消后重新订阅；B 尚未拉取，仍以旧版本取消。
      await s.unsubscribe(a, localA);
      await s.subscribe(a, target);
      final current = (await s.changes()).last;
      final conflict = s.logs.mark;
      await s.act(() async {
        final localB = (await b.byRemoteId(target))!.id;
        await b.service.unsubscribe(localB);
      });
      await s.until('mutation_failed', from: conflict);
      s.logs.expectInOrder([
        ('push_sent', {'action': 'unsubscribe'}),
        ('push_result', {'status': 'conflict', 'currentState': 'subscribed'}),
        ('mutation_failed', {'cause': 'conflict'}),
      ], from: conflict);

      final changes = await s.changes();
      expect(changes.last.seq, current.seq);
      final row = await s.server(
        (v) => v.subscription(target, afterSeq: s.baseSeq),
      );
      expect(row!.isActive, isTrue);
      expect(row.serverVersion, current.seq);
      expect((await s.collectionOf(b, target))!.syncOwnerUserId, s.userId);
    });

    scenario('新设备再次订阅已取消的合集：插入新行，不冲突', (s) async {
      final target = published[4];
      final a = await s.device('A');
      final c = await s.device('C');
      await s.show();
      await s.firstSync(a);
      final id = await s.subscribe(a, target);
      await s.unsubscribe(a, id);
      final removed = await s.server(
        (v) => v.subscription(target, afterSeq: s.baseSeq),
      );
      expect(removed!.isActive, isFalse);

      // Bootstrap 不含已删除的订阅，新设备以空基础版本订阅。
      await s.firstSync(c);
      final mark = s.logs.mark;
      await s.subscribe(c, target);
      s.logs.expectInOrder([
        ('push_sent', {'action': 'subscribe', 'baseVersion': 'null'}),
        ('push_result', {'status': 'applied'}),
      ], from: mark);
      final revived = (await s.changes()).last;
      expect(revived.operation, 'upsert');
      // 取消订阅时删除了原行，再次订阅插入新行
      expect(revived.entityId, isNot(removed.entityId));
      final row = await s.server(
        (v) => v.subscription(target, afterSeq: s.baseSeq),
      );
      expect(row!.isActive, isTrue);
      expect(row.entityId, isNot(removed.entityId));
      expect(row.serverVersion, revived.seq);

      final pulled = s.logs.mark;
      await s.act(() => a.service.requestSync(reason: 'poll'));
      await s.until('subscriptions_projected', from: pulled);
      expect((await s.collectionOf(a, target))!.syncOwnerUserId, s.userId);
      expect(s.logs.count('mutation_failed', from: mark), 0);
    });

    scenario('离线订阅只保存在本机，恢复网络后提交', (s) async {
      final target = published[5];
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      s.remoteOf(a).offline = true;
      final mark = s.logs.mark;
      await s.act(() => a.service.subscribe(target));
      await s.until('cycle_failed', where: {'phase': 'offline'}, from: mark);
      await s.expectPhase(a, SyncPhase.offline);
      expect(await s.changes(), isEmpty);
      expect(await s.act(a.service.pendingCount), 1);

      s.remoteOf(a).offline = false;
      await s.act(() => a.service.requestSync(reason: 'network'));
      await s.until('push_result', where: {'status': 'applied'}, from: mark);
      await s.expectSynced(a);
      final change = (await s.changes()).single;
      expect(change.collectionId, target);
      expect(await s.server((v) => v.activeSubscriptions()), {target});
      expect(await s.act(a.service.pendingCount), 0);
    });

    scenario('进入后台不取消在途 Push：服务端照常提交，回前台继续', (s) async {
      final target = published[6];
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      final gate = Completer<void>();
      s.remoteOf(a).pushGate = gate;
      final mark = s.logs.mark;
      await s.act(() => a.service.subscribe(target));
      await s.until('push_sent', from: mark);
      await s.act(() => a.service.setForeground(false));
      await s.until('paused', where: {'inFlight': 'true'}, from: mark);
      s.remoteOf(a).pushGate = null;
      gate.complete();
      await s.until('push_result', where: {'status': 'applied'}, from: mark);
      await s.until('cycle_done', from: mark);
      final resumed = s.logs.mark;
      await s.act(() => a.service.setForeground(true));
      await s.until('cycle_done', from: resumed);
      expect(s.logs.count('cycle_failed', from: mark), 0);
      expect((await s.changes()).single.collectionId, target);
      expect(await s.act(a.service.pendingCount), 0);
    });

    scenario('复制数据库得到同一 Client ID：识别身份冲突后暂停，不污染原设备，手动重置后换新身份', (s) async {
      final first = published[7];
      final second = published[8];
      final a = await s.device('A');
      await s.show();
      await s.firstSync(a);
      await s.subscribe(a, first);
      final cloned = await s.act(a.clientId);

      // 只有第一次生成的 Client ID 与 A 相同，手动重置后生成新身份。
      var generated = 0;
      final b = await s.device(
        'B',
        createClientId: () => generated++ == 0 ? cloned : const Uuid().v4(),
      );
      await s.show();
      final mark = s.logs.mark;
      await s.act(b.start);
      await s.until('identity_halted', from: mark);
      // 身份冲突只暂停 B，不自动清空它的同步状态，也不影响原设备 A。
      expect(s.logs.count('identity_reset', from: mark), 0);
      expect(await s.act(b.clientId), cloned);
      expect(await s.act(a.clientId), cloned);

      await s.act(() => b.service.resetSyncState(expectedUserId: s.userId));
      final choose = s.logs.mark;
      await s.confirmInitialChoice(option: '合并两端', from: choose);
      final renewed = await s.act(b.clientId);
      expect(renewed, isNot(cloned));
      expect((await s.collectionOf(b, first))!.syncOwnerUserId, s.userId);

      await s.subscribe(b, second);
      // 手动重置后的 B 仍能正常提交；A 与 B 的订阅各记录一次。
      final changes = await s.changes();
      expect(changes.map((change) => change.collectionId), [first, second]);
    });

    scenario('登录失效时暂停并提示，换成有效登录后继续', (s) async {
      s.tokens['A'] = 'invalid-token';
      final a = await s.device('A');
      await s.show();
      final mark = s.logs.mark;
      await s.act(a.start);
      final failed = await s.until(
        'cycle_failed',
        where: {'phase': 'authenticationRequired'},
        from: mark,
      );
      expect(failed.fields['status'], '401');
      await s.expectPhase(a, SyncPhase.authenticationRequired);
      expect(await s.changes(), isEmpty);

      s.tokens.remove('A');
      await s.replaceService(a);
      await s.firstSync(a);
      await s.expectSynced(a);
    });

    scenario('两台设备同时提交：seq 连续无空洞，同一合集只记一次变更', (s) async {
      final shared = published[9];
      final onlyB = published[10];
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      await s.firstSync(b);
      final gateA = Completer<void>();
      final gateB = Completer<void>();
      s.remoteOf(a).pushGate = gateA;
      s.remoteOf(b).pushGate = gateB;
      final mark = s.logs.mark;
      await s.act(() async {
        await a.service.subscribe(shared);
        await b.service.subscribe(shared);
        await b.service.subscribe(onlyB);
      });
      await s.untilCount('push_sent', 2, from: mark);
      // 两个请求同时放行，由服务端的用户级行锁串行处理。
      s.remoteOf(a).pushGate = null;
      s.remoteOf(b).pushGate = null;
      gateA.complete();
      gateB.complete();
      await s.untilCount('push_result', 3, from: mark);
      await s.untilCount('cycle_done', 2, from: mark);
      expect(await s.act(a.service.pendingCount), 0);
      expect(await s.act(b.service.pendingCount), 0);

      final changes = await s.changes();
      expect(changes.map((change) => change.seq), [
        for (var i = 1; i <= changes.length; i++) s.baseSeq + i,
      ]);
      expect(
        changes.where((change) => change.collectionId == shared),
        hasLength(1),
      );
      expect(
        changes.where((change) => change.collectionId == onlyB),
        hasLength(1),
      );
      expect(changes, hasLength(2));
      expect(await s.server((v) => v.lastSeq()), changes.last.seq);
      expect(await s.server((v) => v.activeSubscriptions()), {shared, onlyB});
      final statuses = s.logs
          .where('push_result', from: mark)
          .map((event) => event.fields['status'])
          .toList();
      expect(statuses.where((status) => status == 'applied'), hasLength(2));
      expect(statuses.where((status) => status == 'noop'), hasLength(1));
    });

    scenario('批量订阅与取消：另一台设备一次投影，删除后一次刷新', (s) async {
      final targets = published.sublist(11);
      final a = await s.device('A');
      final b = await s.device('B');
      await s.show();
      await s.firstSync(a);
      final ids = await s.act(() async {
        return [for (final key in targets) await a.service.subscribe(key)];
      });
      await s.until(
        'push_result',
        where: {'mutationId': '${targets.length}', 'status': 'applied'},
      );
      expect(await s.server((v) => v.activeSubscriptions()), targets.toSet());

      final joined = s.logs.mark;
      await s.firstSync(b, option: '以云端为准');
      s.logs.expectInOrder([
        ('bootstrap_done', {'records': '${targets.length}'}),
        ('subscriptions_projected', {'added': '${targets.length}'}),
      ], from: joined);

      final removal = s.logs.mark;
      await s.act(() async {
        for (final id in ids) {
          await a.service.unsubscribe(id);
        }
      });
      await s.until(
        'push_result',
        where: {'mutationId': '${targets.length * 2}', 'status': 'applied'},
        from: removal,
      );
      expect(await s.server((v) => v.activeSubscriptions()), isEmpty);
      final changes = await s.changes();
      expect(changes, hasLength(targets.length * 2));
      expect(changes.map((change) => change.operation), [
        for (var i = 0; i < targets.length * 2; i++)
          i < targets.length ? 'upsert' : 'delete',
      ]);

      final pulled = s.logs.mark;
      await s.act(() => b.service.requestSync(reason: 'poll'));
      await s.until('local_refresh', from: pulled);
      expect(s.logs.count('local_refresh', from: pulled), 1);
      expect(await s.act(() => b.collections.subscriptions(s.userId)), isEmpty);
      expect(
        s.on(
          b,
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(ListTile),
          ),
        ),
        findsNothing,
      );
    });
  });
}

/// 通过同步接口取消测试账号的全部订阅，使场景从空订阅开始。
///
/// 使用独立的 Client ID（`e2e-reset-` 前缀），便于在变更日志中区分清理操作。
Future<void> resetBackendAccount(BackendSyncConfig config) async {
  final remote = BackendSyncRemote(
    config,
    expectedUserId: config.userId,
    currentUserId: () => config.userId,
  );
  try {
    final records = <SyncRemoteRecord>[];
    String? pageToken;
    do {
      final page = await remote.bootstrap(pageToken: pageToken);
      records.addAll(page.items);
      pageToken = page.nextPageToken;
    } while (pageToken != null);
    final clientId = 'e2e-reset-${const Uuid().v4()}';
    var mutationId = 0;
    for (final record in records) {
      final response = await remote.push(
        clientId: clientId,
        mutations: [
          SyncMutation(
            mutationId: ++mutationId,
            entityType: record.entityType,
            naturalKey: record.naturalKey,
            action: 'unsubscribe',
            baseVersion: syncInteger(record.data['serverVersion']),
            data: {
              (record.entityType == 'podcast_subscription'
                      ? 'podcastKey'
                      : 'collectionId'):
                  record.naturalKey,
            },
          ),
        ],
      );
      final result = response.results.single;
      if (result is! SyncMutationAccepted) {
        throw StateError('重置测试账号失败 status=${result.status}');
      }
    }
  } finally {
    remote.dispose();
  }
}

/// 连接后端的联调场景；每台设备的服务端连接可单独注入故障。
class _BackendScenario extends SyncScenario {
  _BackendScenario(super.tester, this.config, this.view)
    : super(timeout: const Duration(seconds: 60));

  final BackendSyncConfig config;
  final SyncServerView view;

  /// 设备名 → 替换使用的 access token，用于模拟登录失效。
  final tokens = <String, String>{};
  final _remotes = <String, BackendSyncRemote>{};
  final _created = <BackendSyncRemote>[];

  /// 本场景开始时测试账号的 last_seq。
  int baseSeq = 0;

  String get userId => config.userId;

  Future<SyncDevice> device(
    String name, {
    String Function()? createClientId,
  }) async {
    late final SyncDevice created;
    created = await addDevice(
      name,
      userId: config.userId,
      createClientId: createClientId,
      remoteFor: (userId) {
        final remote = BackendSyncRemote(
          config,
          expectedUserId: userId,
          currentUserId: () => created.userId,
          accessToken: tokens[name],
        );
        _remotes[name] = remote;
        _created.add(remote);
        return remote;
      },
    );
    return created;
  }

  /// 设备当前会话使用的服务端连接。
  BackendSyncRemote remoteOf(SyncDevice device) => _remotes[device.name]!;

  Set<String> sentKeys(SyncDevice device) => {
    for (final mutation in remoteOf(device).sent) mutation.naturalKey,
  };

  int mutationIdOf(SyncDevice device, String collectionId, String action) =>
      remoteOf(device).sent
          .lastWhere(
            (mutation) =>
                mutation.naturalKey == collectionId &&
                mutation.action == action,
          )
          .mutationId;

  /// 服务端状态查询在真实事件循环中执行。
  Future<T> server<T>(Future<T> Function(SyncServerView view) query) =>
      act(() => query(view));

  /// 清空测试账号订阅，并以当前 seq 作为本场景变更的起点。
  Future<void> resetAccount() async {
    await act(() => resetBackendAccount(config));
    expect(await server((v) => v.activeSubscriptions()), isEmpty);
    baseSeq = await server((v) => v.lastSeq());
  }

  /// 本场景开始后产生的服务端变更。
  Future<List<ServerChange>> changes() =>
      server((v) => v.changesAfter(baseSeq));

  @override
  Future<void> dispose() async {
    await super.dispose();
    for (final remote in _created) {
      remote.dispose();
    }
  }
}
