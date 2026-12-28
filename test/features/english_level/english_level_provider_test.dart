import 'dart:async';

import 'package:echo_loop/features/english_level/data/english_level_api.dart';
import 'package:echo_loop/features/english_level/data/english_level_store.dart';
import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/providers/time_provider.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 按“较晚的设置为准”合并的服务端替身。
class _FakeRemote implements EnglishLevelRemoteDataSource {
  UserEnglishLevel? level;
  bool isOffline = false;
  Completer<void>? gate;
  int fetches = 0;
  final saved = <UserEnglishLevel>[];

  Future<void> _wait() async {
    await gate?.future;
    if (isOffline) throw Exception('offline');
  }

  @override
  Future<UserEnglishLevel?> fetch() async {
    fetches++;
    final result = level;
    await _wait();
    return result;
  }

  @override
  Future<UserEnglishLevel> save(UserEnglishLevel value) async {
    saved.add(value);
    await _wait();
    final current = level;
    return level = current == null || value.setAt.isAfter(current.setAt)
        ? value
        : current;
  }

  @override
  Future<void> delete() async {
    await _wait();
    level = null;
  }
}

UserEnglishLevel _level(EnglishLevel level, DateTime setAt) => UserEnglishLevel(
  low: level,
  high: level,
  source: EnglishLevelSource.manual,
  setAt: setAt,
);

