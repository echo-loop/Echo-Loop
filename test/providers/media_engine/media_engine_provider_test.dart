import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/models/sentence_playback_ranges.dart';
import 'package:echo_loop/models/sentence_playback_result.dart';
import 'package:echo_loop/models/word_highlight_binding.dart';
import 'package:echo_loop/providers/learning_session/intensive_listen_playback_driver.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/providers/media_engine/media_sense_group_range_playback.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/media_session_router.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/shared/fake_media_player_backend.dart';
import '../../helpers/shared/now_playing_artwork.dart';
import '../../helpers/mock_providers.dart';

class _FirstPauseGateBackend extends FakeMediaPlayerBackend {
  final pauseGate = Completer<void>();
  bool _blockFirstPause = true;

  @override
  Future<void> pause() async {
    if (_blockFirstPause) {
      _blockFirstPause = false;
      await pauseGate.future;
    }
    await super.pause();
  }
}

/// 按调用顺序记录 seek / 原生终点 / play，验证命令先后关系。
class _CommandOrderBackend extends FakeMediaPlayerBackend {
  final commands = <String>[];

  @override
  Future<void> seek(Duration position) {
    commands.add('seek:${position.inMilliseconds}');
    return super.seek(position);
  }

  @override
  Future<void> setPlaybackEnd(Duration? end) {
    commands.add('end:${end?.inMilliseconds ?? 'none'}');
    return super.setPlaybackEnd(end);
  }

  @override
  Future<void> play() {
    commands.add('play');
    return super.play();
  }
}

