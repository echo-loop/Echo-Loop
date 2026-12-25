import 'dart:io';

import 'package:echo_loop/features/auth/auth_display_provider.dart';
import 'package:echo_loop/features/local_account/application/local_data_reset.dart';
import 'package:echo_loop/features/local_account/data/last_account_store.dart';
import 'package:echo_loop/features/local_account/domain/last_signed_in_account.dart';
import 'package:echo_loop/features/local_account/providers/local_account_providers.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Session _session(String userId, {String? email, String provider = 'email'}) =>
    Session(
      accessToken: 'token-$userId',
      tokenType: 'bearer',
      user: User(
        id: userId,
        appMetadata: {'provider': provider},
        userMetadata: const {},
        aud: 'authenticated',
        email: email,
        createdAt: '2026-01-01T00:00:00Z',
      ),
    );

void main() {
  group('maskAccountEmail', () {
    test('保留用户名前两位和完整域名', () {
      expect(maskAccountEmail('thomas@gmail.com'), 'th***@gmail.com');
      expect(maskAccountEmail('a@x.com'), 'a***@x.com');
      expect(maskAccountEmail(' ab@x.com '), 'a***@x.com');
    });
  });

  test('上次登录账号编码可还原，未知登录方式按未知处理', () {
    const account = LastSignedInAccount(
      userId: 'user-a',
      email: 'a@example.test',
      method: AuthDisplayProvider.google,
    );
    expect(LastSignedInAccount.decode(account.encode()), account);
    expect(
      LastSignedInAccount.decode('{"userId":"u","email":null,"method":"x"}')
          .method,
      AuthDisplayProvider.unknown,
    );
    expect(
      () => LastSignedInAccount.decode('{"userId":""}'),
      throwsFormatException,
    );
  });

  group('LocalAccountController', () {
    late SharedPreferences preferences;
    late ProviderContainer container;

    Future<void> open([Map<String, Object> values = const {}]) async {
      SharedPreferences.setMockInitialValues(values);
      preferences = await SharedPreferences.getInstance();
      container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      );
      addTearDown(container.dispose);
    }

    LocalAccountController controller() =>
        container.read(localAccountProvider.notifier);
    LocalAccountState state() => container.read(localAccountProvider);

    test('全新安装时首个登录账号成为本机数据归属账号并持久化', () async {
      await open();
      expect(
        controller().resolveSession(_session('user-a', email: 'a@x.test')),
        'user-a',
      );
      expect(state().owner?.userId, 'user-a');
      await pumpEventQueue();
      expect(LastAccountStore(preferences).read()?.email, 'a@x.test');
    });

    test('同一账号再次登录直接使用本机数据；退出登录不改变归属', () async {
      await open({
        lastSignedInAccountPreferenceKey: const LastSignedInAccount(
          userId: 'user-a',
        ).encode(),
      });
      expect(controller().resolveSession(null), isNull);
      expect(state().owner?.userId, 'user-a');
      expect(controller().resolveSession(_session('user-a')), 'user-a');
      expect(state().switchCandidateUserId, isNull);
    });

    test('其它账号登录时等待确认，取消后归属不变', () async {
      await open({
        lastSignedInAccountPreferenceKey: const LastSignedInAccount(
          userId: 'user-a',
        ).encode(),
      });
      expect(controller().resolveSession(_session('user-b')), isNull);
      expect(state().switchCandidateUserId, 'user-b');
      controller().dismissSwitch();
      expect(controller().resolveSession(null), isNull);
      expect(state().switchCandidateUserId, isNull);
      expect(state().owner?.userId, 'user-a');
    });

    test('登录后确认切换：完成清空后新账号成为归属账号', () async {
      await open({
        lastSignedInAccountPreferenceKey: const LastSignedInAccount(
          userId: 'user-a',
        ).encode(),
      });
      final session = _session('user-b', email: 'b@x.test');
      expect(controller().resolveSession(session), isNull);
      expect(
        () => controller().completeSwitch(_session('user-c')),
        throwsStateError,
      );
      controller().completeSwitch(session);
      expect(state().owner?.userId, 'user-b');
      expect(state().switchCandidateUserId, isNull);
      expect(controller().resolveSession(session), 'user-b');
    });

    test('登录前已清空数据：归属账号被清除，任意账号登录都直接使用本机数据', () async {
      await open({
        lastSignedInAccountPreferenceKey: const LastSignedInAccount(
          userId: 'user-a',
        ).encode(),
      });
      await controller().clearOwner();
      expect(state().owner, isNull);
      expect(LastAccountStore(preferences).read(), isNull);
      expect(controller().resolveSession(_session('user-b')), 'user-b');
      expect(state().switchCandidateUserId, isNull);
      expect(state().owner?.userId, 'user-b');
    });

    test('保存归属账号头像，登录态刷新后保留，忽略其它账号的头像', () async {
      await open();
      controller().resolveSession(_session('user-a'));
      controller().rememberAvatar(userId: 'user-a', avatarUrl: 'https://x/a');
      controller().rememberAvatar(userId: 'user-b', avatarUrl: 'https://x/b');
      controller().resolveSession(_session('user-a', email: 'new@x.test'));
      await pumpEventQueue();
      final saved = LastAccountStore(preferences).read();
      expect(saved?.avatarUrl, 'https://x/a');
      expect(saved?.email, 'new@x.test');

      controller().rememberAvatar(userId: 'user-a', avatarUrl: null);
      expect(state().owner?.avatarUrl, isNull);
    });

    test('持久化内容损坏时视为没有上次登录账号', () async {
      await open({lastSignedInAccountPreferenceKey: '{broken'});
      expect(state().owner, isNull);
    });
  });

  test('清空本机数据删除数据库与用户内容，保留离线资源与日志', () async {
    final root = await Directory.systemTemp.createTemp('local-reset-');
    addTearDown(() => root.delete(recursive: true));
    for (final name in [
      'echo_loop.db',
      'echo_loop.db-wal',
      'echo_loop_demo.db',
      'audios/a.m4a',
      'transcripts/a.srt',
      'collection_covers/c.jpg',
      'tts-models/model.onnx',
      'logs/app.log',
    ]) {
      final file = File(p.join(root.path, name));
      await file.parent.create(recursive: true);
      await file.writeAsString('x');
    }
    expect(await deleteLocalUserFiles(root), 6);
    expect(await File(p.join(root.path, 'echo_loop.db')).exists(), isFalse);
    expect(await Directory(p.join(root.path, 'audios')).exists(), isFalse);
    expect(
      await File(p.join(root.path, 'tts-models/model.onnx')).exists(),
      isTrue,
    );
    expect(await File(p.join(root.path, 'logs/app.log')).exists(), isTrue);
  });
}
