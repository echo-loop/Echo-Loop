import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;

import 'app_logger.dart';

/// 播放所需的系统音频会话能力，测试可注入替身。
typedef PlaybackSessionPort = ({
  Future<bool> Function() activate,
  Stream<AudioInterruptionEvent> interruptions,
  Stream<void> becomingNoisy,
});

/// 播放期间占用系统音频会话。
///
/// media_kit 不申请 Android 音频焦点，也不处理来电和拔出耳机。没有接入系统媒体
/// 控制的播放（录音回放、讲解页试听）由这里补上：播放时让其他应用让出声音，
/// 被中断时暂停，系统允许时恢复。
class PlaybackAudioSession {
  const PlaybackAudioSession() : _open = openPlaybackSession;

  @visibleForTesting
  const PlaybackAudioSession.withPort(this._open);

  /// 打开会话；当前平台没有音频会话时返回 null。
  final Future<PlaybackSessionPort?> Function() _open;

  /// 执行 [play]，结束前响应系统中断。会话不可用只记日志，不影响播放。
  ///
  /// 中断时调用 [pause]；[resume] 为空表示中断结束后不自动恢复。
  Future<T> hold<T>(
    Future<T> Function() play, {
    required Future<void> Function() pause,
    Future<void> Function()? resume,
  }) async {
    final hold = _SessionHold(pause: pause, resume: resume);
    // 不等待激活：等待期间的停止请求会早于播放开始，导致停止后仍然出声。
    unawaited(hold.start(_open));
    try {
      return await play();
    } finally {
      hold.end();
    }
  }
}

/// 打开系统音频会话；桌面与 Web 没有音频会话，返回 null。
Future<PlaybackSessionPort?> openPlaybackSession() async {
  if (kIsWeb || !(Platform.isIOS || Platform.isAndroid)) return null;
  final session = await AudioSession.instance;
  return (
    activate: () async {
      if (await session.setActive(true)) return true;
      // Android 插件会保留被拒绝的请求并在下次直接返回成功，须清除后才能重新申请。
      if (Platform.isAndroid) await session.setActive(false);
      return false;
    },
    interruptions: session.interruptionEventStream,
    becomingNoisy: session.becomingNoisyEventStream,
  );
}

/// 一次播放对会话的占用。
class _SessionHold {
  _SessionHold({required this.pause, required this.resume});

  static const _logTag = 'PlaybackSession';

  final Future<void> Function() pause;
  final Future<void> Function()? resume;
  final List<StreamSubscription<Object?>> _subscriptions = [];
  bool _isEnded = false;
  bool _isInterrupted = false;

  Future<void> start(Future<PlaybackSessionPort?> Function() open) =>
      _logFailure('激活', () async {
        final port = await open();
        if (port == null || _isEnded) return;
        _subscriptions
          ..add(
            port.interruptions.listen((event) => _onInterruption(event, port)),
          )
          ..add(
            port.becomingNoisy.listen((_) {
              _isInterrupted = false;
              AppLogger.log(_logTag, '耳机断开，暂停播放');
              unawaited(_logFailure('暂停', pause));
            }),
          );
        if (!await port.activate()) AppLogger.log(_logTag, '系统未授予音频焦点');
      });

  void _onInterruption(AudioInterruptionEvent event, PlaybackSessionPort port) {
    // 压低音量由系统处理，不需要暂停。
    if (event.type == AudioInterruptionType.duck) return;
    if (event.begin) {
      _isInterrupted = true;
      AppLogger.log(_logTag, '播放被系统中断，暂停');
      unawaited(_logFailure('暂停', pause));
      return;
    }
    final shouldResume =
        _isInterrupted && event.type == AudioInterruptionType.pause;
    _isInterrupted = false;
    final resume = this.resume;
    if (!shouldResume || resume == null) return;
    AppLogger.log(_logTag, '系统中断结束，恢复播放');
    unawaited(
      _logFailure('恢复', () async {
        await port.activate();
        if (!_isEnded) await resume();
      }),
    );
  }

  void end() {
    _isEnded = true;
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
  }

  Future<void> _logFailure(
    String operation,
    Future<void> Function() run,
  ) async {
    try {
      await run();
    } on Exception catch (error) {
      AppLogger.log(_logTag, '$operation失败 error=$error');
    }
  }
}
