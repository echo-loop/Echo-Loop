import 'dart:async';

import 'package:echo_loop/services/background_media_session.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('系统媒体会话失败时仍可取得前台播放用的 router', () async {
    var attempts = 0;
    final coordinator = BackgroundMediaSessionCoordinator(
      configureAudioSession: () async {},
      initializeSystemSession: (_) async {
        attempts += 1;
        throw StateError('audio service unavailable');
      },
    );

    await expectLater(
      coordinator.initializeSystemSession(),
      throwsA(isA<StateError>()),
    );

    expect(attempts, 1);
    expect(coordinator.isSystemSessionReady, isFalse);
    expect(coordinator.router.isRouted, isFalse);
  });

  test('下一次初始化可静默重试并恢复系统媒体会话', () async {
    var attempts = 0;
    final coordinator = BackgroundMediaSessionCoordinator(
      configureAudioSession: () async {},
      initializeSystemSession: (_) async {
        attempts += 1;
        if (attempts == 1) throw StateError('temporary failure');
      },
    );

    await expectLater(
      coordinator.initializeSystemSession(),
      throwsA(isA<StateError>()),
    );
    await coordinator.initializeSystemSession();

    expect(attempts, 2);
    expect(coordinator.isSystemSessionReady, isTrue);
  });

  test('音频会话配置失败不阻断系统媒体会话注册', () async {
    final coordinator = BackgroundMediaSessionCoordinator(
      configureAudioSession: () async => throw StateError('unsupported'),
      initializeSystemSession: (_) async {},
    );

    await coordinator.initializeSystemSession();

    expect(coordinator.isSystemSessionReady, isTrue);
  });

  test('并发初始化共享同一个系统媒体会话尝试', () async {
    final gate = Completer<void>();
    var attempts = 0;
    final coordinator = BackgroundMediaSessionCoordinator(
      configureAudioSession: () async {},
      initializeSystemSession: (_) async {
        attempts += 1;
        await gate.future;
      },
    );

    final first = coordinator.initializeSystemSession();
    final second = coordinator.initializeSystemSession();
    gate.complete();
    await Future.wait<void>([first, second]);

    expect(attempts, 1);
    expect(coordinator.isSystemSessionReady, isTrue);
  });
}