void main() {
  late FakeMediaPlayerBackend backend;
  late MediaSessionRouter router;
  late ProviderContainer container;
  late Directory appDir;
  late File mediaFile;
  var backendFactoryCalls = 0;

  setUp(() async {
    disableNowPlayingArtwork();
    backendFactoryCalls = 0;
    appDir = await Directory.systemTemp.createTemp('echo-loop-media-engine-');
    appDataDirectoryOverride = appDir;
    backend = FakeMediaPlayerBackend();
    router = MediaSessionRouter(defaultHandler: BaseAudioHandler());
    container = ProviderContainer(
      overrides: dedupeOverrides([
        mediaBackendFactoryProvider.overrideWithValue(() {
          backendFactoryCalls += 1;
          return backend;
        }),
        mediaSessionRouterProvider.overrideWithValue(router),
      ]),
    );
    mediaFile = File('${appDir.path}/echo-loop-video-test.mp4');
    await mediaFile.writeAsBytes(const [0, 1, 2]);
  });

  tearDown(() async {
    container.dispose();
    appDataDirectoryOverride = null;
    if (await appDir.exists()) await appDir.delete(recursive: true);
  });

  AudioItem item() => AudioItem(
    id: 'video-1',
    name: 'Video',
    audioPath: 'echo-loop-video-test.mp4',
    addedDate: DateTime(2026, 7, 24),
  );

  test('loadMedia 成功后打开 backend 并激活媒体会话', () async {
    final engine = container.read(mediaEngineProvider.notifier);

    final duration = await engine.loadMedia(
      item(),
      1.25,
      initialPosition: const Duration(seconds: 4),
    );

    expect(duration, const Duration(seconds: 10));
    expect(backend.openCalls, [mediaFile.path]);
    expect(backend.openInitialPositions, [const Duration(seconds: 4)]);
    expect(backend.rateCalls, [1.25]);
    expect(router.isRouted, isTrue);
    expect(router.mediaItem.value?.id, 'video-1');
    expect(router.mediaItem.value?.title, 'Video');
    expect(
      router.playbackState.value.processingState,
      AudioProcessingState.ready,
    );
    expect(container.read(mediaEngineProvider).currentMediaId, 'video-1');

    final playingState = router.playbackState.firstWhere(
      (state) => state.playing,
    );
    await engine.play().timeout(
      const Duration(seconds: 2),
      onTimeout: () => throw StateError('engine.play timed out'),
    );
    await playingState.timeout(
      const Duration(seconds: 2),
      onTimeout: () => throw StateError(
        'backend=${backend.playing} '
        'handler=${router.inner.playbackState.value.playing} '
        'router=${router.playbackState.value.playing}',
      ),
    );
    expect(router.playbackState.value.playing, isTrue);

    final clearedMediaItem = router.mediaItem.firstWhere(
      (mediaItem) => mediaItem == null,
    );
    final idleState = router.playbackState.firstWhere(
      (state) => state.processingState == AudioProcessingState.idle,
    );
    await engine.releaseFromScreen();
    await Future.wait<void>([
      clearedMediaItem.then<void>((_) {}),
      idleState.then<void>((_) {}),
    ]);
    expect(router.isRouted, isFalse);
    expect(router.mediaItem.value, isNull);
    expect(
      router.playbackState.value.processingState,
      AudioProcessingState.idle,
    );
  });

  test('前台播放可加载媒体但不发布系统媒体控制信息', () async {
    final engine = container.read(mediaEngineProvider.notifier);

    final duration = await engine.loadMedia(
      item(),
      1.0,
      publishToSystemMediaSession: false,
    );

    expect(duration, const Duration(seconds: 10));
    expect(backend.openCalls, [mediaFile.path]);
    expect(router.isRouted, isFalse);
    expect(router.mediaItem.value, isNull);
  });

  test('自然播放结束关闭逐词高亮，定位后重新启用', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    await engine.play();
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.playing,
    );

    final completedStatus = engine.wordHighlightPlaybackStatusStream.firstWhere(
      (status) => status == WordHighlightPlaybackStatus.completed,
    );
    backend.emitPlaying(false);
    backend.emitCompleted();
    await completedStatus;
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.completed,
    );

    await engine.seek(const Duration(seconds: 6));
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.paused,
    );
  });

  test('手动暂停保留高亮，之后的旧完成事件不清除它', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    await engine.play();

    await engine.pause();
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.paused,
    );

    final completionEvent = backend.completedController.stream.first;
    backend.emitCompleted();
    await completionEvent;
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.paused,
    );
  });

  test('旧 session 的迟到完成事件不会清除定位后的高亮', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    await engine.play();

    engine.newSession();
    await engine.seek(const Duration(seconds: 6));
    final pausedStatus = engine.wordHighlightPlaybackStatusStream.firstWhere(
      (status) => status == WordHighlightPlaybackStatus.paused,
    );
    backend.emitPlaying(false);
    await pausedStatus;
    final completionEvent = backend.completedController.stream.first;
    backend.emitCompleted();
    await completionEvent;

    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.paused,
    );
  });

  test('playRange 到达区间终点后自动暂停，并在起播前通知就绪', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    var readyCalls = 0;
    WordHighlightPlaybackStatus? statusAtReady;

    final playing = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
      onRangeReady: () {
        readyCalls++;
        statusAtReady = engine.wordHighlightPlaybackStatus;
      },
    );
    await Future<void>.delayed(Duration.zero);

    expect(backend.seekCalls.last, const Duration(seconds: 1));
    expect(backend.playCalls, 1);
    expect(readyCalls, 1);
    expect(statusAtReady, WordHighlightPlaybackStatus.idle);
    backend.emitPosition(const Duration(seconds: 3));
    expect(await playing, SentencePlaybackResult.completed);

    expect(backend.pauseCalls, 2);
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.completed,
    );
  });

  test('playRange 等收到目标位置事件后才开启逐词高亮', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    backend.emitPosition(const Duration(milliseconds: 3900));
    backend.deferSeekPositionUpdate = true;
    backend.playStarted = Completer<void>();

    final playback = engine.playRange(
      const Duration(seconds: 4),
      const Duration(seconds: 6),
      speed: 1.0,
    );
    await backend.playStarted!.future;

    expect(backend.playCalls, 1);
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.idle,
    );

    backend.emitPosition(const Duration(milliseconds: 3900));
    await Future<void>.delayed(Duration.zero);
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.idle,
    );

    final started = engine.wordHighlightPlaybackStatusStream.firstWhere(
      (status) => status == WordHighlightPlaybackStatus.playing,
    );
    backend.emitPosition(const Duration(seconds: 4));
    await started;
    expect(
      engine.wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.playing,
    );

    backend.emitPosition(const Duration(seconds: 6));
    expect(await playback, SentencePlaybackResult.completed);
  });

  test('逐词高亮位置流会屏蔽播放区间起点前的陈旧样本', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    const rangeStart = Duration(seconds: 4);
    final rollbackObserved = Completer<Duration>();
    final highlightPositionSubscription = engine.wordHighlightPositionStream
        .listen((position) {
          if (backend.position < rangeStart && !rollbackObserved.isCompleted) {
            rollbackObserved.complete(position);
          }
        });
    addTearDown(highlightPositionSubscription.cancel);
    backend.playStarted = Completer<void>();
    backend.deferSeekPositionUpdate = true;

    final playback = engine.playRange(
      rangeStart,
      const Duration(seconds: 6),
      speed: 1.0,
    );
    await backend.playStarted!.future;

    final started = engine.wordHighlightPlaybackStatusStream.firstWhere(
      (status) => status == WordHighlightPlaybackStatus.playing,
    );
    backend.emitPosition(rangeStart);
    await started;
    backend.emitPosition(rangeStart - const Duration(milliseconds: 40));

    expect(await rollbackObserved.future, rangeStart);
    expect(backend.position, rangeStart - const Duration(milliseconds: 40));
    expect(engine.wordHighlightPosition, rangeStart);

    backend.emitPosition(const Duration(seconds: 6));
    expect(await playback, SentencePlaybackResult.completed);

    final positionAfterRange = rangeStart - const Duration(milliseconds: 40);
    backend.emitPosition(positionAfterRange);
    expect(engine.wordHighlightPosition, positionAfterRange);
  });

  test('playRange 在 seek 落定后设置原生终点，播完撤销，下一句 seek 前不残留旧终点', () async {
    final orderBackend = _CommandOrderBackend();
    final orderContainer = ProviderContainer(
      overrides: dedupeOverrides([
        mediaBackendFactoryProvider.overrideWithValue(() => orderBackend),
        mediaSessionRouterProvider.overrideWithValue(router),
      ]),
    );
    addTearDown(orderContainer.dispose);
    final engine = orderContainer.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    final first = engine.playRange(
      const Duration(milliseconds: 100),
      const Duration(milliseconds: 2524),
      speed: 1.0,
    );
    await orderBackend.playStarted?.future;
    await Future<void>.delayed(Duration.zero);
    orderBackend.emitPosition(const Duration(milliseconds: 2524));
    expect(await first, SentencePlaybackResult.completed);
    expect(orderBackend.playbackEnd, isNull);

    final second = engine.playRange(
      const Duration(milliseconds: 2625),
      const Duration(milliseconds: 9525),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    orderBackend.emitPosition(const Duration(milliseconds: 9525));
    expect(await second, SentencePlaybackResult.completed);

    expect(orderBackend.commands, [
      'seek:100',
      'end:2524',
      'play',
      'end:none',
      'seek:2625',
      'end:9525',
      'play',
      'end:none',
    ]);
  });

  test('取消区间与自由定位都会撤销原生终点', () async {
    final orderBackend = _CommandOrderBackend();
    final orderContainer = ProviderContainer(
      overrides: dedupeOverrides([
        mediaBackendFactoryProvider.overrideWithValue(() => orderBackend),
        mediaSessionRouterProvider.overrideWithValue(router),
      ]),
    );
    addTearDown(orderContainer.dispose);
    final engine = orderContainer.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    final playing = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    expect(orderBackend.playbackEnd, const Duration(seconds: 3));
    await engine.cancelActiveRange(reason: 'user-pause');
    expect(await playing, SentencePlaybackResult.cancelled);
    expect(orderBackend.playbackEnd, isNull);

    final again = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    orderBackend.commands.clear();
    // 定位越过终点：必须先撤销终点再 seek，否则播放器会立即判定 EOF。
    await engine.seek(const Duration(seconds: 5));
    await again;

    expect(orderBackend.commands.take(2), ['end:none', 'seek:5000']);
    expect(orderBackend.playbackEnd, isNull);
  });

  test('playRange 等位置流确认到达起点后才起播，旧时间轴不会先被播出', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    backend.emitPosition(const Duration(milliseconds: 3360));
    backend.deferSeekPositionUpdate = true;
    backend.playStarted = Completer<void>();

    final playback = engine.playRange(
      const Duration(milliseconds: 100),
      const Duration(milliseconds: 2524),
      speed: 1.0,
    );
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(backend.seekCalls.last, const Duration(milliseconds: 100));
    expect(backend.playStarted!.isCompleted, isFalse);

    backend.emitPosition(const Duration(milliseconds: 100));
    await backend.playStarted!.future;
    expect(backend.playCalls, 1);

    backend.emitPosition(const Duration(milliseconds: 2524));
    expect(await playback, SentencePlaybackResult.completed);
  });

  test('seek 落在目标前一帧（早 1ms）也视为到达起点，不等超时就起播', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    backend.deferSeekPositionUpdate = true;
    backend.playStarted = Completer<void>();

    final playback = engine.playRange(
      const Duration(milliseconds: 2625),
      const Duration(milliseconds: 9525),
      speed: 1.0,
    );
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
    expect(backend.playStarted!.isCompleted, isFalse);

    final stopwatch = Stopwatch()..start();
    backend.emitPosition(const Duration(milliseconds: 2624));
    await backend.playStarted!.future;
    expect(stopwatch.elapsedMilliseconds, lessThan(300));

    backend.emitPosition(const Duration(milliseconds: 9525));
    expect(await playback, SentencePlaybackResult.completed);
  });

  test('playRange 会替换旧请求，旧请求不能暂停新请求', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    final first = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    final second = engine.playRange(
      const Duration(seconds: 4),
      const Duration(seconds: 6),
      speed: 1.25,
    );
    await Future<void>.delayed(Duration.zero);

    expect(backend.seekCalls.last, const Duration(seconds: 4));
    backend.emitPosition(const Duration(seconds: 6));

    expect(await first, SentencePlaybackResult.cancelled);
    expect(await second, SentencePlaybackResult.completed);
    expect(backend.pauseCalls, 3);
  });

  test('playRange 被取消时，返回日志记录取消时刻的位置，而不是取消之后的实时位置', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    AppLogger.instance.clear();

    final playing = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 6),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    backend.emitPosition(const Duration(seconds: 3));
    unawaited(engine.cancelActiveRange(reason: 'test-next-sentence'));
    // 取消后、返回前播放器仍在走动（或被下一句 seek 改写），实时位置已是 7 秒。
    backend.emitPosition(const Duration(seconds: 7));

    expect(await playing, SentencePlaybackResult.cancelled);
    final returnLog = AppLogger.instance.entries
        .map((entry) => entry.toString())
        .firstWhere((line) => line.contains('[MediaEngine Range] return:'));
    expect(returnLog, contains('position=3000ms'));
    expect(returnLog, contains('positionSource=cancel'));
  });

  test('旧 playToEnd 返回后不能暂停页面退出后重新加载的媒体', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final sessionId = engine.newSession();
    backend.playStarted = Completer<void>();
    backend.playGate = Completer<void>();

    final oldPlayback = engine.playToEnd(sessionId);
    await backend.playStarted!.future;

    var releaseCompleted = false;
    final release = engine.releaseFromScreen().then((_) {
      releaseCompleted = true;
    });
    await Future<void>.delayed(Duration.zero);
    expect(releaseCompleted, isFalse);
    backend.playGate!.complete();
    await release;
    await engine.loadMedia(item(), 1.0);
    await oldPlayback;

    expect(backend.playing, isFalse);
  });

  test('cancelActiveRange 会取消当前请求且不等待句尾事件', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    final playing = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    await engine.cancelActiveRange(reason: 'user-next');

    expect(await playing, SentencePlaybackResult.cancelled);
    expect(backend.pauseCalls, 2);
  });

  test('释放媒体前等待已排队的区间控制，避免迟到暂停污染下一次播放', () async {
    final gatedBackend = _FirstPauseGateBackend();
    final gatedContainer = ProviderContainer(
      overrides: dedupeOverrides([
        mediaBackendFactoryProvider.overrideWithValue(() => gatedBackend),
        mediaSessionRouterProvider.overrideWithValue(router),
      ]),
    );
    addTearDown(gatedContainer.dispose);
    final engine = gatedContainer.read(mediaEngineProvider.notifier);

    await engine.loadMedia(item(), 1.0);
    final playing = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);

    final cancel = engine.cancelActiveRange(reason: 'intensive-dispose');
    var releaseCompleted = false;
    final release = engine.releaseFromScreen().then((_) {
      releaseCompleted = true;
    });
    await Future<void>.delayed(Duration.zero);

    expect(releaseCompleted, isFalse);
    gatedBackend.pauseGate.complete();
    await release;
    await cancel;
    expect(await playing, SentencePlaybackResult.cancelled);
  });

  test('页面解绑与重新加载串行执行，并复用同一 native backend', () async {
    backend.closeStreamsOnDispose = false;
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    final release = engine.releaseFromScreen();
    final reload = engine.loadMedia(item(), 1.0);

    await release;
    expect(await reload, const Duration(seconds: 10));
    expect(backend.openCalls, hasLength(2));
    expect(backendFactoryCalls, 1);
    expect(backend.disposed, isFalse);
  });

  test('pause 会取消旧区间，旧终点不再二次暂停', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    final playing = engine.playRange(
      Duration.zero,
      const Duration(seconds: 4),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    await engine.pause();
    backend.emitPosition(const Duration(seconds: 5));
    expect(await playing, SentencePlaybackResult.cancelled);

    expect(backend.pauseCalls, 2);
  });

  test('媒体时长不足以覆盖区间时自然结束仍返回 failed', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    backend.setDuration(const Duration(seconds: 2));
    await engine.loadMedia(item(), 1.0);

    final playing = engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    backend.emitPosition(const Duration(seconds: 2));
    backend.emitCompleted();

    expect(await playing, SentencePlaybackResult.failed);
    expect(backend.pauseCalls, 1);
  });

  test('媒体自然结束且实际时长覆盖区间时忽略滞后的位置缓存', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    final playing = engine.playRange(
      const Duration(seconds: 8),
      const Duration(milliseconds: 9950),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);

    // media_kit 的 EOF 事件先于最后一个 time-pos 更新到达；实际时长 10s
    // 已覆盖区间终点，但缓存位置仍落后 213ms。
    backend.setPositionWithoutEvent(const Duration(milliseconds: 9737));
    backend.emitCompleted();

    expect(await playing, SentencePlaybackResult.completed);
    expect(backend.pauseCalls, 2);
  });

  test('区间起播失败时清理结束监听，避免共享 backend 保留订阅', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    backend.playError = StateError('play failed');

    final result = await engine.playRange(
      const Duration(seconds: 1),
      const Duration(seconds: 3),
      speed: 1.0,
    );

    expect(result, SentencePlaybackResult.failed);
    await backend.positionStreamCancelled.future;
  });

  test('媒体意群播放按当前速度播放区间，取消后活动 range 不再生效', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final playback = MediaSenseGroupRangePlayback(
      engine: engine,
      playbackSpeed: () => 1.25,
    );

    final playing = playback.play(
      'media-test',
      const Duration(seconds: 2),
      const Duration(seconds: 4),
    );
    await Future<void>.delayed(Duration.zero);
    expect(backend.rateCalls.last, 1.25);
    expect(backend.seekCalls.last, const Duration(seconds: 2));

    await playback.cancel();
    backend.emitPosition(const Duration(seconds: 4));
    await playing;

    expect(backend.pauseCalls, 2);
  });

  test('意群指定速度优先于会话速度，且不影响之后的会话播放', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final playback = MediaSenseGroupRangePlayback(
      engine: engine,
      playbackSpeed: () => 1.25,
    );
    const start = Duration(seconds: 2);
    const end = Duration(seconds: 4);

    final group = playback.play('media-test', start, end, speed: 0.6);
    await Future<void>.delayed(Duration.zero);
    expect(backend.rateCalls.last, 0.6);
    await playback.cancel();
    await group;

    final sentence = playback.play('media-test', start, end);
    await Future<void>.delayed(Duration.zero);
    expect(backend.rateCalls.last, 1.25);
    await playback.cancel();
    await sentence;
  });

  test('媒体意群未开始播放时取消不会暂停主句 range', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final playback = MediaSenseGroupRangePlayback(
      engine: engine,
      playbackSpeed: () => 1.25,
    );

    final mainPlaying = engine.playRange(
      const Duration(seconds: 2),
      const Duration(seconds: 4),
      speed: 1.0,
    );
    await Future<void>.delayed(Duration.zero);
    final pausesBeforeCancel = backend.pauseCalls;

    await playback.cancel();

    expect(backend.pauseCalls, pausesBeforeCancel);
    backend.emitPosition(const Duration(seconds: 4));
    expect(await mainPlaying, SentencePlaybackResult.completed);
  });

  test('disposeChain 交还会话并释放 backend', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    await engine.disposeChain();

    expect(router.isRouted, isFalse);
    expect(backend.stopCalls, 1);
    expect(backend.disposed, isTrue);
  });

  test('backend 释放失败时保留 owner，并允许后续重试释放', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    backend.closeStreamsOnDispose = false;
    backend.disposeError = StateError('native dispose failed');

    await engine.disposeChain();

    expect(backend.disposed, isFalse);
    expect(backend.disposeCalls, 1);
    backend.disposeError = null;
    await engine.disposeChain();

    expect(backend.disposed, isTrue);
    expect(backend.disposeCalls, 2);
  });

  test('releaseFromScreen 使 session 失效但保留 backend 供全局复用', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final playbackSessionId = engine.newSession();

    await engine.releaseFromScreen();

    expect(engine.isActiveSession(playbackSessionId), isFalse);
    expect(backend.pauseCalls, 1);
    expect(backend.stopCalls, 0);
    expect(router.isRouted, isFalse);
    expect(backend.disposed, isFalse);
  });

  test('detach 暂停失败也会解绑会话并清理媒体状态', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    backend.pauseError = StateError('pause failed');

    await expectLater(engine.releaseFromScreen(), throwsStateError);

    expect(router.isRouted, isFalse);
    expect(container.read(mediaEngineProvider).currentMediaId, isNull);
    expect(backend.disposed, isFalse);
  });

  test('setSubtitleTrackData 加载或关闭视频字幕轨', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    await engine.setSubtitleTrackData('1\n00:00:00,000 --> 00:00:01,000\nHi\n');
    await engine.setSubtitleTrackData(null);

    expect(backend.subtitleTrackDataCalls, [
      '1\n00:00:00,000 --> 00:00:01,000\nHi\n',
      null,
    ]);
    expect(container.read(mediaEngineProvider).subtitleTrackEnabled, isFalse);
  });

  test('MediaSentencePlaybackDriver按绝对句子区间播放并接管锁屏切句', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final driver = MediaSentencePlaybackDriver(engine);
    final playbackSessionId = driver.newSession();
    var previousCalls = 0;
    var nextCalls = 0;
    driver.bindLockScreen(
      onPlay: () async {},
      onPause: () async {},
      onPrevious: () async => previousCalls++,
      onNext: () async => nextCalls++,
    );

    final playing = driver.playSentence(
      Sentence(
        index: 0,
        text: 'hello',
        startTime: Duration(seconds: 2),
        endTime: Duration(seconds: 5),
      ),
      playbackSessionId,
    );
    await Future<void>.delayed(Duration.zero);
    expect(backend.seekCalls.last, const Duration(seconds: 2));
    backend.emitPosition(const Duration(seconds: 5));
    await playing;

    await router.skipToPrevious();
    await router.skipToNext();
    expect(previousCalls, 1);
    expect(nextCalls, 1);

    driver.setSessionActive(true);
    await Future<void>.delayed(Duration.zero);
    expect(backend.startKeepAliveCalls, 1);
    expect(router.playbackState.value.playing, isTrue);
    driver.setProgressFrozen(true);
    await Future<void>.delayed(Duration.zero);
    expect(router.playbackState.value.speed, 0);
    driver.unbindLockScreen();
    await Future<void>.delayed(Duration.zero);
    expect(backend.stopKeepAliveCalls, 1);
  });

  test('MediaSentencePlaybackDriver 默认构造时按原句区间 seek 并设置终点', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final driver = MediaSentencePlaybackDriver(engine);
    final playbackSessionId = driver.newSession();

    final playing = driver.playSentence(
      Sentence(
        index: 0,
        text: 'hello',
        startTime: const Duration(seconds: 2),
        endTime: const Duration(seconds: 5),
      ),
      playbackSessionId,
    );
    await Future<void>.delayed(Duration.zero);

    expect(backend.seekCalls.last, const Duration(seconds: 2));
    expect(backend.playbackEndCalls, contains(const Duration(seconds: 5)));
    backend.emitPosition(const Duration(seconds: 5));
    await playing;
  });

  test('MediaSentencePlaybackDriver 注入播放范围后第一句从句首播到中点', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final sentences = [
      Sentence(
        index: 0,
        text: 'hello',
        startTime: const Duration(seconds: 2),
        endTime: const Duration(seconds: 5),
      ),
      Sentence(
        index: 1,
        text: 'world',
        startTime: const Duration(seconds: 7),
        endTime: const Duration(seconds: 8),
      ),
    ];
    final driver = MediaSentencePlaybackDriver(
      engine,
      ranges: SentencePlaybackRanges.build(sentences: sentences),
    );
    final playbackSessionId = driver.newSession();

    // 第一句：起点为自身 start 2 秒，终点为与第二句的中点 6 秒。
    final playing = driver.playSentence(sentences[0], playbackSessionId);
    await Future<void>.delayed(Duration.zero);

    expect(backend.seekCalls.last, const Duration(seconds: 2));
    expect(backend.playbackEndCalls, contains(const Duration(seconds: 6)));
    backend.emitPosition(const Duration(seconds: 6));
    await playing;
  });

  test('MediaSentencePlaybackDriver在播放中即时更新并保留新速度', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);
    final driver = MediaSentencePlaybackDriver(engine);
    final playbackSessionId = driver.newSession();

    final firstPlayback = driver.playSentence(
      Sentence(
        index: 0,
        text: 'first sentence',
        startTime: const Duration(seconds: 1),
        endTime: const Duration(seconds: 3),
      ),
      playbackSessionId,
    );
    await Future<void>.delayed(Duration.zero);
    expect(backend.playing, isTrue);
    expect(backend.rate, 1.0);

    await driver.setSpeed(1.5);
    expect(backend.rate, 1.5);

    backend.emitPosition(const Duration(seconds: 3));
    expect(await firstPlayback, SentencePlaybackResult.completed);

    final secondPlayback = driver.playSentence(
      Sentence(
        index: 1,
        text: 'second sentence',
        startTime: const Duration(seconds: 3),
        endTime: const Duration(seconds: 5),
      ),
      playbackSessionId,
    );
    await Future<void>.delayed(Duration.zero);
    expect(backend.rateCalls.last, 1.5);

    backend.emitPosition(const Duration(seconds: 5));
    expect(await secondPlayback, SentencePlaybackResult.completed);
  });

  test('ProviderContainer dispose 时释放 backend，避免热重启残留 native 链路', () async {
    final engine = container.read(mediaEngineProvider.notifier);
    await engine.loadMedia(item(), 1.0);

    container.dispose();
    await Future<void>.delayed(Duration.zero);
    container = ProviderContainer();

    expect(router.isRouted, isFalse);
    expect(backend.stopCalls, 1);
    expect(backend.disposed, isTrue);
  });
}
