import 'dart:async';
import 'dart:io';

import 'package:echo_loop/features/level_assessment/data/assessment_question_repository.dart';
import 'package:echo_loop/features/level_assessment/data/recent_question_store.dart';
import 'package:echo_loop/features/level_assessment/domain/assessment_question.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers.dart';

void main() {
  late SharedPreferences preferences;
  late Directory temp;
  late FakeDownloader downloader;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    temp = await Directory.systemTemp.createTemp('assessment_test_');
    downloader = FakeDownloader();
  });
  tearDown(() => temp.delete(recursive: true));

  AssessmentQuestionRepository create(
    FakeQuestionApi api, {
    bool isChinaUser = false,
  }) => AssessmentQuestionRepository(
    api: api,
    recent: RecentQuestionStore(preferences),
    downloader: downloader,
    resolveTempDirectory: () async => temp,
    locale: 'zh',
    isChinaUser: isChinaUser,
  );

  test('同一次测评不重复出题，下次测评优先出没做过的题', () async {
    final api = FakeQuestionApi(perLevel: 4);
    final first = create(api);
    final ids = [
      for (var i = 0; i < 2; i++)
        (await first.take([QuestionLevel.a1])).question.id,
    ];
    final second = create(api);
    for (var i = 0; i < 4; i++) {
      ids.add((await second.take([QuestionLevel.a1])).question.id);
    }
    expect(ids.take(4), ['A1-0', 'A1-1', 'A1-2', 'A1-3']);
    expect(ids.skip(2).toSet(), hasLength(4), reason: '同一次测评内不重复');
  });

  test('首选等级用完后改用下一个等级，全部用完时抛出', () async {
    final repository = create(FakeQuestionApi(perLevel: 1));
    const levels = [QuestionLevel.a1, QuestionLevel.a2];
    expect((await repository.take(levels)).question.level, QuestionLevel.a1);
    expect((await repository.take(levels)).question.level, QuestionLevel.a2);
    await expectLater(
      repository.take(levels),
      throwsA(isA<QuestionsExhaustedException>()),
    );
  });

  test('提前加载的题目直接使用，失败时重新获取', () async {
    final api = FakeQuestionApi();
    final repository = create(api)..prefetch([QuestionLevel.b1]);
    await pumpEventQueue();
    await repository.take([QuestionLevel.b1]);
    expect(api.requests, hasLength(1));

    api.isOffline = true;
    repository.prefetch([QuestionLevel.b2]);
    await pumpEventQueue();
    api.isOffline = false;
    expect(
      (await repository.take([QuestionLevel.b2])).question.level,
      QuestionLevel.b2,
    );
  });

  test('按地区选择音频线路，失败时改用另一条', () async {
    await create(FakeQuestionApi(), isChinaUser: true).take([QuestionLevel.a1]);
    expect(downloader.uris.single.host, 'china.test');

    downloader.uris.clear();
    downloader.failingHosts.add('global.test');
    await create(FakeQuestionApi()).take([QuestionLevel.a2]);
    expect(downloader.uris.map((uri) => uri.host), [
      'global.test',
      'china.test',
    ]);
  });

  test('音频下载失败不计为已出题，重试仍可取到', () async {
    downloader.failingHosts.addAll(['global.test', 'china.test']);
    final repository = create(FakeQuestionApi(perLevel: 1));
    await expectLater(repository.take([QuestionLevel.a1]), throwsException);
    downloader.failingHosts.clear();
    expect((await repository.take([QuestionLevel.a1])).question.id, 'A1-0');
  });

  test('近期记录每级最多保留 20 题，单次排除不超过 50 题', () async {
    final store = RecentQuestionStore(preferences);
    for (var i = 0; i < 25; i++) {
      await store.add(questionOf(QuestionLevel.a1, 'A1-$i'));
    }
    expect(store.read(QuestionLevel.a1), hasLength(20));
    expect(store.read(QuestionLevel.a1).last, 'A1-24');
    final api = FakeQuestionApi();
    await create(api).take([QuestionLevel.a1]);
    expect(api.requests.single.excluded.length, lessThanOrEqualTo(50));
  });

  test('开始时清理残留文件，结束时删除本次目录', () async {
    final root = Directory('${temp.path}/level_assessment');
    await File('${root.path}/session_old/a.m4a').create(recursive: true);
    final repository = create(FakeQuestionApi());
    await repository.take([QuestionLevel.a1]);
    expect(Directory('${root.path}/session_old').existsSync(), isFalse);
    expect(root.listSync(), hasLength(1));
    await repository.dispose();
    expect(root.listSync(), isEmpty);
  });

  test('退出后才返回的提前加载，不会删除新一次测评的音频', () async {
    final slowApi = FakeQuestionApi()..gate = Completer<void>();
    final abandoned = create(slowApi)..prefetch([QuestionLevel.a1]);
    await pumpEventQueue();
    await abandoned.dispose();

    final current = create(FakeQuestionApi());
    addTearDown(current.dispose);
    final next = await current.take([QuestionLevel.a1]);
    final session = File(next.audioPath).parent;
    expect(session.existsSync(), isTrue);

    slowApi.gate!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(session.existsSync(), isTrue);
    expect(session.parent.listSync(), hasLength(1), reason: '不留下多余目录');
  });
}
