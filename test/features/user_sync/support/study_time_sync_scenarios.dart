import 'package:drift/drift.dart' show Value;
import 'package:echo_loop/database/app_database.dart'
    show SyncClientStatesCompanion;
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/domain/study_time_sync_model.dart';
import 'package:echo_loop/models/study_stage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'memory_sync_server.dart';
import 'study_time_sync_device.dart';
import 'sync_log_recorder.dart';

final _day = DateTime(2026, 12, 2);
final _nextDay = DateTime(2026, 12, 3);

/// 学习时长的多设备集成场景：真实 Drift、真实学习统计与同步服务、共享模拟服务端，
/// 按结构化日志与各设备的派生合计核对。不访问真实数据库或后端。
void studyTimeSyncScenarios() {
  group('学习时长多设备场景', () {
    late MemoryServer server;
    late SyncLogRecorder logs;
    final devices = <StudyTimeSyncDevice>[];

    Future<StudyTimeSyncDevice> device(
      String name, {
      bool enabled = true,
    }) async {
      final created = StudyTimeSyncDevice(
        name,
        server: server,
        enabled: enabled,
      );
      await created.open();
      devices.add(created);
      return created;
    }

    /// 服务端以旧版本重新下发同一行（迟到或重复的变更）：Cursor 前进，版本不变。
    void redeliver(String entityType, String naturalKey, int serverVersion) {
      final change = server.changes.lastWhere(
        (change) =>
            change['entityType'] == entityType &&
            change['naturalKey'] == naturalKey &&
            (change['data']! as Map)['serverVersion'] == serverVersion,
      );
      server.version++;
      server.changes.add({
        for (final MapEntry(:key, :value) in change.entries)
          if (key != 'originClientId' && key != 'originMutationId') key: value,
        'seq': server.version,
      });
    }

    /// 某键在服务端变更日志中出现过的版本（升序）。
    List<int> versionsOf(String naturalKey) => [
      for (final change in server.changes)
        if (change['naturalKey'] == naturalKey)
          (change['data']! as Map)['serverVersion'] as int,
    ];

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

    test('旧的每日统计记录缺少词数时仍可投影并继续上传', () async {
      server.applyRemoteData(
        studyTimeDayEntityType,
        'legacy-device/2026-12-02',
        {
          'clientId': 'legacy-device',
          'localDate': '2026-12-02',
          'studyTimeMs': 18000,
          'inputTimeMs': 6000,
          'outputTimeMs': 12000,
        },
      );
      final a = await device('A');
      await a.study(_day, StudyStage.retell, milliseconds: 7000);

      await a.start();
      await a.sync();

      expect(await a.dailyTotal(_day), 25000);
      final projected = await a.database.dailyStudyRecordDao.getByDate(_day);
      expect(projected!.inputWords, 0);
      expect(projected.outputWords, 0);
      expect(projected.newWords, 0);
      expect(await a.pendingCount(), 0);
      final clientId = await a.clientId();
      expect(
        server.dataOf(studyTimeDayEntityType, '$clientId/2026-12-02'),
        containsPair('studyTimeMs', 7000),
      );
      expect(logs.count('projection_decode_failed'), 0);
    });

    test('两台设备各自学习，互相同步后每日与分阶段合计为两者之和', () async {
      final a = await device('A');
      final b = await device('B');
      await a.start();
      await b.start();

      // 同一键在推送前多次写入只保留最新快照：5 次学习只产生两条待传操作。
      for (var i = 0; i < 5; i++) {
        await a.study(_day, StudyStage.retell, milliseconds: 60000);
      }
      expect(await a.pendingCount(), 2);
      expect(logs.count('mutation_coalesced'), 8);
      await b.study(_day, StudyStage.blindListen, milliseconds: 45000);
      await b.study(_day, StudyStage.retell, milliseconds: 15000);
      await a.sync();
      await b.sync();
      await a.sync();

      for (final item in [a, b]) {
        expect(await item.dailyTotal(_day), 360000, reason: item.name);
        expect(await item.stageTotals(_day), {
          StudyStage.blindListen: 45000,
          StudyStage.retell: 315000,
        }, reason: item.name);
        expect(await item.pendingCount(), 0, reason: item.name);
      }
      final clientA = await a.clientId();
      final dayKey = '$clientA/${studyLocalDate(_day)}';
      expect(server.dataOf(studyTimeDayEntityType, dayKey), {
        'clientId': clientA,
        'localDate': '2026-12-02',
        'studyTimeMs': 300000,
        'inputTimeMs': 0,
        'outputTimeMs': 0,
        'inputWords': 0,
        'outputWords': 0,
        'newWords': 0,
      });
      expect(
        server.dataOf(studyTimeStageDayEntityType, '$dayKey/retell'),
        containsPair('studyTimeMs', 300000),
      );
      expect(
        server.declaredEntityTypes.last,
        containsAll(studyTimeEntityTypes),
      );
      expect(logs.count('study_time_recomputed'), greaterThan(0));

      // 继续学习后再次同步：远端行整行替换，不累加旧值。
      await b.study(_day, StudyStage.blindListen, milliseconds: 5000);
      await b.sync();
      await a.sync();
      expect(await a.dailyTotal(_day), 365000);
      // 无变化的轮询不再重复投影。
      final idle = logs.mark;
      await a.sync();
      expect(logs.count('progress_projected', from: idle), 0);
    });

    test('听说词数和设备本机新词数跨设备求和，但词形不下发', () async {
      final a = await device('A');
      final b = await device('B');
      await a.start();
      await b.start();

      await a.studyTime.recordSentencePlayback(
        duration: const Duration(seconds: 1),
        text: 'hello world',
        stage: StudyStage.intensiveListen,
        date: _day,
      );
      await a.studyTime.recordSentencePlayback(
        duration: const Duration(seconds: 1),
        text: 'hello world',
        stage: StudyStage.intensiveListen,
        date: _day,
      );
      await a.studyTime.recordSpeechRecognition(
        duration: const Duration(seconds: 2),
        producedWordCount: 3,
        stage: StudyStage.retell,
        date: _day,
      );
      await b.studyTime.recordSentencePlayback(
        duration: const Duration(seconds: 1),
        text: 'echo',
        stage: StudyStage.intensiveListen,
        date: _day,
      );
      await b.studyTime.recordSpeechRecognition(
        duration: const Duration(seconds: 2),
        producedWordCount: 2,
        stage: StudyStage.retell,
        date: _day,
      );

      await a.sync();
      await b.sync();
      await a.sync();
      expect(
        logs.count(
          'study_time_counts_enqueued',
          where: {'inputWords': '4', 'outputWords': '3', 'newWords': '2'},
        ),
        greaterThan(0),
      );
      expect(
        logs.count(
          'study_time_counts_projected',
          where: {'inputWords': '1', 'outputWords': '2', 'newWords': '1'},
        ),
        greaterThan(0),
      );

      for (final item in [a, b]) {
        final total = await item.database.dailyStudyRecordDao.getByDate(_day);
        expect(total!.inputWords, 5, reason: item.name);
        expect(total.outputWords, 5, reason: item.name);
        expect(total.newWords, 3, reason: item.name);
        expect(
          await item.database.select(item.database.learnedWordForms).get(),
          hasLength(item == a ? 2 : 1),
          reason: item.name,
        );
      }

      for (final item in [a, b]) {
        final owner = await item.clientId();
        expect(
          server.dataOf(studyTimeDayEntityType, '$owner/2026-12-02'),
          containsPair('inputWords', item == a ? 4 : 1),
        );
      }
    });

    test('远端行重复或乱序投递不重复计算，自身身份的行不接收投影', () async {
      final a = await device('A');
      final b = await device('B');
      await a.start();
      await b.start();
      await b.study(_day, StudyStage.retell, milliseconds: 10000);
      await b.sync();
      await a.sync();
      final clientB = await b.clientId();
      final dayKey = '$clientB/${studyLocalDate(_day)}';
      final stageKey = '$dayKey/retell';

      await b.study(_day, StudyStage.retell, milliseconds: 20000);
      await b.sync();
      await a.sync();
      expect(await a.dailyTotal(_day), 30000);

      // 旧版本迟到、同一版本重复：都不改变合计。
      for (final (entityType, key) in [
        (studyTimeDayEntityType, dayKey),
        (studyTimeStageDayEntityType, stageKey),
      ]) {
        final versions = versionsOf(key);
        expect(versions, hasLength(2));
        redeliver(entityType, key, versions.first);
        redeliver(entityType, key, versions.last);
      }
      final mark = logs.mark;
      await a.sync();
      expect(logs.count('progress_projected', from: mark), 0);
      expect(await a.dailyTotal(_day), 30000);
      expect(await a.stageTotals(_day), {StudyStage.retell: 30000});

      // 服务端出现本设备身份的行（例如旧数据）：本机行为准，不被覆盖。
      final clientA = await a.clientId();
      await a.study(_day, StudyStage.retell, milliseconds: 1000);
      await a.sync();
      server.applyRemoteData(
        studyTimeDayEntityType,
        '$clientA/${studyLocalDate(_day)}',
        {
          'clientId': clientA,
          'localDate': '2026-12-02',
          'studyTimeMs': 999000,
          'inputTimeMs': 0,
          'outputTimeMs': 0,
          'inputWords': 0,
          'outputWords': 0,
          'newWords': 0,
        },
      );
      await a.sync();
      expect(await a.dailyTotal(_day), 31000);
    });

    test('登录前的学习记在占位拥有者下，会话建立时归入设备身份并上传', () async {
      final a = await device('A');
      a.userId = null;
      await a.study(_day, StudyStage.freePlayer, milliseconds: 12000);
      expect(
        (await a.statistics.ownerRowsOf('local'))
            .map((row) => row.studyTimeMilliseconds),
        [12000, 12000],
      );

      a.userId = 'user-a';
      final mark = logs.mark;
      await a.start();
      await a.sync();
      expect(await a.statistics.ownerRowsOf('local'), isEmpty);
      final clientA = await a.clientId();
      expect(
        server.dataOf(
          studyTimeStageDayEntityType,
          '$clientA/2026-12-02/freePlayer',
        ),
        containsPair('studyTimeMs', 12000),
      );
      logs.expectInOrder([
        ('study_time_owner_renamed', {'from': 'local', 'rows': '2'}),
        (
          'progress_backfill_planned',
          {'entityType': studyTimeDayEntityType, 'rows': '1'},
        ),
      ], from: mark);
      expect(await a.dailyTotal(_day), 12000);

      final b = await device('B');
      await b.start();
      expect(await b.dailyTotal(_day), 12000);
    });

    test('身份重置后旧拥有者行保留不再上传，新增写入记入新身份，不重复计算', () async {
      final a = await device('A');
      final b = await device('B');
      await a.start();
      await b.start();
      await a.study(_day, StudyStage.retell, milliseconds: 40000);
      await a.sync();
      final oldClient = await a.clientId();

      // 同步身份与服务端不一致时的重置：删除该账号的同步记录后重新建立会话。
      await a.service.dispose();
      await a.repository.deleteSyncState(userId: 'user-a');
      a.service = a.createService();
      await a.start();
      final newClient = await a.clientId();
      expect(newClient, isNot(oldClient));
      expect(await a.dailyTotal(_day), 40000);

      await a.study(_day, StudyStage.retell, milliseconds: 5000);
      await a.sync();
      await b.sync();
      for (final item in [a, b]) {
        expect(await item.dailyTotal(_day), 45000, reason: item.name);
      }
      expect(
        server.dataOf(
          studyTimeDayEntityType,
          '$oldClient/2026-12-02',
        )!['studyTimeMs'],
        40000,
      );
      expect(
        server.dataOf(
          studyTimeDayEntityType,
          '$newClient/2026-12-02',
        )!['studyTimeMs'],
        5000,
      );
      expect(
        server.sent.where(
          (mutation) =>
              studyTimeEntityTypes.contains(mutation.entityType) &&
              mutation.naturalKey.startsWith(newClient) &&
              mutation.data['studyTimeMs'] == 45000,
        ),
        isEmpty,
      );
    });

    test('退出登录只清凭证，保留学习时长与同步身份；重新登录后补传退出期间的时长', () async {
      final a = await device('A');
      final b = await device('B');
      await a.start();
      await b.start();
      await a.study(_day, StudyStage.retell, milliseconds: 30000);
      await b.study(_day, StudyStage.blindListen, milliseconds: 2000);
      await a.sync();
      await b.sync();
      await a.sync();
      expect(await a.dailyTotal(_day), 32000);
      final clientId = (await a.repository.getOrCreateClient('user-a')).scope.clientId;

      final pushes = server.sent.length;
      await a.service.signOut(
        syncFirst: false,
        signOut: () async => a.userId = null,
      );
      expect(await a.dailyTotal(_day), 32000);
      expect(server.sent.length, pushes);
      // 退出期间的学习记在占位拥有者下，不入队。
      await a.study(_day, StudyStage.retell, milliseconds: 1000);
      expect(await a.dailyTotal(_day), 33000);

      a.userId = 'user-a';
      await a.restartService();
      await a.start();
      await a.sync();
      expect(
        (await a.repository.getOrCreateClient('user-a')).scope.clientId,
        clientId,
      );
      expect(await a.pendingCount(), 0);
      expect(server.sent.length, greaterThan(pushes));
      await b.sync();
      expect(await b.dailyTotal(_day), 33000);
    });

    test('升级补录：旧计划没有学习时长实体时完整拉取并上传本机存量，重启不重复上传', () async {
      final a = await device('A');
      await a.start();
      final client = await a.repository.getOrCreateClient('user-a');
      // 模拟升级前：首次同步已完成，但计划未纳入学习时长实体。
      final legacyPlan = InitialSyncPlan(
        strategy: InitialSyncStrategy.merge,
        entityTypes: {'collection_subscription'},
      );
      await (a.database.update(
        a.database.syncClientStates,
      )..where((row) => row.userId.equals('user-a'))).write(
        SyncClientStatesCompanion(
          initialSyncPlanJson: Value(legacyPlan.encode()),
        ),
      );
      // 升级前的学习：计划未纳入学习时长，因此只写本机。
      await a.study(_day, StudyStage.retell, milliseconds: 7000);
      await a.study(_day, StudyStage.blindListen, milliseconds: 3000);
      expect(await a.pendingCount(), 0);

      // 另一台设备升级前已上传过时长（旧 Cursor 之前的存量）。
      server.applyRemoteData(
        studyTimeDayEntityType,
        'client-B-legacy/2026-12-02',
        {
          'clientId': 'client-B-legacy',
          'localDate': '2026-12-02',
          'studyTimeMs': 1000,
          'inputTimeMs': 0,
          'outputTimeMs': 0,
          'inputWords': 0,
          'outputWords': 0,
          'newWords': 0,
        },
      );

      final mark = logs.mark;
      await a.restartService();
      await a.start();
      await a.sync();
      logs.expectInOrder([
        ('entity_bootstrap', {'count': '2'}),
        (
          'progress_backfill_planned',
          {
            'entityType': studyTimeDayEntityType,
            'upgrade': 'true',
            'rows': '1',
          },
        ),
        (
          'progress_backfill_planned',
          {
            'entityType': studyTimeStageDayEntityType,
            'upgrade': 'true',
            'rows': '2',
          },
        ),
        ('entity_backfill_planned', {'count': '2'}),
      ], from: mark);
      final key = '${client.scope.clientId}/2026-12-02';
      expect(server.dataOf(studyTimeDayEntityType, key)!['studyTimeMs'], 10000);
      expect(
        server.dataOf(
          studyTimeStageDayEntityType,
          '$key/retell',
        )!['studyTimeMs'],
        7000,
      );
      expect(await a.dailyTotal(_day), 11000);
      final plan = InitialSyncPlan.decode(
        (await a.repository.requireClient(client.scope)).initialSyncPlanJson!,
      );
      expect(plan.entityTypes, containsAll(studyTimeEntityTypes));

      final pushes = server.sent.length;
      await a.restartService();
      await a.start();
      await a.sync();
      expect(server.sent.length, pushes);
    });

    test('同步开关关闭期间的学习只写本机，重新开启后的会话对账补传', () async {
      final a = await device('A');
      await a.start();
      await a.study(_day, StudyStage.retell, milliseconds: 1000);
      await a.sync();
      a.enabled = false;
      await a.service.setEnabled(false);
      await a.study(_day, StudyStage.retell, milliseconds: 2000);
      await a.study(_nextDay, StudyStage.blindListen, milliseconds: 4000);
      expect(await a.pendingCount(), 0);

      a.enabled = true;
      final mark = logs.mark;
      await a.restartService();
      await a.start();
      await a.sync();
      logs.expectInOrder([
        (
          'progress_reconciled',
          {'entityType': studyTimeDayEntityType, 'rows': '2'},
        ),
        (
          'progress_reconciled',
          {'entityType': studyTimeStageDayEntityType, 'rows': '2'},
        ),
      ], from: mark);
      final clientA = await a.clientId();
      expect(
        server.dataOf(
          studyTimeDayEntityType,
          '$clientA/2026-12-02',
        )!['studyTimeMs'],
        3000,
      );
      expect(
        server.dataOf(
          studyTimeStageDayEntityType,
          '$clientA/2026-12-03/blindListen',
        )!['studyTimeMs'],
        4000,
      );
      expect(await a.pendingCount(), 0);
    });

    test('重新开启同步后，对账补传的修改立即上传，不等定时轮询', () async {
      final a = await device('A');
      await a.start();
      await a.study(_day, StudyStage.retell, milliseconds: 1000);
      await a.sync();
      a.enabled = false;
      await a.service.setEnabled(false);
      await a.study(_day, StudyStage.retell, milliseconds: 2000);
      expect(await a.pendingCount(), 0);

      a.enabled = true;
      final mark = logs.mark;
      // 不手动触发同步：补传须由对账自身发起，而不是等 30 秒一次的轮询。
      await a.service.setEnabled(true);
      final deadline = DateTime.now().add(const Duration(seconds: 5));
      while (logs.count('progress_reconciled', from: mark) < 2 ||
          await a.pendingCount() > 0) {
        if (DateTime.now().isAfter(deadline)) {
          fail('对账补传未立即上传:\n${logs.describe(from: mark)}');
        }
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      final clientA = await a.clientId();
      expect(
        server.dataOf(
          studyTimeDayEntityType,
          '$clientA/2026-12-02',
        )!['studyTimeMs'],
        3000,
      );
    });

    test('学习中的轮询不上传学习时长，学习结束时一次上传', () async {
      final a = await device('A');
      await a.start();
      await a.study(_day, StudyStage.retell, milliseconds: 1000);
      await a.sync();
      final clientA = await a.clientId();
      final pushes = server.calls.where((call) => call == 'push').length;

      for (var i = 0; i < 3; i++) {
        await a.study(_day, StudyStage.retell, milliseconds: 1000);
        await a.service.requestSync(reason: 'poll', uploadDeferred: false);
      }
      expect(server.calls.where((call) => call == 'push'), hasLength(pushes));
      expect(
        server.dataOf(studyTimeDayEntityType, '$clientA/2026-12-02'),
        containsPair('studyTimeMs', 1000),
      );

      await a.service.requestSync(reason: 'study_session_end');
      // 每日与分阶段两条合计一次 Push 上传。
      expect(server.pushBatches.last, 2);
      expect(
        server.calls.where((call) => call == 'push'),
        hasLength(pushes + 1),
      );
      expect(
        server.dataOf(studyTimeDayEntityType, '$clientA/2026-12-02'),
        containsPair('studyTimeMs', 4000),
      );
      expect(await a.pendingCount(), 0);
    });

    test('同步开关关闭时学习时长只写本机，合计与改动前一致', () async {
      final a = await device('A', enabled: false);
      await a.start();
      await a.study(_day, StudyStage.retell, milliseconds: 9000);
      await a.study(_day, StudyStage.retell, milliseconds: 1000);
      expect(await a.pendingCount(), 0);
      expect(server.sent, isEmpty);
      expect(await a.dailyTotal(_day), 10000);
      expect(await a.stageTotals(_day), {StudyStage.retell: 10000});
    });
  });
}
