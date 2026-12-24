import 'dart:async';

import 'package:echo_loop/models/sentence.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 学习任务状态机测试用的可控播放替身，不依赖任何播放器实现。
///
/// 测试把它适配成对应的播放驱动后注入被测 Notifier；会话默认始终有效，
/// 需要验证竞态的用例自行覆写会话与播放方法。
class FakePlaybackEngine {
  bool playingState = false;
  double playbackSpeed = 1.0;

  bool get isPlaying => playingState;
  Duration get currentPosition => Duration.zero;
  Stream<Duration> get absolutePositionStream => Stream.value(Duration.zero);

  int newSession() => 0;
  bool isActiveSession(int id) => true;

  Future<void> pause() async => playingState = false;
  Future<void> stopPlayback() async => playingState = false;
  Future<void> seekToAbsolute(Duration absolute) async {}
  Future<void> setSpeed(double speed) async => playbackSpeed = speed;
  Future<void> playClipOnce(Sentence sentence, int sessionId) async {}
  Future<void> playRangeOnce(
    Duration start,
    Duration end,
    int sessionId, {
    void Function()? onClipReady,
  }) async {}

  // 最近一次注册的系统媒体控制，供后台播放接入测试断言。
  Future<void> Function()? lastOnPlay;
  Future<void> Function()? lastOnPause;
  Future<void> Function()? lastOnNext;
  Future<void> Function()? lastOnPrevious;

  /// 逻辑播放态覆盖的最近值（null = 未覆盖）。
  bool? logicalPlaying;
  bool? progressFrozen;
  int startKeepAliveCount = 0;
  int stopKeepAliveCount = 0;

  void setSkipHandlers({
    Future<void> Function()? onPrevious,
    Future<void> Function()? onNext,
  }) {
    lastOnPrevious = onPrevious;
    lastOnNext = onNext;
  }

  void setTransportHandlers({
    Future<void> Function()? onPlay,
    Future<void> Function()? onPause,
  }) {
    lastOnPlay = onPlay;
    lastOnPause = onPause;
  }

  void setLogicalPlaying(bool? playing) => logicalPlaying = playing;
  void setProgressFrozen(bool frozen) => progressFrozen = frozen;
  Future<void> startKeepAlive() async => startKeepAliveCount += 1;
  Future<void> stopKeepAlive() async => stopKeepAliveCount += 1;
}

/// 让用例与播放驱动适配器从同一容器取得同一个替身。
final fakePlaybackEngineProvider = Provider<FakePlaybackEngine>(
  (ref) => FakePlaybackEngine(),
);
