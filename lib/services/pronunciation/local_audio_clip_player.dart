import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';

import '../../models/word_highlight_binding.dart';
import '../app_logger.dart';
import '../media_kit_debug_initializer.dart';

/// 无画面短音频播放器后端，测试可注入 fake。
///
/// 视频文件也仅选择并播放其音轨，不创建视频纹理或提供视频 UI。
abstract interface class AudioClipPlayerBackend {
  Stream<void> get completed;
  Stream<String> get errors;
  Stream<Duration> get positions;
  Duration get position;
  Future<void> open(String filePath, {Duration start = Duration.zero});
  Future<void> setRate(double rate);
  Future<void> pause();
  Future<void> resume();
  Future<void> stop();
  Future<void> dispose();
}

/// native media backend 不可用时的降级实现（例如未打包 Mpv 的单测环境）。
///
/// 该后端不伪造播放成功，只让调用方收到失败结果并继续既有回退链路。
class UnavailableAudioClipPlayerBackend implements AudioClipPlayerBackend {
  @override
  Stream<void> get completed => const Stream<void>.empty();

  @override
  Stream<String> get errors =>
      Stream<String>.value('native backend unavailable');

  @override
  Stream<Duration> get positions => const Stream<Duration>.empty();

  @override
  Duration get position => Duration.zero;

  @override
  Future<void> open(String filePath, {Duration start = Duration.zero}) async {}

  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

/// 基于 media_kit 的无画面音轨播放后端。
///
/// 未附加 [VideoController] 时，media_kit 原生播放器会禁用视频轨解码；
/// 因此此后端可试听视频文件中的音轨，但不能用于需要画面的视频片段。
class MediaKitAudioClipPlayerBackend implements AudioClipPlayerBackend {
  MediaKitAudioClipPlayerBackend({this.keepsOutputOpen = false})
    : _player = _createPlayer();

  /// 停止时在 iOS 上只暂停，不释放音频输出。
  ///
  /// mpv 在 iOS 上释放输出时会异步停用全局音频会话，可能停掉紧接着启动的学习音频
  /// 或录音。代价是被压低或暂停的其他应用不会随停止恢复。
  final bool keepsOutputOpen;
  final Player _player;

  static Player _createPlayer() {
    ensureMediaKitInitialized();
    return Player();
  }

  @override
  Stream<void> get completed =>
      _player.stream.completed.where((value) => value).map((_) {});

  @override
  Stream<String> get errors => _player.stream.error;

  @override
  Stream<Duration> get positions => _player.stream.position;

  @override
  Duration get position => _player.state.position;

  @override
  Future<void> open(String filePath, {Duration start = Duration.zero}) =>
      _player.open(
        Media(filePath, start: start > Duration.zero ? start : null),
        play: true,
      );

  @override
  Future<void> setRate(double rate) => _player.setRate(rate);

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() => _player.play();

  @override
  Future<void> stop() =>
      keepsOutputOpen && Platform.isIOS ? _player.pause() : _player.stop();

  @override
  Future<void> dispose() => _player.dispose();
}

/// 单次本地短音频播放的终态。
///
/// [cancelled] 表示请求被后续播放、显式停止或销毁抢占；它不是文件或解码失败，
/// 调用方不得据此触发业务回退。
enum AudioPlaybackResult { completed, cancelled, failed }

/// 共享短音频播放器的只读运行状态。
///
/// [playingKey] 是调用方提供的透明 UI 标识，播放器不解释其业务含义。
class LocalAudioClipPlaybackState {
  const LocalAudioClipPlaybackState({
    this.playingKey,
    this.wordHighlightPlaybackStatus = WordHighlightPlaybackStatus.idle,
  });

  final String? playingKey;
  final WordHighlightPlaybackStatus wordHighlightPlaybackStatus;
}

/// 调用方无状态的本地短音频试听服务。
///
/// 适用于单词发音、TTS 缓存及来源句等无画面的音轨播放。传入视频文件时
/// 只播放其音轨，且可在后台继续播放；需要视频画面、全屏或字幕 UI 时，应使用
/// 前台 [MediaKitPlayerBackend] 和媒体呈现宿主，而不是此服务。
class LocalAudioClipPlayer {
  /// [keepsOutputOpen] 见 [MediaKitAudioClipPlayerBackend.keepsOutputOpen]。
  LocalAudioClipPlayer({
    this._backend,
    this._keepsOutputOpen = false,
  }) {
    _positions = StreamController<Duration>.broadcast(
      onListen: _attachPositionListener,
      onCancel: _detachPositionListener,
    );
  }

  final bool _keepsOutputOpen;

  AudioClipPlayerBackend _createDefaultBackend() {
    // 初始化失败必须向调用方返回失败且不缓存 backend，下一次播放才能重试。
    return MediaKitAudioClipPlayerBackend(keepsOutputOpen: _keepsOutputOpen);
  }

