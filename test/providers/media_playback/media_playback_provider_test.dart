import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' hide PlaybackState;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/features/rating_prompt/data/rating_prompt_task_completion_store.dart';
import 'package:echo_loop/features/rating_prompt/rating_prompt_providers.dart';
import 'package:echo_loop/database/app_database.dart' hide AudioItem;
import 'package:echo_loop/database/daos/playback_state_dao.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/listening_practice_state.dart';
import 'package:echo_loop/models/media_load_result.dart';
import 'package:echo_loop/models/playback_settings.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/models/sentence_focus_reason.dart';
import 'package:echo_loop/models/study_stage.dart';
import 'package:echo_loop/models/word_highlight_binding.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/providers/learned_vocabulary_tracker_provider.dart';
import 'package:echo_loop/providers/audio_sentences_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/providers/media_playback/media_playback_provider.dart';
import 'package:echo_loop/providers/settings_provider.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:echo_loop/services/media_session_router.dart';
import 'package:echo_loop/services/storage_service.dart';
import 'package:echo_loop/services/study_time_service.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/skewed_clock.dart';
import '../../helpers/shared/fake_media_player_backend.dart';
import '../../helpers/shared/now_playing_artwork.dart';

class _FailOnceStudyTimeService extends StudyTimeService {
  _FailOnceStudyTimeService(AppDatabase database)
    : super(
        database.dailyStudyRecordDao,
        database.dailyStageStudyRecordDao,
        statisticsDao: database.studyStatisticsDao,
      );

  bool failNextSessionDuration = false;
  int sessionDurationCalls = 0;
  void Function()? onRecordSessionDuration;

  @override
  Future<void> recordSessionDurations({
    required Duration studyDuration,
    Duration inputDuration = Duration.zero,
    required StudyStage stage,
    DateTime? date,
  }) async {
    sessionDurationCalls += 1;
    onRecordSessionDuration?.call();
    if (failNextSessionDuration) {
      failNextSessionDuration = false;
      throw StateError('simulated final statistics flush failure');
    }
    await super.recordSessionDurations(
      studyDuration: studyDuration,
      inputDuration: inputDuration,
      stage: stage,
      date: date,
    );
  }
}

/// 记录任务完成写入，用于断言随心听返回时的任务完成判定。
class _RecordingCompletionStore extends RatingPromptTaskCompletionStore {
  _RecordingCompletionStore(super.preferences);

  final List<DateTime> records = [];

  @override
  Future<bool> recordCompletion(DateTime time) {
    records.add(time);
    return super.recordCompletion(time);
  }
}

late _RecordingCompletionStore _completionStore;

