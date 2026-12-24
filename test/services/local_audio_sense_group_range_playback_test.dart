import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/services/playback_audio_session.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:echo_loop/services/pronunciation/local_audio_sense_group_range_playback.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/shared/fake_audio_clip_player_backend.dart';

void main() {
  const start = Duration(seconds: 1);
  const end = Duration(seconds: 3);

  late Directory appDir;
  late AppDatabase database;
  late FakeAudioClipPlayerBackend backend;
  late LocalAudioClipPlayer clipPlayer;
  late LocalAudioSenseGroupRangePlayback playback;

  setUp(() async {
    appDir = await Directory.systemTemp.createTemp('range-playback-');
    appDataDirectoryOverride = appDir;
    await File('${appDir.path}/a.mp3').writeAsBytes(const [0]);
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    final now = DateTime(2026, 12, 24);
    await database.audioItemDao.upsert(
      AudioItemsCompanion(
        id: const Value('a1'),
        name: const Value('Test'),
        audioPath: const Value('a.mp3'),
        addedDate: Value(now),
        updatedAt: Value(now),
      ),
    );
    backend = FakeAudioClipPlayerBackend();
    clipPlayer = LocalAudioClipPlayer(backend: backend);
    playback = LocalAudioSenseGroupRangePlayback(
      audioItemDao: database.audioItemDao,
      audioClipPlayer: clipPlayer,
      playbackSpeed: () => 0.75,
    );
  });

  tearDown(() async {
    await clipPlayer.dispose();
    await database.close();
    appDataDirectoryOverride = null;
    await appDir.delete(recursive: true);
  });

  test('未指定速度时用默认速度，播放中可即时变速', () async {
    final playing = playback.play('a1', start, end);
    await backend.firstOpen.future;
    expect(backend.openedStarts, [start]);

    await playback.setPlaybackSpeed(1.25);
    expect(backend.rates, [0.75, 1.25]);

    backend.positionController.add(end);
    await playing;
  });

  test('调用方指定的速度优先于默认速度', () async {
    final playing = playback.play('a1', start, end, speed: 0.5);
    await backend.firstOpen.future;
    expect(backend.rates, [0.5]);

    await playback.cancel();
    await expectLater(playing, completes);
  });

  test('系统中断时停止并结束请求，保留位置供继续播放', () async {
    final interruptions = StreamController<AudioInterruptionEvent>.broadcast();
    addTearDown(interruptions.close);
    playback = LocalAudioSenseGroupRangePlayback(
      audioItemDao: database.audioItemDao,
      audioClipPlayer: clipPlayer,
      audioSession: PlaybackAudioSession.withPort(
        () async => (
          activate: () async => true,
          interruptions: interruptions.stream,
          becomingNoisy: const Stream<void>.empty(),
        ),
      ),
    );
    final playing = playback.play('a1', start, end);
    await backend.firstOpen.future;
    const interruptedAt = Duration(seconds: 2);
    backend.currentPosition = interruptedAt;

    interruptions.add(
      AudioInterruptionEvent(true, AudioInterruptionType.unknown),
    );
    await playing;
    expect(playback.currentPosition, interruptedAt);
  });

  test('材料不存在时抛错，供讲解页提示用户', () async {
    await expectLater(playback.play('missing', start, end), throwsStateError);
    expect(backend.opened, isEmpty);
  });
}