  AudioClipPlayerBackend? _backend;
  StreamSubscription<Duration>? _positionSubscription;
  Future<void> _pendingPositionCancellations = Future<void>.value();
  late final StreamController<Duration> _positions;
  final StreamController<LocalAudioClipPlaybackState> _states =
      StreamController<LocalAudioClipPlaybackState>.broadcast();
  late final Stream<WordHighlightPlaybackStatus> _wordHighlightStatuses =
      _states.stream.map((state) => state.wordHighlightPlaybackStatus);

  /// 有位置流订阅者时，将后端位置事件接入共享流。
  void _attachPositionListener() {
    final backend = _backend;
    if (backend == null || _positionSubscription != null) {
      return;
    }
    _positionSubscription = backend.positions.listen(
      (position) {
        if (!_positions.isClosed) {
          _positions.add(_preservedPosition ?? position);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!_positions.isClosed) _positions.addError(error, stackTrace);
      },
    );
  }

  /// 取消后端位置监听，并串行等待已经开始的取消操作。
  void _detachPositionListener() {
    final subscription = _positionSubscription;
    _positionSubscription = null;
    if (subscription != null) {
      _pendingPositionCancellations = _pendingPositionCancellations.then((
        _,
      ) async {
        try {
          await subscription.cancel();
        } catch (error, stackTrace) {
          AppLogger.log(
            'AudioClipPlayer',
            'position listener cancel failed error=$error\n$stackTrace',
          );
        }
      });
    }
  }

  /// 等待当前及此前已取消的位置监听全部结束。
  Future<void> _cancelPositionListeners() async {
    _detachPositionListener();
    await _pendingPositionCancellations;
  }

  AudioClipPlayerBackend _ensureBackend() {
    final backend = _backend ??= _createDefaultBackend();
    if (_positions.hasListener) _attachPositionListener();
    return backend;
  }

  int _sessionId = 0;
  _PlaybackCompletion? _activePlayback;
  Duration? _preservedPosition;
  LocalAudioClipPlaybackState _state = const LocalAudioClipPlaybackState();

  LocalAudioClipPlaybackState get state => _state;
  Stream<LocalAudioClipPlaybackState> get states => _states.stream;

  /// 当前短音频播放的逐词高亮生命周期状态。
  WordHighlightPlaybackStatus get wordHighlightPlaybackStatus =>
      _state.wordHighlightPlaybackStatus;

  /// 短音频逐词高亮生命周期状态流。
  Stream<WordHighlightPlaybackStatus> get wordHighlightPlaybackStatusStream =>
      _wordHighlightStatuses;

  /// 当前本地音频时间位置流；仅在有订阅者时监听并转发后端位置事件。
  Stream<Duration> get positionStream => _positions.stream;

  /// 当前本地音频绝对位置；后端尚未创建时为零。
  Duration get currentPosition =>
      _preservedPosition ?? _backend?.position ?? Duration.zero;

  /// 播放文件直到完成。新播放或 [stop] 会使旧请求返回 [AudioPlaybackResult.cancelled]。
  Future<AudioPlaybackResult> playFile(
    String filePath, {
    String? playbackKey,
  }) async {
    final sessionId = ++_sessionId;
    _preservedPosition = null;
    final completion = _replaceActivePlayback();
    _setState(
      LocalAudioClipPlaybackState(
        playingKey: playbackKey,
        wordHighlightPlaybackStatus: WordHighlightPlaybackStatus.playing,
      ),
    );
    try {
      final backend = _ensureBackend();
      await backend.stop();
      if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
      AppLogger.log('AudioClipPlayer', '▶ open sid=$sessionId path=$filePath');
      // 播放器全局共享，速率会保留到下一次播放，因此每次都显式设置。
      await backend.setRate(1.0);
      if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
      _watchCompletion(completion, sessionId);
      await backend.open(filePath);
      if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
      return await completion.future;
    } catch (error, stackTrace) {
      final result = sessionId == _sessionId
          ? AudioPlaybackResult.failed
          : AudioPlaybackResult.cancelled;
      completion.finish(result);
      AppLogger.log(
        'AudioClipPlayer',
        'play failed path=$filePath error=$error\n$stackTrace',
      );
      return result;
    } finally {
      _finishActivePlayback(completion);
    }
  }

