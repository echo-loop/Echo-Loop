import 'package:drift/drift.dart' show Value;
import 'package:echo_loop/database/app_database.dart'
    show AudioItemsCompanion, SyncClientStatesCompanion;
import 'package:echo_loop/features/memory_scheduler/domain/memory_rating.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_schedule.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_review_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_sync_server.dart';
import 'review_sync_device.dart';
import 'sync_log_recorder.dart';

const _sentence = '40ad060f-0437-450a-b148-1a9be31e0684';
const _snapshotKey = 'sentence/$_sentence';

/// 收藏复习进度的多设备集成场景：真实 Drift、真实记忆调度与同步服务、共享模拟服务端，
/// 按结构化日志与两端数据核对。不访问真实数据库或后端。
void favoriteReviewSyncScenarios() {
  group('收藏复习进度多设备场景', () {
    late MemoryServer server;
    late SyncLogRecorder logs;
    final devices = <ReviewSyncDevice>[];

    Future<ReviewSyncDevice> device(
      String name, {
      bool enabled = true,
      bool withAudio = true,
    }) async {
      final created = ReviewSyncDevice(name, server: server, enabled: enabled);
      await created.open();
      if (withAudio) await created.addAudio();
      devices.add(created);
      return created;
    }

    /// 两台设备的调度快照（同步字段）一致。
    void expectSameSchedule(MemorySchedule? a, MemorySchedule? b) {
      expect(a, isNotNull);
      expect(b, isNotNull);
      expect(b!.reviewCount, a!.reviewCount);
      expect(b.lapseCount, a.lapseCount);
      expect(b.phase, a.phase);
      expect(b.dueAt, a.dueAt);
      expect(b.lastReviewedAt, a.lastReviewedAt);
      expect(b.modelState, a.modelState);
    }

    setUp(() {
      server = MemoryServer();
      logs = SyncLogRecorder();
    });

    tearDown(() async {
      for (final item in devices) {
        await item.close();
      }
      devices.clear();
      logs.dispose();
      // 场景都在网络正常时同步，任何循环失败都说明协议或投影出错。
      expect(logs.count('cycle_failed'), 0, reason: logs.describe());
    });

    test('设备 A 复习收藏后，设备 B 得到相同的调度快照与评分事件', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      a.now = a.now.add(const Duration(hours: 1));
      await a.review(subject);
      await a.sync();

      expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNotNull);
      expect(server.keysOf(favoriteReviewEventEntityType), hasLength(1));
      expect(await a.pendingCount(), 0);

      final b = await device('B');
      final mark = logs.mark;
      await b.start();

      final remote = await b.scheduleOf(b.sentenceSubject(_sentence));
      expectSameSchedule(await a.scheduleOf(subject), remote);
      expect(remote!.status, MemoryScheduleStatus.active);
      final eventsA = await a.eventsOf(subject);
      final eventsB = await b.eventsOf(b.sentenceSubject(_sentence));
      expect(
        eventsB.map((e) => e.operationId),
        eventsA.map((e) => e.operationId),
      );
      expect(eventsB.single.rating, MemoryRating.good);
      expect(eventsB.single.sequence, 1);
      logs.expectInOrder([
        ('progress_projected', {'entityType': favoriteReviewEntityType}),
        ('progress_projected', {'entityType': favoriteReviewEventEntityType}),
      ], from: mark);
      // 声明了收藏复习实体，服务端才会下发。
      expect(
        server.declaredEntityTypes.last,
        containsAll(favoriteReviewEntityTypes),
      );
      // 无变化的轮询不再重复投影。
      final idle = logs.mark;
      await b.sync();
      expect(logs.count('progress_projected', from: idle), 0);
    });

    test('单词的记忆主体各设备不同，复习仍按收藏键对应', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteWord('serendipity');
      await a.review(subject, rating: MemoryRating.easy);
      await a.sync();

      final b = await device('B');
      await b.start();
      final remoteSubject = await b.wordSubject('serendipity');
      expect(remoteSubject, isNotNull);
      expect(remoteSubject!.subjectId, isNot(subject.subjectId));
      expectSameSchedule(
        await a.scheduleOf(subject),
        await b.scheduleOf(remoteSubject),
      );
      expect(await b.eventsOf(remoteSubject), hasLength(1));
    });

    test('两台设备离线各自复习：快照取排序键较大者，评分事件全部保留并按时间排序', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.sync();
      final b = await device('B');
      await b.start();
      final subjectB = b.sentenceSubject(_sentence);
      expect(await b.scheduleOf(subjectB), isNotNull);

      server.offline = true;
      a.now = a.now.add(const Duration(hours: 1));
      await a.review(subject);
      a.now = a.now.add(const Duration(hours: 1));
      await a.review(subject);
      b.now = a.now.subtract(const Duration(minutes: 30));
      await b.review(subjectB, rating: MemoryRating.again);
      server.offline = false;

      await a.sync();
      final mark = logs.mark;
      await b.sync();
      await a.sync();

      logs.expectInOrder([
        ('push_result', {'status': 'conflict', 'currentState': 'present'}),
        (
          'progress_conflict',
          {'entityType': favoriteReviewEntityType, 'currentState': 'present'},
        ),
      ], from: mark);
      final cloud = server.dataOf(favoriteReviewEntityType, _snapshotKey)!;
      expect(cloud['reviewCount'], 2);
      final scheduleA = await a.scheduleOf(subject);
      expect(scheduleA!.reviewCount, 2);
      expectSameSchedule(scheduleA, await b.scheduleOf(subjectB));

      final eventsA = await a.eventsOf(subject);
      final eventsB = await b.eventsOf(subjectB);
      expect(eventsA, hasLength(3));
      expect(
        eventsB.map((e) => e.operationId),
        eventsA.map((e) => e.operationId),
      );
      expect(eventsA.map((e) => e.sequence), [1, 2, 3]);
      expect(eventsB.map((e) => e.sequence), [1, 2, 3]);
      // 设备内序号按评分时间重排：B 的评分时间介于 A 的两次之间。
      expect(eventsB.map((e) => e.rating), [
        MemoryRating.good,
        MemoryRating.again,
        MemoryRating.good,
      ]);
      expect(server.keysOf(favoriteReviewEventEntityType), hasLength(3));
      expect(await a.pendingCount(), 0);
      expect(await b.pendingCount(), 0);
    });

    test('A 删除收藏后：云端级联删除快照，B 归档调度并保留评分事件', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.review(subject);
      await a.sync();
      final b = await device('B');
      await b.start();
      final subjectB = b.sentenceSubject(_sentence);
      expect(
        (await b.scheduleOf(subjectB))!.status,
        MemoryScheduleStatus.active,
      );

      await a.removeSentence(_sentence);
      await a.sync();
      expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNull);
      expect(server.keysOf(favoriteReviewEventEntityType), hasLength(1));

      final mark = logs.mark;
      await b.sync();
      logs.expectInOrder([
        (
          'progress_projected',
          {'entityType': favoriteReviewEntityType, 'action': 'delete'},
        ),
      ], from: mark);
      final archived = await b.scheduleOf(subjectB);
      expect(archived!.status, MemoryScheduleStatus.archived);
      expect(archived.reviewCount, 1);
      expect(await b.eventsOf(subjectB), hasLength(1));
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
    });

    test('收藏尚未到达时复习进度待挂载，音频到达后随收藏补投影', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.review(subject);
      await a.sync();

      final b = await device('B', withAudio: false);
      final mark = logs.mark;
      await b.start();
      final subjectB = b.sentenceSubject(_sentence);
      expect(await b.scheduleOf(subjectB), isNull);
      logs.expectInOrder([
        (
          'progress_pending',
          {
            'entityType': favoriteReviewEntityType,
            'reason': 'favorite-unavailable',
          },
        ),
      ], from: mark);

      await b.addAudio();
      await b.sync();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNotNull);
      expectSameSchedule(
        await a.scheduleOf(subject),
        await b.scheduleOf(subjectB),
      );
      expect(await b.eventsOf(subjectB), hasLength(1));
    });

    test('云端收藏已删除：快照被拒绝不重试，保留本机调度，评分事件仍上传', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.sync();

      // 其它设备删除了该收藏，A 尚未拉取时离线复习。
      server.applyRemoteData('favorite_sentence', _sentence, null);
      a.now = a.now.add(const Duration(hours: 1));
      await a.review(subject);
      final mark = logs.mark;
      await a.sync();

      logs.expectInOrder([
        ('push_result', {'status': 'rejected', 'code': favoriteNotFoundCode}),
        (
          'progress_rejected',
          {
            'entityType': favoriteReviewEntityType,
            'code': favoriteNotFoundCode,
          },
        ),
      ], from: mark);
      expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNull);
      expect(server.keysOf(favoriteReviewEventEntityType), hasLength(1));
      expect((await a.scheduleOf(subject))!.reviewCount, 1);
      expect(await a.pendingCount(), 0);
      final pushes = server.sent.length;
      await a.sync();
      expect(server.sent.length, pushes);
    });

    test('本地导入音频上的收藏只留本机：复习不入队', () async {
      final a = await device('A');
      await a.start();
      await a.database
          .into(a.database.audioItems)
          .insert(
            AudioItemsCompanion.insert(
              id: 'audio-local',
              name: '本地音频',
              addedDate: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
            ),
          );
      final subject = await a.favoriteSentence(
        _sentence,
        audioId: 'audio-local',
      );
      final mark = logs.mark;
      await a.review(subject);

      expect(await a.pendingCount(), 0);
      expect(
        logs.count(
          'progress_local_only',
          where: {'reason': 'unsyncable'},
          from: mark,
        ),
        1,
      );
      expect((await a.scheduleOf(subject))!.reviewCount, 1);
    });

    test('同步开关关闭时复习只写本机，不入队也不请求服务端', () async {
      final a = await device('A', enabled: false);
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.review(subject);

      expect(server.calls, isEmpty);
      expect(await a.pendingCount(), 0);
      expect((await a.scheduleOf(subject))!.reviewCount, 1);
      expect(await a.eventsOf(subject), hasLength(1));
    });

    test('升级补录：旧计划没有收藏复习实体时完整拉取并上传本机存量，重启不重复上传', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.sync();
      // 模拟升级前：复习发生在计划纳入收藏复习之前，因此没有入队。
      final client = await a.repository.getOrCreateClient('user-a');
      final legacyPlan = InitialSyncPlan(
        strategy: InitialSyncStrategy.merge,
        entityTypes: {
          'collection_subscription',
          'favorite_sentence',
          'favorite_word',
          'favorite_sense_group',
        },
      );
      await (a.database.update(
        a.database.syncClientStates,
      )..where((row) => row.userId.equals('user-a'))).write(
        SyncClientStatesCompanion(
          initialSyncPlanJson: Value(legacyPlan.encode()),
        ),
      );
      await a.review(subject);
      await a.review(subject, rating: MemoryRating.hard);
      expect(await a.pendingCount(), 0);

      // 另一台设备在升级前已上传过一条评分（旧 Cursor 之前的存量）。
      server.applyRemoteData(
        favoriteReviewEventEntityType,
        '$_snapshotKey/remote-op',
        FavoriteReviewEventData(
          subject: FavoriteReviewSubject(
            FavoriteReviewKind.sentence,
            _sentence,
          ),
          operationId: 'remote-op',
          sequence: 1,
          rating: 'again',
          isLapse: false,
          reviewedAt: a.now.subtract(const Duration(days: 1)),
          responseTimeMs: null,
          profileId: 'fsrs-default',
          profileVersion: 1,
          modelId: 'fsrs',
          modelStateVersion: 1,
          dueBefore: a.now,
          dueAfter: a.now,
          createdAt: a.now,
        ).toData(),
      );

      final mark = logs.mark;
      await a.restartService();
      await a.start();

      logs.expectInOrder([
        ('entity_bootstrap', {'count': '2'}),
        (
          'progress_backfill_planned',
          {'entityType': favoriteReviewEntityType, 'snapshots': '1'},
        ),
        (
          'progress_backfill_planned',
          {'entityType': favoriteReviewEventEntityType, 'events': '2'},
        ),
        ('entity_backfill_planned', {'count': '2'}),
      ], from: mark);
      expect(
        server.dataOf(favoriteReviewEntityType, _snapshotKey)!['reviewCount'],
        2,
      );
      expect(server.keysOf(favoriteReviewEventEntityType), hasLength(3));
      expect(await a.eventsOf(subject), hasLength(3));
      final plan = InitialSyncPlan.decode(
        (await a.repository.requireClient(client.scope)).initialSyncPlanJson!,
      );
      expect(plan.entityTypes, containsAll(favoriteReviewEntityTypes));

      final pushes = server.sent.length;
      await a.restartService();
      await a.start();
      expect(server.sent.length, pushes);
      expect(logs.count('entity_bootstrap', from: mark), 1);
    });

    test('未声明实体类型的旧客户端不会收到收藏复习记录', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.review(subject);
      await a.sync();

      final legacy = await server.bootstrap();
      expect(
        legacy.items.map((item) => item.entityType),
        everyElement(isIn(legacyEntityTypes)),
      );
      final types = <String>{};
      var cursor = 0;
      var hasMore = true;
      while (hasMore) {
        final page = await server.pull(
          clientId: 'legacy-client',
          cursor: cursor,
        );
        types.addAll(page.changes.map((change) => change.record.entityType));
        cursor = page.nextCursor;
        hasMore = page.hasMore;
      }
      expect(types, {'favorite_sentence'});
      // 未声明的变更不下发，但 Cursor 越过它们前进到最新。
      expect(cursor, server.version);
    });

    test('退出登录清空收藏复习状态，不生成云端删除', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.review(subject);
      await a.sync();
      final pushes = server.sent.length;

      await a.service.signOut(
        discardPending: false,
        signOut: () async => a.userId = null,
      );

      expect(await a.scheduleOf(subject), isNull);
      expect(server.sent.length, pushes);
      expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNotNull);
    });
  });
}
