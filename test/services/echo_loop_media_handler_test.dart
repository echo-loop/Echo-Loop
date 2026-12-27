import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:echo_loop/services/echo_loop_media_handler.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/shared/fake_media_player_backend.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late FakeMediaPlayerBackend backend;
  late StreamController<AudioInterruptionEvent> interruptions;
  late int focusRequests;

  setUp(() {
    backend = FakeMediaPlayerBackend();
    interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    focusRequests = 0;
  });

  tearDown(() => interruptions.close());

  Future<EchoLoopMediaHandler> createHandler({
    bool requestsAudioFocus = true,
    bool isGranted = true,
  }) async {
    final handler = EchoLoopMediaHandler(
      backend,
      requestsAudioFocus: requestsAudioFocus,
      openSession: () async => (
        activate: () async {
          focusRequests++;
          return isGranted;
        },
        interruptions: interruptions.stream,
        becomingNoisy: const Stream<void>.empty(),
      ),
    );
    addTearDown(handler.dispose);
    await handler.configureInterruptions();
    return handler;
  }

  Future<void> interrupt(bool begin, AudioInterruptionType type) {
    interruptions.add(AudioInterruptionEvent(begin, type));
    return pumpEventQueue();
  }

  test('升级后已开始播放的媒体也会切换到新版锁屏封面', () async {
    final dir = await Directory.systemTemp.createTemp('artwork_test_');
    appDataDirectoryOverride = dir;
    addTearDown(() async {
      appDataDirectoryOverride = null;
      await dir.delete(recursive: true);
    });
    final old = await File('${dir.path}/now_playing_artwork.png')
        .writeAsString('旧封面');
    final handler = await createHandler();
    handler.setNowPlaying(id: '1', title: '试听');
    await handler.prepareArtwork();
    final uri = handler.mediaItem.value!.artUri!;
    expect(uri, isNot(old.uri));
    expect(
      await File.fromUri(uri).readAsBytes(),
      await File('assets/icon/app-icon-1024.png').readAsBytes(),
    );
  });

  test('起播时申请音频焦点，被拒绝也照常播放', () async {
    final handler = await createHandler(isGranted: false);
    await handler.playBackend();
    await pumpEventQueue();

    expect(focusRequests, 1);
    expect(backend.playing, isTrue);
  });

  test('短暂中断后恢复播放', () async {
    final handler = await createHandler();
    await handler.playBackend();

    await interrupt(true, AudioInterruptionType.pause);
    expect(backend.playing, isFalse);

    await interrupt(false, AudioInterruptionType.pause);
    expect(backend.playing, isTrue);
  });

  test('其他应用长期占用焦点时保持暂停', () async {
    final handler = await createHandler();
    await handler.playBackend();

    await interrupt(true, AudioInterruptionType.unknown);
    await interrupt(false, AudioInterruptionType.pause);
    expect(backend.playing, isFalse);
  });

  test('中断期间任务自己暂停后不再恢复', () async {
    final handler = await createHandler();
    await handler.playBackend();

    await interrupt(true, AudioInterruptionType.pause);
    await handler.pauseBackend();
    await interrupt(false, AudioInterruptionType.pause);
    expect(backend.playing, isFalse);
  });

  test('句间停顿时被中断也通知任务暂停，结束后由任务续播', () async {
    final handler = await createHandler();
    final commands = <String>[];
    handler
      ..setTransportHandlers(
        onPlay: () async => commands.add('play'),
        onPause: () async => commands.add('pause'),
      )
      ..setLogicalPlaying(true);

    await interrupt(true, AudioInterruptionType.pause);
    // 任务的暂停可能稍后才到达播放器，不应取消恢复。
    await handler.pauseBackend();
    await interrupt(false, AudioInterruptionType.pause);
    expect(commands, ['pause', 'play']);
  });

  test('退出任务后中断结束不再播放', () async {
    final handler = await createHandler();
    final commands = <String>[];
    handler.setTransportHandlers(
      onPlay: () async => commands.add('play'),
      onPause: () async => commands.add('pause'),
    );
    await handler.playBackend();

    await interrupt(true, AudioInterruptionType.pause);
    handler.setTransportHandlers();
    await interrupt(false, AudioInterruptionType.pause);
    expect(commands, ['pause']);
  });

  test('不申请焦点的平台中断结束后不自动恢复', () async {
    final handler = await createHandler(requestsAudioFocus: false);
    await handler.playBackend();

    await interrupt(true, AudioInterruptionType.pause);
    await interrupt(false, AudioInterruptionType.pause);
    expect(focusRequests, 0);
    expect(backend.playing, isFalse);
  });
}