  /// 播放本地文件的指定时间区间。
  ///
  /// media_kit 没有区间终点参数，因此以位置流和 200ms 兜底共同检测终点。
  Future<AudioPlaybackResult> playRangeFile(
    String filePath, {
    required Duration start,
    required Duration end,
    double speed = 1.0,
    String? playbackKey,
  }) async {
    if (start < Duration.zero || end <= start) {
      return AudioPlaybackResult.failed;
    }
    final sessionId = ++_sessionId;
    _preservedPosition = null;
    final completion = _replaceActivePlayback();
    _setState(
      LocalAudioClipPlaybackState(
        playingKey: playbackKey,
        wordHighlightPlaybackStatus: WordHighlightPlaybackStatus.playing,
      ),
    );
    StreamSubscription<Duration>? positionSub;
    Timer? guard;

    void stopAtEnd() {
      if (sessionId != _sessionId) return;
      completion.finish(AudioPlaybackResult.completed);
      unawaited(_backend?.stop() ?? Future<void>.value());
    }

    try {
      final backend = _ensureBackend();
      await backend.stop();
      if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
      AppLogger.log(
        'AudioClipPlayer',
        '▶ open range sid=$sessionId path=$filePath '
            'start=${start.inMilliseconds} end=${end.inMilliseconds} speed=$speed',
      );
      await backend.setRate(speed);
      if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
      positionSub = backend.positions.listen((position) {
        if (position >= end) stopAtEnd();
      });
      guard = Timer.periodic(const Duration(milliseconds: 200), (_) {
        if (sessionId != _sessionId) {
          completion.finish(AudioPlaybackResult.cancelled);
        } else if (backend.position >= end) {
          stopAtEnd();
        }
      });
      _watchCompletion(completion, sessionId);
      await backend.open(filePath, start: start);
      if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
      if (backend.position >= end) stopAtEnd();
      return await completion.future;
    } catch (error, stackTrace) {
      final result = sessionId == _sessionId
          ? AudioPlaybackResult.failed
          : AudioPlaybackResult.cancelled;
      completion.finish(result);
      AppLogger.log(
        'AudioClipPlayer',
        'range play failed path=$filePath error=$error\n$stackTrace',
      );
      return result;
    } finally {
      await positionSub?.cancel();
      guard?.cancel();
      _finishActivePlayback(completion);
    }
  }

  _PlaybackCompletion _replaceActivePlayback() {
    _activePlayback?.finish(AudioPlaybackResult.cancelled);
    final completion = _PlaybackCompletion();
    _activePlayback = completion;
    return completion;
  }

  void _finishActivePlayback(_PlaybackCompletion completion) {
    if (!identical(_activePlayback, completion)) return;
    _activePlayback = null;
    final status = switch (completion.result) {
      AudioPlaybackResult.completed => WordHighlightPlaybackStatus.completed,
      AudioPlaybackResult.cancelled => WordHighlightPlaybackStatus.paused,
      AudioPlaybackResult.failed || null => WordHighlightPlaybackStatus.idle,
    };
    _setState(LocalAudioClipPlaybackState(wordHighlightPlaybackStatus: status));
  }

  void _watchCompletion(_PlaybackCompletion completion, int sessionId) {
    late final StreamSubscription<void> completedSub;
    late final StreamSubscription<String> errorSub;
    void finish(AudioPlaybackResult result) {
      if (sessionId == _sessionId) completion.finish(result);
    }

    final backend = _backend;
    if (backend == null) return;
    completedSub = backend.completed.listen(
      (_) => finish(AudioPlaybackResult.completed),
    );
    errorSub = backend.errors.listen((message) {
      AppLogger.log('AudioClipPlayer', '播放解码失败: $message');
      finish(AudioPlaybackResult.failed);
    });
    unawaited(
      completion.future.whenComplete(() async {
        await completedSub.cancel();
        await errorSub.cancel();
      }),
    );
  }

  /// 调整正在进行的播放的速度；未在播放时不处理，下一次播放会显式设置自己的速度。
  Future<void> setSpeed(double speed) async {
    if (_activePlayback == null) return;
    await _backend?.setRate(speed);
  }

  /// 暂停正在进行的播放，播放请求保持未完成；未在播放时不处理。
  Future<void> pause() async {
    if (_activePlayback == null) return;
    await _backend?.pause();
  }

  /// 继续被 [pause] 暂停的播放；播放已结束或停止时不处理。
  Future<void> resume() async {
    if (_activePlayback == null) return;
    await _backend?.resume();
  }

  Future<void> stop() async {
    _sessionId++;
    final wasPlaying = _activePlayback != null;
    if (wasPlaying) _preservedPosition = _backend?.position;
    _activePlayback?.finish(AudioPlaybackResult.cancelled);
    _activePlayback = null;
    _setState(
      LocalAudioClipPlaybackState(
        wordHighlightPlaybackStatus: wasPlaying
            ? WordHighlightPlaybackStatus.paused
            : WordHighlightPlaybackStatus.idle,
      ),
    );
    await _backend?.stop();
  }

  Future<void> dispose() async {
    _sessionId++;
    _activePlayback?.finish(AudioPlaybackResult.cancelled);
    _activePlayback = null;
    _setState(const LocalAudioClipPlaybackState());
    await _cancelPositionListeners();
    await _backend?.dispose();
    await _positions.close();
    await _states.close();
  }

  void _setState(LocalAudioClipPlaybackState next) {
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }
}

class _PlaybackCompletion {
  final Completer<AudioPlaybackResult> _completer =
      Completer<AudioPlaybackResult>();
  AudioPlaybackResult? _result;

  Future<AudioPlaybackResult> get future => _completer.future;
  AudioPlaybackResult? get result => _result;

  void finish(AudioPlaybackResult result) {
    if (_completer.isCompleted) return;
    _result = result;
    _completer.complete(result);
  }
}
