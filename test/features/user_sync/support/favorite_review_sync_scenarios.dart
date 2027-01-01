import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:echo_loop/database/app_database.dart'
    show AudioItemsCompanion, SavedWordsCompanion, SyncClientStatesCompanion;
import 'package:echo_loop/features/memory_scheduler/domain/memory_rating.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_schedule.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_review_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/favorite_sync_model.dart';
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/domain/user_sync_settings.dart';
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

    test('设备 A 复习收藏后，设备 B 得到相同的调度快照并独立评分', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      a.now = a.now.add(const Duration(hours: 1));
      await a.review(subject);
      await a.sync();

      expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNotNull);
      expect(await a.pendingCount(), 0);

      final b = await device('B');
      final mark = logs.mark;
      await b.start();

      final remote = await b.scheduleOf(b.sentenceSubject(_sentence));
      expectSameSchedule(await a.scheduleOf(subject), remote);
      expect(remote!.status, MemoryScheduleStatus.active);
      final eventsA = await a.eventsOf(subject);
      final eventsB = await b.eventsOf(b.sentenceSubject(_sentence));
      expect(eventsA, hasLength(1));
      expect(eventsB, isEmpty);
      logs.expectInOrder([
        ('progress_projected', {'entityType': favoriteReviewEntityType}),
      ], from: mark);
      // 当前设备声明支持复习快照。
      expect(
        server.declaredEntityTypes.last,
        contains(favoriteReviewEntityType),
      );
      // 无变化的轮询不再重复投影。
      final idle = logs.mark;
      await b.sync();
      expect(logs.count('progress_projected', from: idle), 0);
      b.now = a.now.add(const Duration(days: 1));
      final subjectB = b.sentenceSubject(_sentence);
      await b.review(subjectB);
      await b.sync();
      expect((await b.scheduleOf(subjectB))!.reviewCount, 2);
      expect(await b.eventsOf(subjectB), hasLength(1));
      await a.sync();
      expectSameSchedule(
        await a.scheduleOf(subject),
        await b.scheduleOf(subjectB),
      );
      expect(await a.eventsOf(subject), hasLength(1));
    });

    test('关闭同步期间取消收藏：重新开启后删除上传，不被云端基线恢复', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.sync();
      final b = await device('B');
      await b.start();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNotNull);

      a.enabled = false;
      await a.service.setEnabled(false);
      await a.removeSentence(_sentence);
      // 关闭期间只记录操作，不上传。
      expect(await a.pendingCount(), 1);
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNotNull);

      a.enabled = true;
      final mark = logs.mark;
      await a.service.setEnabled(true);
      await a.sync();

      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNull);
      // 删除经 Pull 确认后仍留在本机回收站，不从基线恢复为有效收藏。
      expect(
        (await a.favorites.bookmarkByMemorySubjectId(_sentence))?.deletedAt,
        isNotNull,
      );
      expect(
        (await a.scheduleOf(a.sentenceSubject(_sentence)))!.status,
        MemoryScheduleStatus.archived,
      );
      expect(await a.pendingCount(), 0);
      logs.expectInOrder([
        ('push_result', {'entityType': favoriteSentenceEntityType}),
      ], from: mark);

      await b.sync();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
    });

    test('取消收藏同步完成后仍在本机回收站，恢复后重新同步到其它设备', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.sync();
      final b = await device('B');
      await b.start();

      await a.removeSentence(_sentence);
      await a.sync();
      // 后续每轮同步都会重新投影完整基线，回收站不能因此被清空。
      await a.sync();
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNull);
      expect(
        (await a.favorites.bookmarkByMemorySubjectId(_sentence))?.deletedAt,
        isNotNull,
      );
      await b.sync();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);

      await a.restoreSentence(_sentence);
      await a.sync();
      await b.sync();
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNotNull);
      for (final item in [a, b]) {
        final row = await item.favorites.bookmarkByMemorySubjectId(_sentence);
        expect(row, isNotNull);
        expect(row!.deletedAt, isNull);
        expect(
          (await item.scheduleOf(item.sentenceSubject(_sentence)))!.status,
          MemoryScheduleStatus.active,
        );
      }
      expect(await a.pendingCount(), 0);
    });

    for (final (name, audioId, syncBeforeResave) in const [
      ('删除已同步，再从本地导入素材收藏', 'imported', true),
      ('删除尚未上传，就从本地导入素材收藏', 'imported', false),
      ('删除已同步，再从词典页无来源收藏', null, true),
    ]) {
      test('仅本机的收藏不被旧的云端删除清除：$name', () async {
        const word = 'serendipity';
        const phrase = 'in fact';
        final a = await device('A');
        await a.addImportedAudio('imported');
        await a.start();
        await a.saveVocabulary(word: word, phrase: phrase, audioId: 'audio-1');
        await a.sync();
        final b = await device('B');
        await b.start();
        expect(await b.favorites.savedWordByKey(word), isNotNull);

        await a.removeVocabulary(word: word, phrase: phrase);
        if (syncBeforeResave) await a.sync();
        // 清空回收站：意群重新收藏时不再沿用原来的社区来源。
        await a.database.savedWordDao.permanentlyDeleteAllDeleted();
        await a.database.savedSenseGroupDao.permanentlyDeleteAllDeleted();
        await a.saveVocabulary(word: word, phrase: phrase, audioId: audioId);
        await a.sync();
        // 无变化的轮询会跳过投影；用一次无关的收藏触发完整基线重新投影。
        await a.favoriteSentence(_sentence);
        await a.sync();

        expect(server.dataOf(favoriteWordEntityType, word), isNull);
        expect(server.dataOf(favoriteSenseGroupEntityType, phrase), isNull);
        final savedWord = await a.favorites.savedWordByKey(word);
        final savedPhrase = await a.favorites.senseGroupByKey(phrase);
        expect(savedWord, isNotNull);
        expect(savedWord!.deletedAt, isNull);
        expect(savedWord.audioItemId, audioId);
        // 词典页只能收藏单词，意群必须有来源音频。
        expect(savedPhrase, audioId == null ? isNull : isNotNull);
        expect(savedPhrase?.deletedAt, isNull);
        expect(await a.pendingCount(), 0);

        // 取消收藏仍照常同步到其它设备。
        await b.sync();
        expect(await b.favorites.savedWordByKey(word), isNull);
        expect(await b.favorites.senseGroupByKey(phrase), isNull);

        // 之后改从社区素材收藏，恢复正常同步。
        await a.saveVocabulary(word: word, phrase: phrase, audioId: 'audio-1');
        await a.sync();
        await b.sync();
        expect(await b.favorites.savedWordByKey(word), isNotNull);
      });
    }

    test('未下载字幕的设备直接显示来源句，取消再恢复不丢失云端文字', () async {
      const word = 'look forward to';
      const phrase = 'in fact';
      final a = await device('A');
      await a.start();
      await a.saveVocabulary(word: word, phrase: phrase, audioId: 'audio-1');
      await a.sync();

      // B 只有素材条目，没有音频文件与字幕。
      final b = await device('B');
      await b.start();
      expect(
        (await b.favorites.savedWordByKey(word))?.sentenceText,
        'Hello there.',
      );
      expect(
        (await b.favorites.senseGroupByKey(phrase))?.sentenceText,
        'Hello there.',
      );

      await b.removeVocabulary(word: word, phrase: phrase);
      await b.sync();
      await b.restoreVocabulary(word: word, phrase: phrase);
      await b.sync();
      expect(
        server.dataOf(favoriteWordEntityType, word)?['sentenceText'],
        'Hello there.',
      );
      expect(
        server.dataOf(favoriteSenseGroupEntityType, phrase)?['sentenceText'],
        'Hello there.',
      );
    });

    test('旧版本删除素材后留下的词汇仍跟随其它设备取消收藏', () async {
      const word = 'serendipity';
      const phrase = 'in fact';
      final a = await device('A');
      await a.start();
      await a.saveVocabulary(word: word, phrase: phrase, audioId: 'audio-1');
      await a.sync();
      final b = await device('B');
      await b.start();

      // 旧版本只删除素材，词汇保留并置空来源。
      await a.database.audioItemDao.hardDeleteMany({'audio-1'});
      expect((await a.favorites.savedWordByKey(word))!.audioItemId, isNull);
      await a.sync();
      expect(await a.favorites.savedWordByKey(word), isNotNull);

      await b.removeVocabulary(word: word, phrase: phrase);
      await b.sync();
      await a.sync();
      expect(await a.favorites.savedWordByKey(word), isNull);
      expect(await a.favorites.senseGroupByKey(phrase), isNull);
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
      expect(await b.eventsOf(remoteSubject), isEmpty);
    });

    test('两台设备离线各自复习：快照取排序键较大者，评分只保留在各自设备', () async {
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
      expect(eventsA, hasLength(2));
      expect(eventsB.single.rating, MemoryRating.again);
      expect(await a.pendingCount(), 0);
      expect(await b.pendingCount(), 0);
    });

    test('A 删除收藏后：云端级联删除快照，B 归档调度且没有远端评分事件', () async {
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
      expect(await b.eventsOf(subjectB), isEmpty);
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
    });

    for (final (name, rebuildBaseline)
        in <
          (
            String,
            Future<void> Function(ReviewSyncDevice device, MemoryServer server),
          )
        >[
          (
            '升级后重建基线',
            (device, _) async {
              final client = await device.repository.getOrCreateClient(
                'user-a',
              );
              await device.repository.requireBootstrap(client.scope);
            },
          ),
          ('Cursor 过期', (_, server) async => server.expiredPulls = 1),
        ]) {
      test('B 漏收收藏删除后$name：不阻断同步，待传复习照常上传，重新收藏后恢复', () async {
        const word = 'serendipity';
        final a = await device('A');
        await a.start();
        final subject = await a.favoriteSentence(_sentence);
        await a.review(subject);
        await a.favoriteWord(word);
        await a.sync();
        final b = await device('B');
        await b.start();
        final subjectB = b.sentenceSubject(_sentence);

        // B 离线期间，A 删除收藏句；B 复习了该句和另一个单词。
        await a.removeSentence(_sentence);
        await a.sync();
        b.now = b.now.add(const Duration(days: 1));
        server.offline = true;
        await b.review(subjectB);
        await b.review((await b.wordSubject(word))!);
        server.offline = false;
        expect(await b.pendingCount(), 2);

        await rebuildBaseline(b, server);
        final mark = logs.mark;
        await b.sync();

        expect(logs.count('bootstrap_done', from: mark), 1);
        expect(await b.pendingCount(), 0);
        expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
        expect(
          (await b.scheduleOf(subjectB))!.status,
          MemoryScheduleStatus.archived,
        );
        expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNull);
        expect(
          server.dataOf(favoriteReviewEntityType, 'word/$word')!['reviewCount'],
          1,
        );

        // 重启后不再重建，删除记录留在基线中也不影响后续同步。
        await b.restartService();
        await b.start();
        await b.sync();
        expect(logs.count('bootstrap_done', from: mark), 1);

        await a.restoreSentence(_sentence);
        await a.sync();
        await b.sync();
        expect(
          await b.favorites.bookmarkByMemorySubjectId(_sentence),
          isNotNull,
        );
        expect(
          (await b.scheduleOf(subjectB))!.status,
          MemoryScheduleStatus.active,
        );
      });
    }

    test('A 取消订阅合集：随音频删除的收藏同步删除，B 移除收藏，音频再到达也不恢复', () async {
      const collectionRemoteId = '5d6e7f80-91a2-4b3c-8d4e-5f6a7b8c9d0e';
      final a = await device('A');
      await a.addCommunityCollection('collection-a', collectionRemoteId);
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.saveVocabulary(
        word: 'serendipity',
        phrase: 'in fact',
        audioId: 'audio-1',
      );
      await a.sync();
      final b = await device('B');
      await b.start();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNotNull);
      expect(await b.favorites.savedWordByKey('serendipity'), isNotNull);
      expect(await b.favorites.senseGroupByKey('in fact'), isNotNull);

      final mark = logs.mark;
      await a.service.unsubscribe('collection-a');
      // 收藏随音频删除，删除前已入队云端删除。
      expect(await a.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      expect(await a.favorites.savedWordByKey('serendipity'), isNull);
      expect(await a.favorites.senseGroupByKey('in fact'), isNull);
      logs.expectInOrder([
        ('favorite_audio_removal_enqueued', {'audios': '1', 'deletes': '3'}),
      ], from: mark);
      await a.sync();
      expect(server.dataOf(favoriteWordEntityType, 'serendipity'), isNull);
      expect(server.dataOf(favoriteSenseGroupEntityType, 'in fact'), isNull);
      expect(server.dataOf('favorite_sentence', _sentence), isNull);
      expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNull);
      expect(await a.pendingCount(), 0);

      await b.sync();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      expect(await b.favorites.savedWordByKey('serendipity'), isNull);
      expect(await b.favorites.senseGroupByKey('in fact'), isNull);
      expect(
        (await b.scheduleOf(b.sentenceSubject(_sentence)))!.status,
        MemoryScheduleStatus.archived,
      );

      // A 重新订阅、音频再次到达：云端已无该收藏，不会被待挂载补投影复活。
      await a.addAudio();
      await a.sync();
      expect(await a.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      expect(await a.favorites.savedWordByKey('serendipity'), isNull);
      expect(await a.favorites.senseGroupByKey('in fact'), isNull);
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
      expect(await b.eventsOf(subjectB), isEmpty);
    });

    test('云端收藏已删除：快照被拒绝不重试，保留本机调度，评分仅保留在本机', () async {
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

      final mark = logs.mark;
      await a.restartService();
      await a.start();

      logs.expectInOrder([
        ('entity_bootstrap', {'count': '1'}),
        (
          'progress_backfill_planned',
          {'entityType': favoriteReviewEntityType, 'snapshots': '1'},
        ),
        ('entity_backfill_planned', {'count': '1'}),
      ], from: mark);
      expect(
        server.dataOf(favoriteReviewEntityType, _snapshotKey)!['reviewCount'],
        2,
      );
      expect(await a.eventsOf(subject), hasLength(2));
      final plan = InitialSyncPlan.decode(
        (await a.repository.requireClient(client.scope)).initialSyncPlanJson!,
      );
      expect(plan.entityTypes, contains(favoriteReviewEntityType));

      final pushes = server.sent.length;
      await a.restartService();
      await a.start();
      expect(server.sent.length, pushes);
      expect(logs.count('entity_bootstrap', from: mark), 1);
    });

    test('计划残留已关闭的收藏实体：会话建立时移出计划，新收藏与对账都只留本机，重新开启后补传', () async {
      const second = '5b6f0c1a-2d3e-4f5a-8b9c-0d1e2f3a4b5c';
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.sync();
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNotNull);

      // 早于类别开关的旧计划包含全部实体，设置却只开启合集：重启时不经过 setCategories。
      a.categories = {UserSyncCategory.collections};
      final mark = logs.mark;
      await a.restartService();
      await a.start();
      logs.expectInOrder([
        ('entities_excluded', {'count': '4'}),
        ('session_start', {}),
      ], from: mark);
      final client = await a.repository.getOrCreateClient('user-a');
      expect(
        InitialSyncPlan.decode(client.initialSyncPlanJson!).entityTypes,
        isNot(contains(favoriteSentenceEntityType)),
      );

      await a.favoriteSentence(second);
      expect(await a.pendingCount(), 0);
      // 重启后的会话对账同样不能上传关闭类别的本机数据。
      await a.restartService();
      await a.start();
      await a.sync();
      expect(await a.pendingCount(), 0);
      expect(server.dataOf(favoriteSentenceEntityType, second), isNull);

      a.categories = UserSyncCategory.values.toSet();
      await a.restartService();
      await a.start();
      await a.sync();
      expect(server.dataOf(favoriteSentenceEntityType, second), isNotNull);
      expect(await a.pendingCount(), 0);
    });

    test('重新开启收藏同步只补拉收藏实体，其它类别的基线与 Cursor 不受影响', () async {
      const collection = '0d6f3c2a-8b1e-4c5d-9a7f-2e3b4c5d6e7f';
      const second = '5b6f0c1a-2d3e-4f5a-8b9c-0d1e2f3a4b5c';
      server.applyRemote(collection, subscribe: true);
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.sync();

      a.categories = {UserSyncCategory.collections};
      await a.restartService();
      await a.start();
      // 关闭期间其它设备新增收藏，A 的共享 Cursor 越过这条变化。
      final b = await device('B');
      await b.start();
      await b.favoriteSentence(second);
      await b.sync();
      await a.sync();
      final scope = (await a.repository.getOrCreateClient('user-a')).scope;
      Future<(int, bool)> baselineOf(String entityType, String key) async {
        final record = (await a.repository.authoritativeRecords(scope))
            .singleWhere(
              (record) =>
                  record.entityType == entityType && record.naturalKey == key,
            );
        return (record.serverVersion, record.deleted);
      }

      final collectionBaseline = await baselineOf(
        'collection_subscription',
        collection,
      );
      final cursor = (await a.repository.requireClient(scope)).pullCursor;
      final bootstraps = server.bootstrapEntityTypes.length;
      final pushes = server.sent.length;

      a.categories = UserSyncCategory.values.toSet();
      await a.restartService();
      await a.start();
      await a.sync();

      expect(server.bootstrapEntityTypes.sublist(bootstraps), [
        UserSyncCategory.favorites.entityTypes,
      ]);
      expect(
        (await a.repository.requireClient(scope)).pullCursor,
        greaterThanOrEqualTo(cursor),
      );
      expect(
        await baselineOf('collection_subscription', collection),
        collectionBaseline,
      );
      expect(
        (await baselineOf(favoriteSentenceEntityType, second)).$2,
        isFalse,
      );
      expect(await a.scheduleOf(a.sentenceSubject(second)), isNotNull);
      expect(server.sent.length, pushes);
      expect(await a.pendingCount(), 0);
    });

    test('网盘文件上的收藏与播客一样同步：另一设备未列出目录时随占位条目出现', () async {
      final a = await device('A');
      await a.addCloudCollection();
      await a.addCloudItem('cloud-item', '1.mp3');
      await a.start();
      await a.favoriteSentence(_sentence, audioId: 'cloud-item');
      await a.saveVocabulary(
        word: 'run',
        phrase: 'in fact',
        audioId: 'cloud-item',
      );
      await a.sync();
      final payload = server.dataOf(favoriteSentenceEntityType, _sentence)!;
      expect(payload['audioSource'], 'cloud_drive');
      expect(payload['sentenceText'], 'Hello there.');

      final b = await device('B');
      await b.start();
      expect(
        await b.favorites.bookmarkByMemorySubjectId(_sentence),
        isNull,
        reason: '合集尚未到达',
      );
      await b.addCloudCollection();
      // 重启后的会话对账不能把待挂载的收藏当作本机删除。
      await b.restartService();
      await b.start();
      await b.sync();
      final bookmark = await b.favorites.bookmarkByMemorySubjectId(_sentence);
      expect(bookmark?.sentenceText, 'Hello there.');
      expect(
        (await b.favorites.savedWordByKey('run'))?.sentenceText,
        'Hello there.',
      );
      expect(
        (await b.favorites.senseGroupByKey('in fact'))?.sentenceText,
        'Hello there.',
      );
      final item = await b.database.audioItemDao.getById(bookmark!.audioItemId);
      expect(item!.podcastEnclosureUrl, 'cloud://baidu/123456/1.mp3');
      await b.restartService();
      await b.start();
      await b.sync();
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNotNull);
      expect(await b.pendingCount(), 0);
    });

    test('升级：旧版本基线缺少网盘来源时重建一次，补上其它设备的收藏并上传本机存量', () async {
      final a = await device('A');
      await a.addCloudCollection();
      await a.addCloudItem('cloud-item', '1.mp3');
      await a.start();
      // 云端曾删除同名单词；本机随后从网盘材料重新收藏，旧版本认为不可同步，没有入队。
      final wordData = {
        'word': 'run',
        ...CommunityAudioIdentity(reviewRemoteAudio).toFields(),
        'startMs': 1000,
        'endMs': 3000,
        'sentenceText': null,
      };
      server.applyRemoteData(favoriteWordEntityType, 'run', wordData);
      server.applyRemoteData(favoriteWordEntityType, 'run', null);
      await a.sync();
      a.ownerUserId = null;
      await a.favoriteWord('run', audioId: 'cloud-item');
      a.ownerUserId = a.userId;
      // 旧版本拉取时服务端不下发其它设备的网盘收藏，Cursor 已越过它。
      server.applyRemoteData(favoriteSentenceEntityType, _sentence, {
        'memorySubjectId': _sentence,
        ...CloudDriveAudioIdentity(
          folderKey: 'baidu:123456:/英语/BBC',
          fileId: '2.mp3',
        ).toFields(),
        'startMs': 1000,
        'endMs': 3000,
        'sentenceText': null,
      });
      final client = await a.repository.getOrCreateClient('user-a');
      final plan = InitialSyncPlan.decode(client.initialSyncPlanJson!);
      await (a.database.update(
        a.database.syncClientStates,
      )..where((row) => row.userId.equals('user-a'))).write(
        SyncClientStatesCompanion(
          pullCursor: Value(server.version),
          initialSyncPlanJson: Value(
            jsonEncode({
              'strategy': plan.strategy.name,
              'entityTypes': plan.entityTypes.toList(),
            }),
          ),
        ),
      );

      final mark = logs.mark;
      await a.restartService();
      await a.start();
      await a.sync();

      logs.expectInOrder([
        ('bootstrap_required', {}),
        ('baseline_outdated', {}),
        ('favorite_reconciled', {'uploads': '1'}),
        ('bootstrap_done', {}),
      ], from: mark);
      expect(await a.favorites.bookmarkByMemorySubjectId(_sentence), isNotNull);
      expect((await a.favorites.savedWordByKey('run'))?.deletedAt, isNull);
      expect(server.dataOf(favoriteWordEntityType, 'run'), isNotNull);
      expect(await a.pendingCount(), 0);

      await a.restartService();
      await a.start();
      expect(logs.count('baseline_outdated', from: mark), 1);
      expect(logs.count('bootstrap_done', from: mark), 1);
    });

    test('用户选择首次同步方式之前，云端网盘收藏不写入本机', () async {
      final a = await device('A');
      await a.addCloudCollection();
      await a.addCloudItem('cloud-item', '1.mp3');
      await a.start();
      await a.favoriteSentence(_sentence, audioId: 'cloud-item');
      await a.sync();

      // 本机已有可同步的收藏，须由用户选择。
      final b = await device('B');
      await b.addCloudCollection();
      await b.favoriteWord('mine');
      await b.service.onSessionChanged(b.userId);
      expect(b.service.state.awaitingChoice, isTrue);
      expect(
        await b.database.select(b.database.audioItems).get(),
        hasLength(1),
      );
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);

      await b.service.chooseInitialStrategy(InitialSyncStrategy.merge);
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNotNull);
    });

    test('升级后以关闭同步启动、首次同步未完成：重新开启时先上传本机存量再重建基线', () async {
      final a = await device('A');
      await a.addCloudCollection();
      await a.addCloudItem('cloud-item', '1.mp3');
      await a.start();
      // 基线中有同名单词的删除记录；本机收藏由旧版本留在本机，没有入队。
      server.applyRemoteData(favoriteWordEntityType, 'run', {
        'word': 'run',
        ...CommunityAudioIdentity(reviewRemoteAudio).toFields(),
        'startMs': 1000,
        'endMs': 3000,
        'sentenceText': null,
      });
      server.applyRemoteData(favoriteWordEntityType, 'run', null);
      await a.sync();
      a.enabled = false;
      a.ownerUserId = null;
      await a.favoriteWord('run', audioId: 'cloud-item');
      a.ownerUserId = a.userId;
      final client = await a.repository.getOrCreateClient('user-a');
      final plan = InitialSyncPlan.decode(client.initialSyncPlanJson!);
      await (a.database.update(
        a.database.syncClientStates,
      )..where((row) => row.userId.equals('user-a'))).write(
        SyncClientStatesCompanion(
          firstSyncCompleted: const Value(false),
          initialSyncPlanJson: Value(
            jsonEncode({
              'strategy': plan.strategy.name,
              'entityTypes': plan.entityTypes.toList(),
            }),
          ),
        ),
      );
      await a.restartService();
      await a.start();

      a.enabled = true;
      final mark = logs.mark;
      await a.service.setEnabled(true);
      await a.sync();

      logs.expectInOrder([
        ('favorite_reconciled', {'uploads': '1'}),
        ('bootstrap_done', {}),
      ], from: mark);
      expect(await a.favorites.savedWordByKey('run'), isNotNull);
      expect(server.dataOf(favoriteWordEntityType, 'run'), isNotNull);
      expect(await a.pendingCount(), 0);
    });

    test('设备 A 编辑显示文本后，尚不知情的设备 B 上传同一单词，两端都保留编辑', () async {
      final a = await device('A');
      final b = await device('B');
      await a.start();
      await b.start();
      await a.favoriteWord('hold on');
      await a.database.transaction(() async {
        await a.database.savedWordDao.updateDisplayText(
          'hold on',
          'hold on ...',
        );
        await a.favoriteOutbox.wordChanged('hold on');
      });
      await a.sync();

      // B 在拉取前从另一处来源句收藏了同一单词，内容不同，云端会产生新版本。
      await b.favoriteWord('hold on');
      await b.database.transaction(() async {
        await b.database
            .update(b.database.savedWords)
            .write(const SavedWordsCompanion(sentenceEndMs: Value(4000)));
        await b.favoriteOutbox.wordChanged('hold on');
      });
      await b.sync();
      await b.sync();
      await a.sync();

      expect(
        server.dataOf(favoriteWordEntityType, 'hold on')?['displayText'],
        'hold on ...',
      );
      for (final item in [a, b]) {
        final word = (await item.favorites.savedWordByKey('hold on'))!;
        expect(word.displayText, 'hold on ...', reason: item.name);
        expect(word.sentenceEndMs, 4000, reason: item.name);
        expect(await item.pendingCount(), 0);
      }
    });

    test('素材在同步循环之后才到达：重启对账不删除尚未显示的收藏', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.favoriteWord('hello');
      await a.sync();

      final b = await device('B', withAudio: false);
      await b.start();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      // 素材到达后、下一轮同步前重启：本机从未写入过这些收藏，不能当作本机删除。
      // 与应用启动一致：会员状态返回前同步是关闭的，开启时先对账再拉取。
      await b.addAudio();
      b.enabled = false;
      await b.restartService();
      await b.start();
      b.enabled = true;
      await b.service.setEnabled(true);
      await b.sync();

      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNotNull);
      expect(server.dataOf(favoriteWordEntityType, 'hello'), isNotNull);
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNotNull);
      expect(await b.favorites.savedWordByKey('hello'), isNotNull);
      expect(await b.pendingCount(), 0);
    });

    test('暂停同步期间取消收藏并清空回收站：恢复后仍删除云端，两端不再出现', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.favoriteWord('hello');
      await a.sync();
      final b = await device('B');
      await b.start();

      a.enabled = false;
      await a.service.setEnabled(false);
      await a.removeSentence(_sentence);
      await a.database.transaction(() async {
        await a.database.savedWordDao.removeWord('hello');
        await a.favoriteOutbox.wordChanged('hello');
      });
      await a.emptyRecycleBin();
      // 重启后仍以操作记录为准。
      await a.restartService();
      await a.start();
      a.enabled = true;
      await a.service.setEnabled(true);
      await a.sync();

      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNull);
      expect(server.dataOf(favoriteWordEntityType, 'hello'), isNull);
      expect(await a.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      expect(await a.favorites.savedWordByKey('hello'), isNull);
      expect(await a.pendingCount(), 0);
      await b.sync();
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      expect(await b.favorites.savedWordByKey('hello'), isNull);
    });

    test('暂停同步期间取消后又恢复：恢复同步后两端仍有该收藏', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.sync();
      final b = await device('B');
      await b.start();

      a.enabled = false;
      await a.service.setEnabled(false);
      await a.removeSentence(_sentence);
      await a.restoreSentence(_sentence);
      a.enabled = true;
      await a.service.setEnabled(true);
      await a.sync();
      await b.sync();

      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNotNull);
      for (final device in [a, b]) {
        final row = await device.favorites.bookmarkByMemorySubjectId(_sentence);
        expect(row, isNotNull);
        expect(row!.deletedAt, isNull);
      }
      expect(await a.pendingCount(), 0);
    });

    test('暂停同步期间再次编辑显示文本：恢复后覆盖云端已有的旧编辑', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteWord('hold on');
      await a.editWord('hold on', 'hold on ...');
      await a.sync();

      a.enabled = false;
      await a.service.setEnabled(false);
      await a.editWord('hold on', 'hold on to ...');
      a.enabled = true;
      await a.service.setEnabled(true);
      await a.sync();

      expect(
        server.dataOf(favoriteWordEntityType, 'hold on')!['displayText'],
        'hold on to ...',
      );
      expect(
        (await a.favorites.savedWordByKey('hold on'))!.displayText,
        'hold on to ...',
      );
    });

    test('退出登录期间取消收藏并清空回收站：同一账号再次登录后删除云端', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.sync();
      await a.service.signOut(
        syncFirst: false,
        signOut: () async => a.userId = null,
      );

      await a.removeSentence(_sentence);
      await a.emptyRecycleBin();
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNotNull);

      a.userId = 'user-a';
      await a.start();
      await a.sync();
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNull);
      expect(await a.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      expect(await a.pendingCount(), 0);
    });

    test('升级：旧版本暂停期间取消的收藏补记一次删除，之后不再按回收站推断', () async {
      final a = await device('A');
      await a.start();
      await a.favoriteSentence(_sentence);
      await a.favoriteWord('hello');
      await a.sync();

      // 旧版本：暂停期间取消收藏，只留下回收站中的行，没有操作记录，计划也没有标记。
      a.enabled = false;
      await a.service.setEnabled(false);
      a.ownerUserId = null;
      await a.removeSentence(_sentence);
      a.ownerUserId = a.userId;
      final client = await a.repository.getOrCreateClient('user-a');
      final legacyPlan =
          (jsonDecode(client.initialSyncPlanJson!) as Map<String, Object?>)
            ..remove('recordsPausedFavorites');
      await a.repository.saveInitialPlan(client.scope, jsonEncode(legacyPlan));

      final mark = logs.mark;
      await a.restartService();
      await a.start();
      // 仍处于暂停：补记在会话建立时完成，之后清空回收站不影响结果。
      expect(await a.pendingCount(), 1);
      await a.emptyRecycleBin();
      a.enabled = true;
      await a.service.setEnabled(true);
      await a.sync();
      expect(server.dataOf(favoriteSentenceEntityType, _sentence), isNull);
      expect(server.dataOf(favoriteWordEntityType, 'hello'), isNotNull);

      // 已补记过：没有操作记录的回收站行不再触发云端删除。
      a.ownerUserId = null;
      await a.database.savedWordDao.removeWord('hello');
      a.ownerUserId = a.userId;
      await a.restartService();
      await a.start();
      await a.sync();
      expect(server.dataOf(favoriteWordEntityType, 'hello'), isNotNull);
      expect(logs.count('favorite_unrecorded_deletes', from: mark), 1);
    });

    test('合集内容补全后立即显示收藏，不等下一轮同步', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.review(subject);
      await a.sync();
      server.subscribed = true;

      final b = await device('B', withAudio: false);
      final contentRequested = Completer<void>();
      final contentReady = Completer<void>();
      b.onRefreshContent = (localId) async {
        if (contentRequested.isCompleted) return;
        contentRequested.complete();
        await contentReady.future;
        await b.addAudio();
        await b.database.collectionDao.addAudio(localId, 'audio-1');
      };
      await b.start();
      await contentRequested.future;
      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNull);
      final pulls = server.calls.length;

      final mark = logs.mark;
      contentReady.complete();
      for (var i = 0; i < 100; i++) {
        if (logs.count('local_refresh', from: mark) > 0) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(await b.favorites.bookmarkByMemorySubjectId(_sentence), isNotNull);
      expect(await b.scheduleOf(b.sentenceSubject(_sentence)), isNotNull);
      expect(server.calls.length, pulls, reason: '不需要再次请求同步');
    });

    test('退出登录只清凭证，保留收藏复习状态，不生成云端删除', () async {
      final a = await device('A');
      await a.start();
      final subject = await a.favoriteSentence(_sentence);
      await a.review(subject);
      await a.sync();
      final pushes = server.sent.length;

      await a.service.signOut(
        syncFirst: false,
        signOut: () async => a.userId = null,
      );

      expect(await a.scheduleOf(subject), isNotNull);
      expect(
        await a.database.select(a.database.memoryReviewEvents).get(),
        hasLength(1),
      );
      expect(server.sent.length, pushes);
      expect(server.dataOf(favoriteReviewEntityType, _snapshotKey), isNotNull);
    });
  });
}