void main() {
  late SharedPreferences preferences;
  late _FakeRemote remote;
  late DateTime now;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    preferences = await SharedPreferences.getInstance();
    remote = _FakeRemote();
    now = DateTime.utc(2026, 12, 25, 10);
  });

  ProviderContainer create() {
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(preferences),
        englishLevelApiProvider.overrideWithValue(remote),
        nowProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  EnglishLevelController controllerOf(ProviderContainer container) =>
      container.read(englishLevelProvider.notifier);

  test('未登录时保存在本机，重启后仍在，登录后上传', () async {
    final first = create();
    await controllerOf(first).onAccountChanged(null);
    controllerOf(first).setManually(EnglishLevel.b1);
    await pumpEventQueue();
    expect(remote.saved, isEmpty);

    final second = create();
    expect(second.read(englishLevelProvider)?.low, EnglishLevel.b1);
    await controllerOf(second).onAccountChanged('user');
    expect(remote.level?.low, EnglishLevel.b1);

    await controllerOf(second).synchronize();
    expect(remote.saved, hasLength(1), reason: '上传成功后不再重复上传');
  });

  test('新设备登录后取回已有水平，退出登录后保留', () async {
    remote.level = _level(EnglishLevel.b2, now);
    final container = create();
    await controllerOf(container).onAccountChanged('user');
    expect(container.read(englishLevelProvider), remote.level);
    await controllerOf(container).onAccountChanged(null);
    expect(container.read(englishLevelProvider), remote.level);
  });

  test('其他设备更晚的设置优先于本机未上传的设置', () async {
    final container = create();
    controllerOf(container).setManually(EnglishLevel.a1);
    remote.level = _level(EnglishLevel.b2, now.add(const Duration(hours: 1)));
    await controllerOf(container).onAccountChanged('user');
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.b2);
  });

  test('离线时修改立即生效，恢复后补传', () async {
    remote.isOffline = true;
    final container = create();
    await controllerOf(container).onAccountChanged('user');
    controllerOf(container).setManually(EnglishLevel.a2);
    await pumpEventQueue();
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.a2);
    expect(EnglishLevelStore(preferences).read()?.isPending, isTrue);

    remote.isOffline = false;
    await controllerOf(container).synchronize();
    expect(remote.level?.low, EnglishLevel.a2);
    expect(EnglishLevelStore(preferences).read()?.isPending, isFalse);
  });

  test('同步失败后每分钟自动重试，成功后停止', () {
    fakeAsync((async) {
      remote.isOffline = true;
      final container = create();
      unawaited(controllerOf(container).onAccountChanged('user'));
      async.flushMicrotasks();
      controllerOf(container).setManually(EnglishLevel.a2);
      async.flushMicrotasks();
      expect(remote.saved, hasLength(1), reason: '离线时上传失败');

      remote.isOffline = false;
      async.elapse(const Duration(minutes: 1));
      async.flushMicrotasks();
      expect(remote.level?.low, EnglishLevel.a2);
      expect(EnglishLevelStore(preferences).read()?.isPending, isFalse);

      async.elapse(const Duration(minutes: 10));
      async.flushMicrotasks();
      expect(remote.saved, hasLength(2), reason: '成功后不再重试');
    });
  });

  test('同步途中再次修改，不会被较早请求的结果覆盖', () async {
    final container = create();
    await controllerOf(container).onAccountChanged('user');
    remote.gate = Completer();
    controllerOf(container).setManually(EnglishLevel.a1);
    await pumpEventQueue();
    controllerOf(container).setManually(EnglishLevel.c1Plus);
    remote.gate!.complete();
    await pumpEventQueue();
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.c1Plus);
    expect(remote.level?.low, EnglishLevel.c1Plus);
  });

  test('请求途中清空本机数据并切换账号，旧账号的水平不会写入新账号', () async {
    remote
      ..level = _level(EnglishLevel.b2, now)
      ..gate = Completer();
    final container = create();
    unawaited(controllerOf(container).onAccountChanged('old'));
    await pumpEventQueue();
    await preferences.remove(EnglishLevelStore.preferenceKey);
    controllerOf(container).clear();
    remote.level = null;
    unawaited(controllerOf(container).onAccountChanged('new'));
    remote.gate!.complete();
    await pumpEventQueue();
    expect(container.read(englishLevelProvider), isNull);
    expect(remote.saved, isEmpty);
    expect(EnglishLevelStore(preferences).read(), isNull);
  });

  test('手动修改保留上次测评时间，且晚于原来的设置', () async {
    final container = create();
    final controller = controllerOf(container)
      ..saveAssessment(low: EnglishLevel.b1, high: EnglishLevel.b2);
    final assessed = container.read(englishLevelProvider)!;
    // 时钟不变或倒退时，新设置仍须晚于旧设置，否则会被服务端忽略。
    now = now.subtract(const Duration(days: 1));
    controller.setManually(EnglishLevel.a1);
    final manual = container.read(englishLevelProvider)!;
    expect(manual.assessedAt, assessed.assessedAt);
    expect(manual.setAt.isAfter(assessed.setAt), isTrue);
  });

  test('首次取回水平失败时不能确认是否已有水平，之后可重试', () async {
    remote.isOffline = true;
    final container = create();
    await controllerOf(container).onAccountChanged('user');
    expect(await controllerOf(container).ensureLoaded(), isFalse);
    remote.isOffline = false;
    expect(await controllerOf(container).ensureLoaded(), isTrue);
    final fetches = remote.fetches;
    expect(await controllerOf(container).ensureLoaded(), isTrue);
    expect(remote.fetches, fetches, reason: '已确认后不再请求');
  });

  test('重置后本机与服务端都没有水平，重启和同步后不会恢复', () async {
    remote.level = _level(EnglishLevel.b1, now);
    final container = create();
    await controllerOf(container).onAccountChanged('user');
    await controllerOf(container).reset();
    expect(container.read(englishLevelProvider), isNull);
    expect(remote.level, isNull);

    final restarted = create();
    await controllerOf(restarted).onAccountChanged('user');
    expect(await controllerOf(restarted).ensureLoaded(), isTrue);
    expect(restarted.read(englishLevelProvider), isNull);
    expect(remote.saved, isEmpty);
  });

  test('服务端删除失败时抛出，本机水平不变', () async {
    remote.level = _level(EnglishLevel.b1, now);
    final container = create();
    await controllerOf(container).onAccountChanged('user');
    remote.isOffline = true;
    await expectLater(controllerOf(container).reset(), throwsException);
    expect(container.read(englishLevelProvider)?.low, EnglishLevel.b1);
    expect(EnglishLevelStore(preferences).read(), isNotNull);
  });

  test('正在上传水平时重置，上传结束后才删除', () async {
    final container = create();
    await controllerOf(container).onAccountChanged('user');
    remote.gate = Completer();
    controllerOf(container).setManually(EnglishLevel.b1);
    final reset = controllerOf(container).reset();
    await pumpEventQueue();
    remote.gate!.complete();
    await reset;
    await pumpEventQueue();
    expect(remote.level, isNull);
    expect(container.read(englishLevelProvider), isNull);
  });

  test('未登录时只重置本机水平', () async {
    remote.level = _level(EnglishLevel.b2, now);
    final container = create();
    await controllerOf(container).onAccountChanged(null);
    controllerOf(container).setManually(EnglishLevel.b1);
    await controllerOf(container).reset();
    expect(container.read(englishLevelProvider), isNull);
    expect(EnglishLevelStore(preferences).read(), isNull);
    expect(remote.level, isNotNull);
  });

  test('本机内容损坏时按未设置处理', () async {
    await preferences.setString(EnglishLevelStore.preferenceKey, '{"level":1}');
    expect(create().read(englishLevelProvider), isNull);
  });
}