void main() {
  late Directory appDir;
  late File mediaFile;
  late FakeMediaPlayerBackend backend;
  late FakeAudioItemDao audioItemDao;
  late FakeBookmarkDao bookmarkDao;
  late _MockPlaybackStateDao playbackStateDao;
  late MediaSessionRouter router;
  late ProviderContainer container;
  late AppDatabase database;
  late _FailOnceStudyTimeService studyTimeService;
  late List<Sentence> transcriptSentences;

  /// 收藏当前字幕第 [index] 句（收藏只存该句的时间区间）。
  Future<void> bookmarkSentence(int index) {
    final sentence = transcriptSentences[index];
    return bookmarkDao.addBookmark(
      BookmarksCompanion(
        audioItemId: const Value('media-playback-test'),
        sentenceText: Value(sentence.text),
        startTime: Value(sentence.startTime.inMilliseconds / 1000.0),
        endTime: Value(sentence.endTime.inMilliseconds / 1000.0),
      ),
    );
  }

  final sentences = <Sentence>[
    Sentence(
      index: 0,
      text: 'First sentence.',
      startTime: const Duration(seconds: 43),
      endTime: const Duration(seconds: 50),
    ),
    Sentence(
      index: 1,
      text: 'Second sentence.',
      startTime: const Duration(seconds: 60),
      endTime: const Duration(seconds: 70),
    ),
    Sentence(
      index: 2,
      text: 'Third sentence.',
      startTime: const Duration(seconds: 80),
      endTime: const Duration(seconds: 90),
    ),
    Sentence(
      index: 3,
      text: 'Fourth sentence.',
      startTime: const Duration(seconds: 100),
      endTime: const Duration(seconds: 110),
    ),
  ];

  setUp(() async {
    disableNowPlayingArtwork();
    SharedPreferences.setMockInitialValues({});
    _completionStore = _RecordingCompletionStore(
      await SharedPreferences.getInstance(),
    );
    SharedPreferences.setMockInitialValues({});
    appDir = await Directory.systemTemp.createTemp('echo-loop-media-playback-');
    appDataDirectoryOverride = appDir;
    mediaFile = File('${appDir.path}/echo-loop-media-playback.mp4');
    await mediaFile.writeAsBytes(const [0, 1, 2]);
    backend = FakeMediaPlayerBackend()
      ..setDuration(const Duration(seconds: 120));
    transcriptSentences = List<Sentence>.of(sentences);
    audioItemDao = FakeAudioItemDao()
      ..transcriptSrtStore['media-playback-test'] =
          '1\n00:00:43,000 --> 00:00:50,000\nFirst sentence.\n';
    bookmarkDao = FakeBookmarkDao()
      ..transcripts['media-playback-test'] = transcriptSentences;
    playbackStateDao = _MockPlaybackStateDao();
    database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    studyTimeService = _FailOnceStudyTimeService(database);
    when(() => playbackStateDao.getByAudioId(any()))
        .thenAnswer((_) async => null);
    router = MediaSessionRouter(defaultHandler: BaseAudioHandler());
    container = ProviderContainer(
      overrides: dedupeOverrides([
        appDatabaseProvider.overrideWithValue(database),
        mediaBackendFactoryProvider.overrideWithValue(() => backend),
        mediaSessionRouterProvider.overrideWithValue(router),
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        bookmarkDaoProvider.overrideWithValue(bookmarkDao),
        playbackStateDaoProvider.overrideWithValue(playbackStateDao),
        studyTimeServiceProvider.overrideWithValue(studyTimeService),
        ratingPromptTaskCompletionStoreProvider.overrideWithValue(
          _completionStore,
        ),
        audioSentencesProvider.overrideWith(
          (ref, audioItemId) => transcriptSentences,
        ),
        // 既有用例描述的是播放间隔关闭时的按句区间，显式关闭以保持原有断言。
        appSettingsProvider.overrideWith(
          () => TestAppSettings(const AppSettingsState(playGapEnabled: false)),
        ),
      ]),
    );
  });

  tearDown(() async {
    container.dispose();
    await database.close();
    appDataDirectoryOverride = null;
    if (await appDir.exists()) await appDir.delete(recursive: true);
  });

  AudioItem item() => AudioItem(
    id: 'media-playback-test',
    name: 'Media Playback Test',
    audioPath: mediaFile.uri.pathSegments.last,
    addedDate: DateTime(2026, 7, 25),
    transcriptSource: TranscriptSource.local,
  );

  Future<MediaPlayback> loadController() async {
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.load(item());
    await Future<void>.delayed(Duration.zero);
    return controller;
  }

  test('加载视频时恢复已保存的全文与收藏播放设置', () async {
    await StorageService.saveSettings(
      const ListeningPracticeSettingsStore(
        full: PlaybackSettings(
          loopWhole: true,
          loopSentence: false,
          wholeLoopCount: 5,
          sentenceLoopCount: 4,
        ),
        bookmark: PlaybackSettings(
          loopWhole: true,
          loopSentence: false,
          wholeLoopCount: 3,
          sentenceLoopCount: 6,
          sentenceInterval: Duration(seconds: 4),
        ),
      ),
    );

    await loadController();

    final state = container.read(mediaPlaybackProvider);
    expect(state.fullSettings.loopWhole, isTrue);
    expect(state.fullSettings.loopSentence, isFalse);
    expect(state.fullSettings.wholeLoopCount, 5);
    expect(state.fullSettings.sentenceLoopCount, 4);
    expect(state.bookmarkSettings.loopWhole, isTrue);
    expect(state.bookmarkSettings.loopSentence, isFalse);
    expect(state.bookmarkSettings.wholeLoopCount, 3);
    expect(state.bookmarkSettings.sentenceLoopCount, 6);
    expect(state.bookmarkSettings.sentenceInterval, const Duration(seconds: 4));
  });

  Future<void> waitForSentenceStatistics({int minimumWords = 2}) async {
    for (var attempt = 0; attempt < 20; attempt += 1) {
      final record = await database.dailyStudyRecordDao.getByDate(
        DateTime.now(),
      );
      if ((record?.inputWords ?? 0) >= minimumWords) return;
      await Future<void>.delayed(Duration.zero);
    }
    fail('Timed out waiting for asynchronous sentence statistics write.');
  }

  Future<void> waitForStudyDuration() async {
    for (var attempt = 0; attempt < 20; attempt += 1) {
      final record = await database.dailyStudyRecordDao.getByDate(
        DateTime.now(),
      );
      if ((record?.studyTimeMilliseconds ?? 0) >= 1000) return;
      await Future<void>.delayed(Duration.zero);
    }
    fail('Timed out waiting for the asynchronous study duration write.');
  }

  test('随心听返回时有效学习超过 2 分钟记为任务完成', () {
    return runWithSkewedClock((advance) async {
      final controller = await loadController();
      final generation = controller.beginStudyPage();
      advance(const Duration(minutes: 3));

      await controller.finishStudyPage(generation: generation);

      expect(_completionStore.records, hasLength(1));
    });
  });

  test('随心听返回时有效学习不足 2 分钟不记为任务完成', () {
    return runWithSkewedClock((advance) async {
      final controller = await loadController();
      final generation = controller.beginStudyPage();
      advance(const Duration(seconds: 90));

      await controller.finishStudyPage(generation: generation);

      expect(_completionStore.records, isEmpty);
    });
  });

  test('finishStudyPage 等待未 checkpoint 的最终学习时长写入', () {
    return runWithSkewedClock((advance) async {
      final controller = await loadController();
      final generation = controller.beginStudyPage();

      advance(const Duration(milliseconds: 1100));
      await controller.finishStudyPage(generation: generation);

      final record = await database.dailyStudyRecordDao.getByDate(
        DateTime.now(),
      );
      expect(record?.studyTimeMilliseconds, greaterThanOrEqualTo(1000));
    });
  });

  test('退出时先保存断点再结束学习会话，多端同步不会上传旧断点', () {
    return runWithSkewedClock((advance) async {
      final controller = await loadController();
      final generation = controller.beginStudyPage();
      await controller.seekAbsolute(const Duration(seconds: 65));
      playbackStateDao.savedPositions.clear();
      List<Duration>? savedBeforeSessionEnd;
      studyTimeService.onRecordSessionDuration = () =>
          savedBeforeSessionEnd ??= [...playbackStateDao.savedPositions];
      advance(const Duration(seconds: 5));

      await controller.finishStudyPage(generation: generation);

      expect(savedBeforeSessionEnd, [const Duration(seconds: 65)]);
      expect(playbackStateDao.savedPositions, hasLength(1));
    });
  });

  test('媒体锁屏控制统一为上一首、播放暂停、下一首并保留对应行为', () async {
    final controller = await loadController();

    final subtitleControls = router.playbackState.value.controls
        .map((control) => control.action)
        .toList();
    expect(subtitleControls, [
      MediaAction.skipToPrevious,
      MediaAction.play,
      MediaAction.skipToNext,
    ]);
    expect(router.playbackState.value.androidCompactActionIndices, [0, 1, 2]);
    await router.skipToNext();
    expect(backend.seekCalls.last, const Duration(seconds: 60));

    await controller.releaseFromScreen();
    transcriptSentences.clear();
    await loadController();

    expect(
      router.playbackState.value.controls.map((control) => control.action),
      subtitleControls,
    );
    await router.skipToPrevious();
    await router.skipToNext();
    expect(backend.seekCalls.takeLast(2), [
      Duration.zero,
      const Duration(seconds: 10),
    ]);
  });

  test('退出先暂停再 flush 计时，断点使用暂停后的 backend 位置', () async {
    final controller = await loadController();
    final generation = controller.beginStudyPage();
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 12));
    await Future<void>.delayed(Duration.zero);
    backend.setPositionWithoutEvent(const Duration(seconds: 18));

    var pauseCallsAtFlush = 0;
    var routedWhenSaving = false;
    studyTimeService.onRecordSessionDuration = () {
      pauseCallsAtFlush = backend.pauseCalls;
    };
    playbackStateDao.onSave = () => routedWhenSaving = router.isRouted;

    await controller.finishStudyPage(generation: generation);

    expect(pauseCallsAtFlush, greaterThan(0));
    expect(routedWhenSaving, isTrue);
    expect(playbackStateDao.savedPositions.last, const Duration(seconds: 18));
    expect(router.isRouted, isFalse);
  });

  test('backend 暂停失败时仍 flush 计时、保存断点并解绑媒体会话', () async {
    final controller = await loadController();
    final generation = controller.beginStudyPage();
    backend.pauseError = StateError('simulated pause failure');
    playbackStateDao.onSave = () => expect(router.isRouted, isTrue);

    await expectLater(
      controller.finishStudyPage(generation: generation),
      throwsA(isA<StateError>()),
    );

    expect(studyTimeService.sessionDurationCalls, 1);
    expect(playbackStateDao.savedPositions, [Duration.zero]);
    expect(router.isRouted, isFalse);
  });

  test('统计 flush 失败时媒体退出仍 detach backend', () async {
    AppLogger.instance.clear();
    final controller = await loadController();
    final generation = controller.beginStudyPage();

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    studyTimeService.failNextSessionDuration = true;

    await controller.finishStudyPage(generation: generation);

    expect(backend.playing, isFalse);
    expect(backend.pauseCalls, greaterThan(0));
    expect(studyTimeService.sessionDurationCalls, 1);
    expect(
      AppLogger.instance.entries.any(
        (entry) =>
            entry.tag == 'StudyExit' &&
            entry.message.contains('timer flush failed'),
      ),
      isTrue,
    );
  });

  test('打开媒体前预读断点并作为 backend 初始位置', () async {
    when(() => playbackStateDao.getByAudioId('media-playback-test')).thenAnswer(
      (_) async => PlaybackState(
        audioItemId: 'media-playback-test',
        positionMs: 26000,
        playlistMode: PlaylistMode.full.index,
        savedAt: DateTime(2026, 7, 27),
      ),
    );

    await loadController();

    expect(backend.openInitialPositions, [const Duration(seconds: 26)]);
    expect(
      container.read(mediaPlaybackProvider).position,
      const Duration(seconds: 26),
    );
    expect(backend.seekCalls, isEmpty);
  });

  test('收藏模式恢复时焦点与断点所在收藏句一致', () async {
    await bookmarkSentence(0);
    await bookmarkSentence(2);
    when(() => playbackStateDao.getByAudioId('media-playback-test')).thenAnswer(
      (_) async => PlaybackState(
        audioItemId: 'media-playback-test',
        positionMs: const Duration(seconds: 80).inMilliseconds,
        playlistMode: PlaylistMode.bookmarks.index,
        savedAt: DateTime(2026, 8, 3),
      ),
    );

    await loadController();

    final state = container.read(mediaPlaybackProvider);
    expect(backend.openInitialPositions, [const Duration(seconds: 80)]);
    expect(backend.seekCalls, isEmpty);
    expect(state.position, const Duration(seconds: 80));
    expect(state.playlistMode, PlaylistMode.bookmarks);
    expect(state.currentFullIndex, 2);
    expect(state.currentBookmarkIndex, 2);
  });

  test('加载失败后可对同一媒体真正重试并成功', () async {
    backend
      ..closeStreamsOnDispose = false
      ..openError = StateError('open failed');
    final controller = container.read(mediaPlaybackProvider.notifier);

    expect(await controller.load(item()), MediaLoadResult.failure);
    expect(container.read(mediaPlaybackProvider).errorMessage, isNotNull);

    backend.openError = null;
    expect(await controller.load(item()), MediaLoadResult.ready);

    final state = container.read(mediaPlaybackProvider);
    expect(state.errorMessage, isNull);
    expect(state.duration, const Duration(seconds: 120));
    expect(backend.openCalls, hasLength(1));
  });

  test('加载中取消会忽略迟到结果且不保存临时断点', () async {
    final restoreCompleter = Completer<PlaybackState?>();
    when(() => playbackStateDao.getByAudioId('media-playback-test'))
        .thenAnswer((_) => restoreCompleter.future);
    final controller = container.read(mediaPlaybackProvider.notifier);
    final loadFuture = controller.load(item());
    await waitUntil(() => container.read(mediaPlaybackProvider).isLoading);

    await controller.cancelLoad();
    restoreCompleter.complete(
      PlaybackState(
        audioItemId: 'media-playback-test',
        positionMs: 26000,
        playlistMode: PlaylistMode.full.index,
        savedAt: DateTime(2026, 7, 29),
      ),
    );

    expect(await loadFuture, MediaLoadResult.cancelled);
    await Future<void>.delayed(Duration.zero);
    final state = container.read(mediaPlaybackProvider);
    expect(state.audioItem, isNull);
    expect(state.position, Duration.zero);
    expect(playbackStateDao.savedPositions, isEmpty);
  });

  test('点击讲解保持原焦点和位置，返回只同步收藏', () async {
    final controller = await loadController();
    backend.emitPosition(const Duration(seconds: 47));
    await Future<void>.delayed(Duration.zero);
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);
    final pauseCallsBefore = backend.pauseCalls;

    final returnPosition = await controller.prepareSentenceDetail();

    var state = container.read(mediaPlaybackProvider);
    expect(returnPosition, const Duration(seconds: 47));
    expect(state.currentFullIndex, 0);
    expect(state.position, const Duration(seconds: 47));
    expect(state.isPlaying, isFalse);
    expect(backend.pauseCalls, greaterThan(pauseCallsBefore));
    expect(backend.seekCalls, isEmpty);

    await bookmarkSentence(1);
    await controller.restoreAfterSentenceDetail(returnPosition);

    state = container.read(mediaPlaybackProvider);
    expect(state.bookmarkedIndices, {1});
    expect(state.sentences[1].isBookmarked, isTrue);
    expect(state.currentFullIndex, 0);
    expect(state.position, const Duration(seconds: 47));
    expect(backend.seekCalls, isEmpty);
  });

  test('讲解期间播放改变位置后返回恢复进入前的精确位置', () async {
    final controller = await loadController();
    backend.emitPosition(const Duration(seconds: 47));
    await Future<void>.delayed(Duration.zero);

    final returnPosition = await controller.prepareSentenceDetail();
    backend.emitPosition(const Duration(seconds: 65));
    await Future<void>.delayed(Duration.zero);

    await controller.restoreAfterSentenceDetail(returnPosition);

    final state = container.read(mediaPlaybackProvider);
    expect(state.currentFullIndex, 0);
    expect(state.position, const Duration(seconds: 47));
    expect(backend.seekCalls, [const Duration(seconds: 47)]);
    expect(state.isPlaying, isFalse);
  });

  test('讲解页预览句子画面只移动暂停中的位置，不高亮句首词也不改变焦点', () async {
    final controller = await loadController();
    backend.emitPosition(const Duration(seconds: 47));
    await Future<void>.delayed(Duration.zero);
    final returnPosition = await controller.prepareSentenceDetail();

    await controller.previewSentenceDetailPosition(const Duration(seconds: 51));

    final state = container.read(mediaPlaybackProvider);
    expect(backend.seekCalls.last, const Duration(seconds: 51));
    expect(state.currentFullIndex, 0);
    expect(state.isPlaying, isFalse);
    expect(
      container.read(mediaEngineProvider.notifier).wordHighlightPlaybackStatus,
      WordHighlightPlaybackStatus.idle,
    );

    await controller.restoreAfterSentenceDetail(returnPosition);

    expect(backend.seekCalls.last, const Duration(seconds: 47));
    expect(
      container.read(mediaPlaybackProvider).position,
      const Duration(seconds: 47),
    );
  });

  test('空收藏不进入收藏模式，也不触发暂停和对齐', () async {
    final controller = await loadController();
    final pauseCallsBefore = backend.pauseCalls;
    final seekCallsBefore = List<Duration>.of(backend.seekCalls);

    await controller.setPlaylistMode(PlaylistMode.bookmarks);

    expect(
      container.read(mediaPlaybackProvider).playlistMode,
      PlaylistMode.full,
    );
    expect(backend.pauseCalls, pauseCallsBefore);
    expect(backend.seekCalls, seekCallsBefore);
  });

  test('收藏模式取消最后一条后回全文并保持当前句', () async {
    await bookmarkSentence(1);
    final controller = await loadController();
    await controller.setPlaylistMode(PlaylistMode.bookmarks);

    await controller.toggleBookmark(1);

    final state = container.read(mediaPlaybackProvider);
    expect(state.playlistMode, PlaylistMode.full);
    expect(state.currentFullIndex, 1);
    expect(state.currentBookmarkIndex, isNull);
    expect(state.bookmarkedSentences, isEmpty);
    expect(state.isPlaying, isFalse);
  });

  test('四条收藏连续取消倒数第二条和最后一条后回退到前一条', () async {
    for (var index = 0; index < sentences.length; index += 1) {
      await bookmarkSentence(index);
    }
    final controller = await loadController();
    await controller.setPlaylistMode(PlaylistMode.bookmarks);
    await controller.selectBookmarkedSentence(2, autoPlay: false);

    await controller.toggleBookmark(2);
    expect(container.read(mediaPlaybackProvider).currentBookmarkIndex, 3);

    await controller.toggleBookmark(3);

    final state = container.read(mediaPlaybackProvider);
    expect(state.playlistMode, PlaylistMode.bookmarks);
    expect(state.bookmarkedIndices, {0, 1});
    expect(state.currentBookmarkIndex, 1);
  });

  test('讲解页返回时收藏已清空则回全文并保持原句', () async {
    await bookmarkSentence(1);
    final controller = await loadController();
    await controller.setPlaylistMode(PlaylistMode.bookmarks);
    final returnPosition = await controller.prepareSentenceDetail();
    final seekCallsBeforeReturn = backend.seekCalls.length;
    // 模拟在讲解页取消了第 1 句的收藏。
    await bookmarkDao.removeAllForAudio('media-playback-test');

    await controller.restoreAfterSentenceDetail(returnPosition);

    final state = container.read(mediaPlaybackProvider);
    expect(state.playlistMode, PlaylistMode.full);
    expect(state.currentFullIndex, 1);
    expect(state.currentBookmarkIndex, isNull);
    expect(state.bookmarkedSentences, isEmpty);
    expect(state.position, returnPosition);
    expect(backend.seekCalls.length, seekCallsBeforeReturn);
  });

  test('快速重复切换只执行一次暂停和位置对齐', () async {
    await bookmarkSentence(0);
    final controller = await loadController();
    backend.pauseDelay = const Duration(milliseconds: 40);
    final pauseCallsBefore = backend.pauseCalls;
    final seekCallsBefore = backend.seekCalls.length;

    await Future.wait([
      controller.setPlaylistMode(PlaylistMode.bookmarks),
      controller.setPlaylistMode(PlaylistMode.bookmarks),
    ]);

    expect(
      container.read(mediaPlaybackProvider).playlistMode,
      PlaylistMode.bookmarks,
    );
    expect(backend.pauseCalls, pauseCallsBefore + 1);
    expect(backend.seekCalls.length, seekCallsBefore + 1);
  });

  test('普通播放从真实进度续播，不吸附到第一句字幕开头', () async {
    final controller = await loadController();

    await controller.seekAbsolute(Duration.zero);
    expect(
      container.read(mediaPlaybackProvider).sentenceFocusReason,
      SentenceFocusReason.navigation,
    );
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);

    expect(backend.playCalls, 1);
    expect(backend.seekCalls.last, Duration.zero);
    expect(backend.seekCalls, isNot(contains(const Duration(seconds: 43))));
    expect(container.read(mediaPlaybackProvider).position, Duration.zero);
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);
    await controller.pause();
  });

  test('播放中进度回调同步进度条，并在空白区聚焦最近字幕', () async {
    final controller = await loadController();
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);

    backend.emitPosition(const Duration(seconds: 45));
    await Future<void>.delayed(Duration.zero);

    var state = container.read(mediaPlaybackProvider);
    expect(state.position, const Duration(seconds: 45));
    expect(state.currentFullIndex, 0);

    backend.emitPosition(const Duration(seconds: 58));
    await Future<void>.delayed(Duration.zero);

    state = container.read(mediaPlaybackProvider);
    expect(state.position, const Duration(seconds: 58));
    expect(state.currentFullIndex, 1);
    expect(state.sentenceFocusReason, SentenceFocusReason.playback);
    await controller.pause();
  });

  test('请求句末暂停后让当前句自然播完再暂停', () async {
    final controller = await loadController();
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);

    await controller.pauseAfterCurrentSentence();
    backend.emitPosition(const Duration(seconds: 49));
    await Future<void>.delayed(Duration.zero);
    expect(backend.pauseCalls, 0);

    backend.emitPosition(const Duration(seconds: 50));
    await waitUntil(() => backend.pauseCalls == 1);

    expect(container.read(mediaPlaybackProvider).isPlaying, isFalse);
  });

  test('点击全文句子后从句首播放，进度条跟随 position stream', () async {
    final controller = await loadController();

    await controller.selectFullSentence(1);
    await Future<void>.delayed(Duration.zero);

    expect(backend.seekCalls.last, const Duration(seconds: 60));
    expect(backend.playCalls, 1);
    var state = container.read(mediaPlaybackProvider);
    expect(state.position, const Duration(seconds: 60));
    expect(state.currentFullIndex, 1);
    expect(state.sentenceFocusReason, SentenceFocusReason.navigation);

    await controller.nextSentence();
    state = container.read(mediaPlaybackProvider);
    expect(state.currentFullIndex, 2);
    expect(state.sentenceFocusReason, SentenceFocusReason.navigation);

    backend.emitPosition(const Duration(seconds: 61));
    await Future<void>.delayed(Duration.zero);

    state = container.read(mediaPlaybackProvider);
    expect(state.position, const Duration(seconds: 61));
    expect(state.currentFullIndex, 1);
    await controller.pause();
  });

  test('点选全文句后 seek 短暂回退不切回相邻句', () async {
    transcriptSentences = [
      sentences[0].copyWith(endTime: const Duration(milliseconds: 59980)),
      ...sentences.skip(1),
    ];
    final controller = await loadController();

    await controller.selectFullSentence(1);
    await Future<void>.delayed(Duration.zero);
    expect(backend.playing, isTrue);

    // 目标句前 40ms 更接近上一句末尾；这是 iOS seek 后日志中观察到的回退。
    backend.emitPosition(const Duration(milliseconds: 59960));
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(mediaPlaybackProvider).position,
      const Duration(milliseconds: 59960),
    );
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 1);

    // 位置越过短暂保护窗口后，播放焦点仍恢复按真实位置切换。
    backend.emitPosition(const Duration(milliseconds: 60250));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 1);
    backend.emitPosition(const Duration(milliseconds: 59960));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);
    await controller.pause();
  });

  test('整篇循环进入下一遍后播放图标状态恢复为播放中', () async {
    final controller = await loadController();
    const interval = Duration(milliseconds: 100);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopWhole: true,
            wholeLoopCount: 2,
            wholeInterval: interval,
          ),
    );

    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);

    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    backend.emitPlaying(false);
    await Future<void>.delayed(Duration.zero);

    expect(container.read(mediaPlaybackProvider).isPlaying, isFalse);

    backend.emitCompleted();
    await waitUntil(
      () => container.read(mediaPlaybackProvider).wholeLoopsDone == 1,
    );
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);
    expect(router.playbackState.value.playing, isTrue);
    expect(router.playbackState.value.speed, 0);

    await waitUntil(() => backend.playCalls >= 2);

    expect(backend.seekCalls.last, Duration.zero);
    expect(backend.playCalls, 2);
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    await controller.pause();
    expect(container.read(mediaPlaybackProvider).isPlaying, isFalse);
  });

  test('循环间隔期间暴露间隔时长供环形倒计时，点击暂停后清除', () async {
    final controller = await loadController();
    const interval = Duration(milliseconds: 300);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopSentence: true,
            sentenceLoopCount: 2,
            sentenceInterval: interval,
          ),
    );

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 50));
    await waitUntil(
      () => container.read(mediaPlaybackProvider).playbackInterval != null,
    );

    expect(container.read(mediaPlaybackProvider).playbackInterval, interval);
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    await controller.pause();

    expect(container.read(mediaPlaybackProvider).playbackInterval, isNull);
    expect(container.read(mediaPlaybackProvider).isPlaying, isFalse);
  });

  test('循环间隔走完后环形倒计时收起，播放态保持到下一遍', () async {
    final controller = await loadController();
    const interval = Duration(milliseconds: 100);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopSentence: true,
            sentenceLoopCount: 2,
            sentenceInterval: interval,
          ),
    );

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 50));
    await waitUntil(
      () => container.read(mediaPlaybackProvider).playbackInterval != null,
    );
    await waitUntil(
      () => container.read(mediaPlaybackProvider).playbackInterval == null,
    );

    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    await controller.pause();
  });

  test('单句循环间隔期间保持暂停态图标，点击暂停取消待续播', () async {
    final controller = await loadController();
    const interval = Duration(milliseconds: 100);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopSentence: true,
            sentenceLoopCount: 2,
            sentenceInterval: interval,
          ),
    );

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 50));
    await waitUntil(
      () => container.read(mediaPlaybackProvider).sentenceRepeatsDone == 1,
    );

    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);
    expect(router.playbackState.value.playing, isTrue);
    expect(router.playbackState.value.speed, 0);
    expect(router.playbackState.value.controls, contains(MediaControl.pause));

    await controller.pause();
    expect(container.read(mediaPlaybackProvider).isPlaying, isFalse);
    expect(router.playbackState.value.controls, contains(MediaControl.play));

    // 等待配置的间隔确实到期，确认被暂停取消的续播没有再次调用 backend。
    await Future<void>.delayed(interval + const Duration(milliseconds: 20));
    expect(backend.playCalls, 1);
  });

  test('最后一遍完成后显示播放并从头重播', () async {
    final controller = await loadController();
    const interval = Duration(milliseconds: 10);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopSentence: true,
            sentenceLoopCount: 2,
            sentenceInterval: interval,
          ),
    );
    await controller.seekAbsolute(const Duration(seconds: 105));

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 110));
    await waitUntil(() => backend.playCalls == 2);

    backend.emitPosition(const Duration(seconds: 110));
    await waitUntil(() => !container.read(mediaPlaybackProvider).isPlaying);
    expect(router.playbackState.value.controls, contains(MediaControl.play));

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 3);
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);
    await controller.pause();
  });

  test('自然播完后退出页面仍将断点保存为开头', () async {
    final controller = await loadController();
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);
    backend.emitPosition(const Duration(seconds: 120));
    await Future<void>.delayed(Duration.zero);

    backend.emitCompleted();
    await waitUntil(() => backend.pauseCalls == 1);

    await controller.releaseFromScreen();

    expect(playbackStateDao.savedPositions.last, Duration.zero);
  });

  test('播放中开启单句循环会立即从当前句句首接管', () async {
    final controller = await loadController();
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 65));
    await Future<void>.delayed(Duration.zero);

    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopSentence: true,
            sentenceLoopCount: 2,
            sentenceInterval: Duration.zero,
          ),
    );

    await waitUntil(() => backend.playCalls == 2);
    expect(backend.seekCalls.last, const Duration(seconds: 60));
    final state = container.read(mediaPlaybackProvider);
    expect(state.currentFullIndex, 1);
    expect(state.sentenceRepeatsDone, 0);
    expect(backend.playCalls, 2);

    await controller.pause();
  });

  test('播放中关闭单句循环会从当前位置立即恢复连续播放', () async {
    final controller = await loadController();
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopSentence: true,
            sentenceLoopCount: 2,
            sentenceInterval: Duration.zero,
          ),
    );
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 65));
    await waitUntil(() => backend.position == const Duration(seconds: 65));
    final seeksBeforeDisable = backend.seekCalls.length;

    final disableLoop = controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(loopSentence: false),
    );

    await waitUntil(() => backend.playCalls >= 2);
    await disableLoop;
    expect(backend.seekCalls.length, seeksBeforeDisable + 1);
    expect(backend.seekCalls.last, const Duration(seconds: 65));
    expect(backend.position, const Duration(seconds: 65));
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    await controller.pause();
  });

  test('播放中切换整篇循环会在本遍结束时按最新设置决定是否回卷', () async {
    final controller = await loadController();
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);

    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopWhole: true,
            wholeLoopCount: 2,
            wholeInterval: Duration.zero,
          ),
    );
    backend.emitCompleted();
    await waitUntil(() => backend.playCalls >= 2);

    expect(backend.seekCalls.last, Duration.zero);
    expect(container.read(mediaPlaybackProvider).wholeLoopsDone, 1);

    await controller.pause();
  });

  test('整篇循环中拖动进度会保留已完成遍数', () async {
    final controller = await loadController();
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopWhole: true,
            wholeLoopCount: 3,
            wholeInterval: Duration.zero,
          ),
    );
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);
    backend.emitCompleted();
    await waitUntil(() => backend.playCalls >= 2);
    expect(container.read(mediaPlaybackProvider).wholeLoopsDone, 1);

    await controller.seekAbsolute(const Duration(seconds: 65));
    await waitUntil(() => backend.playCalls >= 3);

    final state = container.read(mediaPlaybackProvider);
    expect(state.position, const Duration(seconds: 65));
    expect(state.wholeLoopsDone, 1);

    await controller.pause();
  });

  test('整篇循环中点选句子会保留已完成遍数', () async {
    final controller = await loadController();
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopWhole: true,
            wholeLoopCount: 3,
            wholeInterval: Duration.zero,
          ),
    );
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);
    backend.emitCompleted();
    await waitUntil(() => backend.playCalls >= 2);
    expect(container.read(mediaPlaybackProvider).wholeLoopsDone, 1);

    await controller.selectFullSentence(1);
    await waitUntil(() => backend.playCalls >= 3);

    final state = container.read(mediaPlaybackProvider);
    expect(state.currentFullIndex, 1);
    expect(state.position, const Duration(seconds: 60));
    expect(state.wholeLoopsDone, 1);

    await controller.pause();
  });

  test('整篇循环遍间停顿期间点选句子，旧循环不得把新播放拉回开头', () async {
    final controller = await loadController();
    const interval = Duration(seconds: 2);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopWhole: true,
            wholeLoopCount: 3,
            wholeInterval: interval,
          ),
    );
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);
    final intervalWatch = Stopwatch()..start();
    backend.emitCompleted();
    await waitUntil(
      () => container.read(mediaPlaybackProvider).wholeLoopsDone == 1,
    );

    // 整篇播完后处于遍间停顿；停顿期间用户点选第 2 句，新播放随即开始。
    await controller.selectFullSentence(1);
    await waitUntil(() => backend.playCalls >= 2);
    expect(
      intervalWatch.elapsed,
      lessThan(interval),
      reason: '点选必须发生在遍间停顿内，否则未覆盖该时序',
    );

    // 等过原停顿时长：旧循环若仍回卷，会在新播放之后 seek 到 0。
    await Future<void>.delayed(
      interval + const Duration(milliseconds: 300) - intervalWatch.elapsed,
    );

    expect(backend.seekCalls.last, const Duration(seconds: 60));
    expect(
      container.read(mediaPlaybackProvider).position,
      const Duration(seconds: 60),
    );
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    await controller.pause();
  });

  test('收藏播放中切换单句循环设置不重启当前逐句播放', () async {
    await bookmarkSentence(0);
    final controller = await loadController();
    await controller.setPlaylistMode(PlaylistMode.bookmarks);
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);
    final playCallsBeforeToggle = backend.playCalls;
    final seekCallsBeforeToggle = backend.seekCalls.length;

    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(loopSentence: true),
    );

    expect(backend.playCalls, playCallsBeforeToggle);
    expect(backend.seekCalls.length, seekCallsBeforeToggle);
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    await controller.pause();
  });

  test('暂停时切换单句循环只更新设置，不会自动播放', () async {
    final controller = await loadController();

    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(loopSentence: true),
    );

    expect(backend.playCalls, 0);
    expect(container.read(mediaPlaybackProvider).settings.loopSentence, isTrue);
  });

  test('单句播放中暂停后再次播放从精确暂停位置继续', () async {
    final controller = await loadController();
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(loopSentence: true, sentenceLoopCount: 2),
    );

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    const pausedAt = Duration(seconds: 46);
    backend.emitPosition(pausedAt);
    await waitUntil(() => backend.position == pausedAt);
    await controller.pause();

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 2);
    expect(backend.seekCalls.last, pausedAt);
    expect(container.read(mediaPlaybackProvider).sentenceRepeatsDone, 0);
    await controller.pause();
  });

  test('开启暂停后从句首继续时，单句播放从当前句句首重新播放', () async {
    await container
        .read(appSettingsProvider.notifier)
        .setResumeFromSentenceStartEnabled(true);
    final controller = await loadController();
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(loopSentence: true, sentenceLoopCount: 2),
    );

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    const pausedAt = Duration(seconds: 46);
    backend.emitPosition(pausedAt);
    await waitUntil(() => backend.position == pausedAt);
    await controller.pause();

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 2);
    expect(backend.seekCalls.last, sentences.first.startTime);
    await controller.pause();
  });

  test('开启暂停后从句首继续时，整篇播放从暂停所在句的句首继续', () async {
    await container
        .read(appSettingsProvider.notifier)
        .setResumeFromSentenceStartEnabled(true);
    final controller = await loadController();

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    const pausedAt = Duration(seconds: 46);
    backend.emitPosition(pausedAt);
    await waitUntil(() => backend.position == pausedAt);
    await controller.pause();

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 2);
    expect(backend.seekCalls.last, sentences.first.startTime);
    await controller.pause();
  });

  for (final (description, stopFirstMedia) in [
    ('中途暂停', (MediaPlayback controller) async => controller.pause()),
    ('自然播完', (MediaPlayback controller) async => backend.emitCompleted()),
  ]) {
    test('上一个媒体$description后切换媒体，新媒体从自己的断点播放', () async {
      await container
          .read(appSettingsProvider.notifier)
          .setResumeFromSentenceStartEnabled(true);
      const checkpoint = Duration(seconds: 85);
      when(() => playbackStateDao.getByAudioId('next-media')).thenAnswer(
        (_) async => PlaybackState(
          audioItemId: 'next-media',
          positionMs: checkpoint.inMilliseconds,
          playlistMode: PlaylistMode.full.index,
          savedAt: DateTime(2026, 7, 27),
        ),
      );
      final controller = await loadController();
      unawaited(controller.play());
      await waitUntil(() => backend.playCalls == 1);
      const stoppedAt = Duration(seconds: 46);
      backend.emitPosition(stoppedAt);
      await waitUntil(() => backend.position == stoppedAt);
      await stopFirstMedia(controller);
      await waitUntil(() => !container.read(mediaPlaybackProvider).isPlaying);
      await controller.releaseFromScreen();

      await controller.load(item().copyWith(id: 'next-media'));
      backend.seekCalls.clear();
      unawaited(controller.play());
      await waitUntil(() => backend.playCalls == 2);

      expect(backend.openInitialPositions.last, checkpoint);
      expect(backend.seekCalls, isEmpty);
      await controller.pause();
    });
  }

  for (final resumeFromSentenceStart in [false, true]) {
    test(
      '播放中来回切换全文与收藏，各自从自己的句子继续（暂停后从句首继续：$resumeFromSentenceStart）',
      () async {
        await container
            .read(appSettingsProvider.notifier)
            .setResumeFromSentenceStartEnabled(resumeFromSentenceStart);
        await bookmarkSentence(0);
        final controller = await loadController();
        await controller.selectFullSentence(2, autoPlay: false);
        await controller.setPlaylistMode(PlaylistMode.bookmarks);
        unawaited(controller.play());
        await waitUntil(() => backend.playCalls == 1);
        backend.emitPosition(const Duration(seconds: 46));
        await waitUntil(() => backend.position == const Duration(seconds: 46));

        await controller.setPlaylistMode(PlaylistMode.full);
        unawaited(controller.play());
        await waitUntil(() => backend.playCalls == 2);
        expect(container.read(mediaPlaybackProvider).currentFullIndex, 2);
        expect(backend.seekCalls.last, sentences[2].startTime);

        backend.emitPosition(const Duration(seconds: 85));
        await waitUntil(() => backend.position == const Duration(seconds: 85));
        await controller.setPlaylistMode(PlaylistMode.bookmarks);
        unawaited(controller.play());
        await waitUntil(() => backend.playCalls == 3);
        expect(container.read(mediaPlaybackProvider).currentBookmarkIndex, 0);
        expect(backend.seekCalls.last, sentences[0].startTime);
        await controller.pause();
      },
    );
  }

  test('收藏模式暂停后取消当前句，从接替的收藏句句首播放', () async {
    await bookmarkSentence(0);
    await bookmarkSentence(2);
    final controller = await loadController();
    await controller.setPlaylistMode(PlaylistMode.bookmarks);
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 46));
    await waitUntil(() => backend.position == const Duration(seconds: 46));
    await controller.pause();

    await controller.toggleBookmark(0);
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 2);

    expect(container.read(mediaPlaybackProvider).currentBookmarkIndex, 2);
    expect(backend.seekCalls.last, sentences[2].startTime);
    await controller.pause();
  });

  test('开启暂停后从句首继续时，讲解页播放其他句后返回仍从原句继续', () async {
    await container
        .read(appSettingsProvider.notifier)
        .setResumeFromSentenceStartEnabled(true);
    final controller = await loadController();
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 46));
    await waitUntil(() => backend.position == const Duration(seconds: 46));
    final returnPosition = await controller.prepareSentenceDetail();
    // 模拟讲解页播放了第 3 句。
    await controller.previewSentenceDetailPosition(const Duration(seconds: 85));

    await controller.restoreAfterSentenceDetail(returnPosition);
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 2);

    expect(backend.seekCalls.last, sentences[0].startTime);
    await controller.pause();
  });

  test('意群以独立速度试听后，整篇续播恢复会话速度', () async {
    final controller = await loadController();
    final sessionSpeed = container
        .read(mediaPlaybackProvider)
        .settings
        .playbackSpeed;

    final group = controller.senseGroupRangePlayback.play(
      'media-playback-test',
      const Duration(seconds: 43),
      const Duration(seconds: 45),
      speed: 0.6,
    );
    await waitUntil(() => backend.playCalls == 1);
    expect(backend.rateCalls.last, 0.6);
    backend.emitPosition(const Duration(seconds: 45));
    await group;

    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 2);
    expect(backend.rateCalls.last, sessionSpeed);
    await controller.pause();
  });

  test('按句媒体播放自然完成后异步记录学习统计', () {
    return runWithSkewedClock((advance) async {
      final controller = await loadController();
      final studyPageGeneration = controller.beginStudyPage();
      await controller.updateSettings(
        container
            .read(mediaPlaybackProvider)
            .settings
            .copyWith(
              loopSentence: true,
              sentenceLoopCount: 1,
              sentenceInterval: Duration.zero,
            ),
      );

      unawaited(controller.play());
      await waitUntil(() => backend.playCalls == 1);
      advance(const Duration(milliseconds: 1100));
      // 区间播放以到达句尾位置作为自然完成信号；直接发整媒体完成事件会因
      // fake backend 未同步到区间终点而被 MediaEngine 判为失败。
      backend.emitPosition(const Duration(seconds: 50));
      await waitForSentenceStatistics();
      await controller.pause();
      await controller.endStudyPage(studyPageGeneration);
      await waitForStudyDuration();
      await container.read(learnedVocabularyTrackerProvider).flush();

      final record = await database.dailyStudyRecordDao.getByDate(
        DateTime.now(),
      );
      expect(record?.studyTimeMilliseconds, greaterThanOrEqualTo(1000));
      expect(record?.inputTimeMilliseconds, greaterThanOrEqualTo(1000));
      expect(
        record?.inputTimeMilliseconds,
        lessThanOrEqualTo(record?.studyTimeMilliseconds ?? 0),
      );
      expect(record?.inputWords, 2);
      final stageRecord = (await database.dailyStageStudyRecordDao.getByDate(
        DateTime.now(),
      )).singleWhere((item) => item.stage == StudyStage.freePlayer);
      expect(stageRecord.studyTimeMilliseconds, greaterThanOrEqualTo(1000));
      expect(
        stageRecord.inputTimeMilliseconds,
        lessThanOrEqualTo(stageRecord.studyTimeMilliseconds),
      );
      expect(await database.learnedWordFormDao.countAll(), 2);
    });
  });

  test('连续媒体播放自然完成后异步记录所有已听句子的词数和词汇', () {
    return runWithSkewedClock((advance) async {
      final controller = await loadController();
      final studyPageGeneration = controller.beginStudyPage();

      unawaited(controller.play());
      await waitUntil(() => backend.playCalls == 1);
      advance(const Duration(milliseconds: 1100));
      backend.emitPosition(const Duration(seconds: 120));
      backend.emitCompleted();

      await waitForSentenceStatistics(minimumWords: 8);
      await controller.endStudyPage(studyPageGeneration);
      await container.read(studyTimeServiceProvider).flush();
      await waitForStudyDuration();
      await container.read(learnedVocabularyTrackerProvider).flush();

      final record = await database.dailyStudyRecordDao.getByDate(
        DateTime.now(),
      );
      expect(record?.inputWords, 8);
      expect(await database.learnedWordFormDao.countAll(), 5);
    });
  });

  test('releaseFromScreen 后迟到的底层播放事件不再污染状态且 backend 保留', () async {
    backend.closeStreamsOnDispose = false;
    final controller = await loadController();
    unawaited(controller.play());
    await Future<void>.delayed(Duration.zero);

    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    await controller.releaseFromScreen();
    backend.emitPlaying(true);
    backend.emitPosition(const Duration(seconds: 88));
    await Future<void>.delayed(Duration.zero);

    final state = container.read(mediaPlaybackProvider);
    expect(state.isPlaying, isFalse);
    expect(state.position, Duration.zero);
    expect(backend.disposed, isFalse);
  });

  test('旧页面 token 不能释放新页面的媒体会话', () async {
    final controller = await loadController();
    final oldPage = controller.beginStudyPage();
    final newPage = controller.beginStudyPage();

    await controller.releaseFromScreen(studyPageGeneration: oldPage);

    expect(router.isRouted, isTrue);
    await controller.endStudyPage(newPage);
  });

  test('MediaEngine 被学习模式释放后，同一媒体再次进入会重新加载', () async {
    backend.closeStreamsOnDispose = false;
    final controller = await loadController();
    final engine = container.read(mediaEngineProvider.notifier);

    await engine.releaseFromScreen();

    expect(await controller.load(item()), MediaLoadResult.ready);
    expect(backend.openCalls, hasLength(2));
    expect(
      container.read(mediaPlaybackProvider).duration,
      const Duration(seconds: 120),
    );
    expect(backend.disposed, isFalse);
  });

  test('上一段会话隐藏视频轨后，新会话加载时恢复视频轨与界面显示一致', () async {
    final controller = await loadController();
    await controller.setVisualTrackVisible(false);
    expect(backend.videoTrackCalls.last, isFalse);
    await controller.releaseFromScreen();

    // 后端跨媒体复用：视频轨关闭会保留到下一段会话，但新会话界面默认显示视频。
    final nextItem = AudioItem(
      id: 'media-playback-test-next',
      name: 'Media Playback Test Next',
      audioPath: mediaFile.uri.pathSegments.last,
      addedDate: DateTime(2026, 7, 25),
      transcriptSource: TranscriptSource.local,
    );
    expect(await controller.load(nextItem), MediaLoadResult.ready);

    expect(container.read(mediaPlaybackProvider).visualTrackVisible, isTrue);
    expect(backend.videoTrackCalls.last, isTrue);
  });

  test('视频字幕默认关闭，且由 media controller 统一管理', () async {
    final controller = await loadController();

    expect(container.read(mediaPlaybackProvider).videoSubtitleVisible, isFalse);
    expect(backend.subtitleTrackDataCalls, [null]);

    await controller.setVideoSubtitleVisible(true);
    await controller.setVisualTrackExpanded(true);

    var state = container.read(mediaPlaybackProvider);
    expect(state.videoSubtitleVisible, isTrue);
    expect(state.visualTrackExpanded, isTrue);
    expect(
      backend.subtitleTrackDataCalls.last,
      '1\n00:00:43,000 --> 00:00:50,000\nFirst sentence.\n',
    );

    await controller.setVisualTrackVisible(false);

    state = container.read(mediaPlaybackProvider);
    expect(state.visualTrackVisible, isFalse);
    expect(state.visualTrackExpanded, isFalse);
    expect(backend.videoTrackCalls.last, isFalse);
  });

  test('解码后的画面方向同步到媒体状态', () async {
    await loadController();

    backend.emitLandscapeVideo(true);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(mediaPlaybackProvider).isLandscapeVideo, isTrue);

    backend.emitLandscapeVideo(false);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(mediaPlaybackProvider).isLandscapeVideo, isFalse);
  });

  test('解码后的画面比例同步到媒体状态', () async {
    await loadController();

    backend.emitVideoAspectRatio(4 / 3);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(mediaPlaybackProvider).videoAspectRatio,
      closeTo(4 / 3, 0.0001),
    );

    backend.emitVideoAspectRatio(9 / 16);
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(mediaPlaybackProvider).videoAspectRatio,
      closeTo(9 / 16, 0.0001),
    );
  });

  test('播放间隔开启后，单句循环的播放起点扩展到前一句与本句的中点', () async {
    final controller = await loadController();
    await container.read(appSettingsProvider.notifier).setPlayGapEnabled(true);
    unawaited(controller.play());
    await waitUntil(() => backend.playCalls == 1);
    backend.emitPosition(const Duration(seconds: 65));
    await Future<void>.delayed(Duration.zero);

    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(
            loopSentence: true,
            sentenceLoopCount: 2,
            sentenceInterval: Duration.zero,
          ),
    );

    // 第 2 句 [60s, ...] 的左界为第 1 句结束 50s 与其开始 60s 的中点 55s。
    await waitUntil(() => backend.playCalls == 2);
    expect(backend.seekCalls.last, const Duration(seconds: 55));

    await controller.pause();
  });

  test('Provider 销毁会释放 media chain', () async {
    await loadController();

    expect(router.isRouted, isTrue);

    container.dispose();
    await waitUntil(() => backend.disposed);
    container = ProviderContainer();

    expect(router.isRouted, isFalse);
    expect(backend.stopCalls, 1);
  });
}

class _MockPlaybackStateDao extends Mock implements PlaybackStateDao {
  final savedPositions = <Duration>[];
  void Function()? onSave;

  @override
  Future<void> saveState(PlaybackStatesCompanion entry) async {
    onSave?.call();
    savedPositions.add(Duration(milliseconds: entry.positionMs.value));
  }
}

extension<T> on Iterable<T> {
  List<T> takeLast(int count) {
    final values = toList();
    return values.sublist(values.length - count);
  }
}

Future<void> waitUntil(
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 1),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!predicate()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('Timed out waiting for condition.');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}
