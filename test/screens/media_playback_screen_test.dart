import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart' hide PlaybackState;
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' hide AudioItem;
import 'package:echo_loop/database/daos/playback_state_dao.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/listening_practice_state.dart';
import 'package:echo_loop/models/playback_settings.dart';
import 'package:echo_loop/models/sentence_focus_reason.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/providers/audio_sentences_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/providers/media_playback/media_playback_provider.dart';
import 'package:echo_loop/providers/favorite_sentence_lifecycle_provider.dart';
import 'package:echo_loop/providers/practice_media_split_provider.dart';
import 'package:echo_loop/router/app_router.dart' show rootRouteObserver;
import 'package:echo_loop/providers/sentence_ai_provider.dart';
import 'package:echo_loop/providers/sentence_translation_provider.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/screens/media_playback_screen.dart';
import 'package:echo_loop/screens/sentence_detail_screen.dart';
import 'package:echo_loop/services/media_session_router.dart';
import 'package:echo_loop/services/sentence_ai_api_client.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:echo_loop/widgets/common/capsule_selector.dart';
import 'package:echo_loop/widgets/common/media_visual_surface.dart';
import 'package:echo_loop/widgets/common/paragraph_sentence_list_card.dart';
import 'package:echo_loop/widgets/common/practice_media_split_geometry.dart';
import 'package:echo_loop/widgets/common/masked_sentence_tile.dart';
import 'package:echo_loop/widgets/common/free_player_sentence_pager.dart';
import 'package:echo_loop/widgets/practice/sentence_explanation_view.dart';
import 'package:echo_loop/widgets/practice/practice_progress_section.dart';
import 'package:echo_loop/widgets/dictionary/dictionary_panel_host.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/widgets/common/playback_controls.dart'
    show PlaybackToggleIcon, playbackCenterIconKey;
import 'package:echo_loop/widgets/study/study_elapsed_label.dart';
import 'package:go_router/go_router.dart';
import 'package:mocktail/mocktail.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:flutter_riverpod/misc.dart';

import '../helpers/mock_providers.dart';
import '../helpers/shared/fake_media_player_backend.dart';
import '../helpers/test_app.dart';

class _MockApiClient extends Mock implements SentenceAiApiClient {}

void main() {
  setUpAll(() {
    registerFallbackValue(_FakePlaybackStatesCompanion());
  });

  late FakeMediaPlayerBackend backend;
  late MediaSessionRouter router;
  late Directory appDir;
  late File mediaFile;
  late File audioFile;
  late AudioItem item;
  late FakeAudioItemDao audioItemDao;

  final transcriptSentences = <Sentence>[
    Sentence(
      index: 0,
      text: 'First sentence.',
      startTime: const Duration(seconds: 1),
      endTime: const Duration(seconds: 3),
    ),
    Sentence(
      index: 1,
      text: 'Second sentence.',
      startTime: const Duration(seconds: 4),
      endTime: const Duration(seconds: 6),
    ),
  ];

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    appDir = await Directory.systemTemp.createTemp('echo-loop-video-screen-');
    appDataDirectoryOverride = appDir;
    backend = FakeMediaPlayerBackend();
    router = MediaSessionRouter(defaultHandler: BaseAudioHandler());
    mediaFile = File('${appDir.path}/echo-loop-video-screen.mp4');
    await mediaFile.writeAsBytes(const [0, 1, 2]);
    audioFile = File('${appDir.path}/echo-loop-audio-screen.mp3');
    await audioFile.writeAsBytes(const [0, 1, 2]);
    audioItemDao = FakeAudioItemDao()
      ..transcriptSrtStore['video-screen'] =
          '1\n00:00:01,000 --> 00:00:03,000\nFirst sentence.\n';
    item = AudioItem(
      id: 'video-screen',
      name: 'Screen Video',
      audioPath: 'echo-loop-video-screen.mp4',
      addedDate: DateTime(2026, 7, 24),
      transcriptSource: TranscriptSource.local,
    );
  });

  /// 视频分栏尺寸偏好不落盘，避免用例之间互相影响。
  Override mediaSplitOverride([
    PracticeMediaSplit mediaSplit = PracticeMediaSplit.empty,
  ]) => practiceMediaSplitProvider.overrideWithBuild(
    (ref, notifier) => mediaSplit,
  );

  List<Override> mediaOverrides({
    bool withTranscript = false,
    Future<List<Sentence>>? transcriptFuture,
    List<Sentence>? transcriptOverride,
    PlaybackStateDao? playbackStateDao,
    PracticeMediaSplit mediaSplit = PracticeMediaSplit.empty,
  }) {
    final isolatedPlaybackStateDao =
        playbackStateDao ?? _MockPlaybackStateDao();
    // 收藏按区间定位到当前字幕：替身使用与页面一致的字幕。
    final bookmarkDao = TestBookmarkDao();
    if (withTranscript && transcriptFuture == null) {
      bookmarkDao.transcripts[item.id] =
          transcriptOverride ?? transcriptSentences;
    }
    if (playbackStateDao == null) {
      when(() => isolatedPlaybackStateDao.getByAudioId(any()))
          .thenAnswer((_) async => null);
      when(() => isolatedPlaybackStateDao.saveState(any()))
          .thenAnswer((_) async {});
    }
    return [
      mediaBackendFactoryProvider.overrideWithValue(() => backend),
      mediaSessionRouterProvider.overrideWithValue(router),
      playbackStateDaoProvider.overrideWithValue(isolatedPlaybackStateDao),
      bookmarkDaoProvider.overrideWithValue(bookmarkDao),
      favoriteSentenceLifecycleProvider.overrideWithValue(
        _TestFavoriteSentenceLifecycle(bookmarkDao),
      ),
      mediaSplitOverride(mediaSplit),
      if (withTranscript) ...[
        audioItemDaoProvider.overrideWithValue(audioItemDao),
        audioSentencesProvider.overrideWith(
          (ref, audioItemId) =>
              transcriptFuture ?? (transcriptOverride ?? transcriptSentences),
        ),
        ...learningSettingsOverrides(),
        sentenceAiNotifierProvider.overrideWithValue(
          SentenceAiNotifier(
            cacheDao: createStubbedMockCacheDao(),
            apiClient: _MockApiClient(),
          ),
        ),
      ],
    ];
  }

  /// 在卸载 ProviderScope 前等待底层媒体链路 release，避免异步释放跨用例。
  Future<void> releaseMediaPage(WidgetTester tester) async {
    final screen = find.byType(MediaPlaybackScreen);
    if (screen.evaluate().isEmpty) return;
    final container = ProviderScope.containerOf(tester.element(screen.first));
    // 必须先取消 MediaPlayback 的 load generation，再解绑 MediaEngine；只释放
    // engine 会让旧 controller 的迟到 load 结果跨越测试边界写回状态。
    unawaited(container.read(mediaPlaybackProvider.notifier).cancelLoad());
    await container.read(mediaEngineProvider.notifier).releaseFromScreen();
  }

  void testMediaWidgets(
    String description,
    Future<void> Function(WidgetTester tester) body,
  ) {
    testWidgets(description, (tester) async {
      // flutter_test 会在相邻用例间保留上一棵 widget tree；先切出旧的
      // ProviderScope，确保 keep-alive controller 不会被下一用例复用。
      await releaseMediaPage(tester);
      await tester.pumpWidget(const SizedBox.shrink());
      // ProviderScope 的 onDispose 通过异步生命周期队列释放 backend；切出旧树后
      // 先把该队列推进完，再创建下一用例的 MediaEngine。
      await tester.pump(const Duration(seconds: 6));
      await body(tester);
      // body 可能只等待 backend 就绪；让 MediaPlayback 的最后一帧状态提交完成，
      // 再开始下一用例的作用域切换，避免前一用例的 load 回调跨越测试边界。
      await tester.pump(const Duration(milliseconds: 500));
      // 必须在测试回调仍运行时卸载 ProviderScope；仅替换其 child 会保留
      // keep-alive Provider，导致媒体 controller/engine 跨测试污染。
      // 唯一 key 让根节点类型变化，确保旧 ProviderScope 真正销毁。
      await releaseMediaPage(tester);
      await tester.pumpWidget(
        KeyedSubtree(key: UniqueKey(), child: const SizedBox.shrink()),
      );
      await tester.pump(const Duration(seconds: 6));
    });
  }

  Future<void> pumpMediaReady(
    WidgetTester tester, {
    bool requireVideoView = true,
    bool waitForPlaybackReady = true,
  }) async {
    final screen = find.byType(MediaPlaybackScreen);
    final container = ProviderScope.containerOf(tester.element(screen.first));
    for (var i = 0; i < 40; i += 1) {
      // 本地媒体探测包含真实文件 IO；只推进 fake clock 不会让它完成。
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final state = container.read(mediaPlaybackProvider);
      if (backend.openCalls.isNotEmpty &&
          (!waitForPlaybackReady ||
              (!state.isLoading &&
                  !state.isTranscriptLoading &&
                  find
                      .byKey(const ValueKey('managed-media-loading'))
                      .evaluate()
                      .isEmpty &&
                  find
                      .byKey(const ValueKey('media-startup-canvas'))
                      .evaluate()
                      .isEmpty &&
                  find
                      .byKey(const ValueKey('media-progress-elapsed-label'))
                      .evaluate()
                      .isNotEmpty)) &&
          (!requireVideoView ||
              find
                  .byKey(const ValueKey('fake-video-view'))
                  .evaluate()
                  .isNotEmpty)) {
        // 媒体容器就绪后，字幕 Provider 仍可能在下一帧提交结果；多推进一小段
        // 时间，避免后续断言观察到“媒体已就绪但字幕尚未挂载”的中间态。
        await tester.pump(const Duration(milliseconds: 500));
        return;
      }
    }
    final state = container.read(mediaPlaybackProvider);
    fail(
      '媒体页面未就绪: loading=${state.isLoading}, '
      'transcriptLoading=${state.isTranscriptLoading}, '
      'openCalls=${backend.openCalls.length}',
    );
  }

  Future<void> updatePlaybackSettings(
    WidgetTester tester,
    MediaPlayback controller,
    PlaybackSettings settings,
  ) async {
    final update = controller.updateSettings(settings);
    // 生命周期队列和 SharedPreferences 会在 tester 的 fake-async zone 中
    // 通过微任务及平台消息完成；推进一帧后再等待其 Future，避免测试回调悬挂。
    await tester.pump();
    await update;
  }

  Future<void> pumpUntil(
    WidgetTester tester,
    bool Function() condition, {
    String reason = 'condition was not met',
  }) async {
    for (var frame = 0; frame < 40 && !condition(); frame += 1) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(condition(), isTrue, reason: reason);
  }

  tearDown(() async {
    // 页面卸载会异步保存播放断点，先给 Drift 写入一个真实事件循环机会，
    // 再清理临时目录，避免释放流程访问已删除的测试数据库文件。
    await Future<void>.delayed(const Duration(milliseconds: 100));
    appDataDirectoryOverride = null;
    if (await appDir.exists()) await appDir.delete(recursive: true);
  });

  testMediaWidgets('加载后渲染视觉区，隐藏画面后显示折叠条', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    expect(find.text('Failed to load video'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(backend.openCalls, isNotEmpty);
    expect(find.text('No subtitles available'), findsOneWidget);
    expect(find.text('Screen Video'), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-video-view')), findsOneWidget);
    final viewportWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    final videoViewport = backend.videoViewSizes.last;
    expect(videoViewport.width, lessThan(viewportWidth));
    // 宽屏将控制区以外的余高交给观看画布，实际视频由 media_kit
    // 在画布内等比 contain，不再让 Flutter 画布固定为 16:9。
    expect(videoViewport.height, greaterThan(0));

    await tester.tap(find.byKey(const ValueKey('media-visual-surface')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('media-fullscreen-button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('media-subtitle-track-button')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('media-visual-play-pause-button')),
      findsOneWidget,
    );
    await tester.tap(
      find.byKey(const ValueKey('media-visual-play-pause-button')),
    );
    await tester.pump();
    expect(backend.playCalls, 1);
    await tester.tap(
      find.byKey(const ValueKey('media-visual-play-pause-button')),
    );
    await tester.pump();
    expect(backend.pauseCalls, 1);
    await tester.tap(find.byKey(const ValueKey('media-hide-visual-button')));
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.byKey(const ValueKey('media-visual-collapsed-bar')),
      findsOneWidget,
    );
    expect(backend.videoTrackCalls, contains(false));
  });

  testMediaWidgets('画面按钮开关字幕遮罩', (tester) async {
    // 遮罩设置按视频存库并受外键约束，测试库里需先有这条视频。
    final database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    addTearDown(database.close);
    await tester.runAsync(
      () => database
          .into(database.audioItems)
          .insert(
            AudioItemsCompanion.insert(
              id: item.id,
              name: item.name,
              addedDate: item.addedDate,
              updatedAt: item.addedDate,
              audioPath: Value(item.audioPath),
            ),
          ),
    );
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
          appDatabaseProvider.overrideWithValue(database),
        ]),
      ),
    );
    await pumpMediaReady(tester);
    final mask = find.byKey(const ValueKey('video-subtitle-mask'));
    final maskButton = find.byKey(const ValueKey('media-subtitle-mask-button'));
    expect(mask, findsNothing);

    await tester.tap(find.byKey(const ValueKey('media-visual-surface')));
    await tester.pump();
    await tester.tap(maskButton);
    await tester.pump();
    expect(mask, findsOneWidget);
    // 默认遮罩位于画面底部。
    final surfaceRect = tester.getRect(
      find.byKey(const ValueKey('media-video-canvas')),
    );
    expect(tester.getRect(mask).center.dy, greaterThan(surfaceRect.center.dy));
    // 开启遮罩后收起播放控件，避免播放按钮压住遮罩手柄。
    expect(
      tester
          .widget<IgnorePointer>(
            find
                .ancestor(of: maskButton, matching: find.byType(IgnorePointer))
                .first,
          )
          .ignoring,
      isTrue,
    );

    await tester.tap(find.byKey(const ValueKey('media-visual-surface')));
    await tester.pump();
    await tester.tap(maskButton);
    await tester.pump();
    expect(mask, findsNothing);
    await tester.pump(const Duration(seconds: 3));
  });

  testMediaWidgets('音频随心听使用媒体引擎且只隐藏视频画面', (tester) async {
    final audioItem = AudioItem(
      id: item.id,
      name: 'Screen Audio',
      audioPath: 'echo-loop-audio-screen.mp3',
      addedDate: item.addedDate,
    );
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: audioItem),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester, requireVideoView: false);

    expect(backend.openCalls, [audioFile.path]);
    expect(backend.videoViewSizes, isEmpty);
    expect(find.byKey(const ValueKey('media-visual-surface')), findsNothing);
    expect(find.byKey(const ValueKey('media-control-panel')), findsOneWidget);
    expect(find.byKey(const ValueKey('media-progress-bar')), findsOneWidget);
    expect(find.text('Screen Audio'), findsOneWidget);
    expect(find.text('No subtitles available'), findsOneWidget);
  });

  testMediaWidgets('随心听速度按钮使用胶囊选择器，只列出常用档位并应用选择', (tester) async {
    final audioItem = AudioItem(
      id: item.id,
      name: 'Screen Audio',
      audioPath: 'echo-loop-audio-screen.mp3',
      addedDate: item.addedDate,
    );
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: audioItem),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester, requireVideoView: false);

    final capsule = find.byType(CapsuleSelector<double>);
    expect(capsule, findsOneWidget);
    await tester.tap(find.descendant(of: capsule, matching: find.text('1.0x')));
    await tester.pumpAndSettle();

    for (final label in [
      '0.5x',
      '0.7x',
      '0.8x',
      '0.9x',
      '1.2x',
      '1.5x',
      '2.0x',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
    for (final label in ['0.4x', '0.6x', '1.1x', '1.3x', '1.4x']) {
      expect(find.text(label), findsNothing);
    }

    await tester.tap(find.text('1.2x'));
    await tester.pumpAndSettle();

    expect(find.text('0.5x'), findsNothing);
    expect(
      find.descendant(of: capsule, matching: find.text('1.2x')),
      findsOneWidget,
    );
  });

  testMediaWidgets('已创建意群播放器后退出页面不在卸载期修改媒体状态', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    ProviderScope.containerOf(context)
        .read(mediaPlaybackProvider.notifier)
        .senseGroupRangePlayback;

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  for (final pauseFails in [false, true]) {
    testMediaWidgets('页面直接卸载时安全完成媒体收尾（暂停失败：$pauseFails）', (tester) async {
      final visible = ValueNotifier(true);
      addTearDown(visible.dispose);
      await tester.pumpWidget(
        createTestApp(
          ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, show, child) => show
                ? MediaPlaybackScreen(audioItem: item)
                : const SizedBox.shrink(),
          ),
          overrides: mediaOverrides(withTranscript: true),
        ),
      );
      await pumpMediaReady(tester);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MediaPlaybackScreen)),
      );
      final controller = container.read(mediaPlaybackProvider.notifier);
      controller.senseGroupRangePlayback;
      unawaited(controller.play());
      await tester.pump();
      expect(backend.playing, isTrue);

      // 保留应用级 ProviderScope，直接卸载页面；不能预先调用 release 掩盖 dispose 问题。
      AppLogger.instance.clear();
      if (pauseFails) backend.pauseError = StateError('exit pause failure');
      visible.value = false;
      await tester.pumpAndSettle();
      expect(
        AppLogger.instance.entries.any(
          (entry) => entry.message.contains('media finish start'),
        ),
        isTrue,
      );
      // 收尾包含定时器和文件 IO，按完成日志推进模拟时钟，而不是等待固定时长。
      bool cleanupFinished() => AppLogger.instance.entries.any(
        (entry) =>
            entry.message.contains('media finish complete') ||
            entry.message.contains('media dispose cleanup failed'),
      );
      for (var frame = 0; frame < 50 && !cleanupFinished(); frame++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(() => Future<void>(() {}));
      }
      expect(cleanupFinished(), isTrue, reason: '页面收尾必须完成');
      expect(tester.takeException(), isNull);
      if (!pauseFails) expect(backend.playing, isFalse);
      expect(
        AppLogger.instance.entries.any(
          (entry) => entry.message.contains(
            'Tried to modify a provider while the widget tree was building',
          ),
        ),
        isFalse,
      );
      expect(
        AppLogger.instance.entries.any(
          (entry) => entry.message.contains('media dispose cleanup failed'),
        ),
        pauseFails,
        reason: '后台释放失败必须记录，且不能成为未处理的异步异常',
      );
      expect(router.isRouted, isFalse);
      expect(container.read(mediaPlaybackProvider).audioItem, isNull);
      // 故障注入只覆盖本次页面退出，应用级 ProviderScope 清理恢复正常后端。
      backend.pauseError = null;
    });
  }

  testMediaWidgets('视频播放控制区避让底部系统安全区', (tester) async {
    final originalPhysicalSize = tester.view.physicalSize;
    final originalDevicePixelRatio = tester.view.devicePixelRatio;
    final originalPadding = tester.view.padding;
    final originalViewPadding = tester.view.viewPadding;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    // 模拟退出沉浸式全屏后的瞬间：普通 padding 可能暂时为 0，
    // 但系统导航栏的 viewPadding 已经恢复。
    tester.view.padding = const FakeViewPadding();
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);

    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(),
      ),
    );
    await pumpMediaReady(tester);

    final playButton = tester.getRect(
      find.descendant(
        of: find.byKey(const ValueKey('media-control-panel')),
        matching: find.byKey(playbackCenterIconKey(PlaybackToggleIcon.play)),
      ),
    );
    expect(playButton.bottom, lessThanOrEqualTo(844 - 34));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.devicePixelRatio = originalDevicePixelRatio;
    tester.view.physicalSize = originalPhysicalSize;
    tester.view.padding = originalPadding;
    tester.view.viewPadding = originalViewPadding;
    await tester.pump();
  });

  testMediaWidgets('键盘快捷键控制播放和切换字幕句', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    // 键盘事件需要先让媒体页获得焦点。
    await tester.tap(find.byKey(const ValueKey('media-visual-surface')));
    await tester.pump();

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(backend.playCalls, 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(backend.pauseCalls, 1);
    // MediaEngine 以 200ms 轮询确认播放 session 已失效；推进时钟让该轮询自行释放。
    await tester.pump(const Duration(milliseconds: 200));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pump();
    expect(backend.seekCalls.last, const Duration(seconds: 4));

    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pump();
    expect(backend.seekCalls.last, const Duration(seconds: 1));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    // 卸载媒体页并推进启动保护定时器，避免测试结束时遗留 pending timer。
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('字幕读取期间显示加载态，不提前显示无字幕空态', (tester) async {
    final transcriptCompleter = Completer<List<Sentence>>();
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptFuture: transcriptCompleter.future,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 10));

    expect(find.byKey(const ValueKey('media-startup-canvas')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('media-transcript-loading-indicator')),
      findsOneWidget,
    );
    expect(find.text('No transcript'), findsNothing);

    transcriptCompleter.complete(transcriptSentences);
    await pumpMediaReady(tester);
    for (var i = 0; i < 20; i += 1) {
      await tester.pump(const Duration(milliseconds: 100));
      if (find.byType(ParagraphSentenceListCard).evaluate().isNotEmpty) {
        break;
      }
    }

    final card = tester.widget<ParagraphSentenceListCard>(
      find.byType(ParagraphSentenceListCard),
    );
    expect(card.sentences.map((sentence) => sentence.text), [
      'First sentence.',
      'Second sentence.',
    ]);

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    // 释放 Drift 查询流的关闭定时器，避免测试框架误报 pending timer。
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('字幕列表不等待 media_kit 初始化完成即可出现', (tester) async {
    final blockingBackend = _BlockingOpenMediaPlayerBackend();
    backend = blockingBackend;
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );

    for (var i = 0; i < 20; i += 1) {
      await tester.pump(const Duration(milliseconds: 10));
      if (find.byType(ParagraphSentenceListCard).evaluate().isNotEmpty) break;
    }

    expect(backend.openCalls, isNotEmpty);
    expect(blockingBackend.openCompleter.isCompleted, isFalse);
    final card = tester.widget<ParagraphSentenceListCard>(
      find.byType(ParagraphSentenceListCard),
    );
    expect(card.sentences.first.text, 'First sentence.');

    blockingBackend.openCompleter.complete();
    await pumpMediaReady(tester);
  });

  testMediaWidgets('恢复断点前不显示零进度，backend 直接从断点位置打开', (tester) async {
    final playbackStateDao = _MockPlaybackStateDao();
    when(() => playbackStateDao.getByAudioId(item.id)).thenAnswer(
      (_) async => PlaybackState(
        audioItemId: item.id,
        positionMs: 26000,
        playlistMode: PlaylistMode.full.index,
        savedAt: DateTime(2026, 7, 27),
      ),
    );
    final blockingBackend = _BlockingOpenMediaPlayerBackend()
      ..setDuration(const Duration(seconds: 66));
    backend = blockingBackend;
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(playbackStateDao: playbackStateDao),
      ),
    );

    for (var i = 0; i < 20; i += 1) {
      await tester.pump(const Duration(milliseconds: 10));
      if (backend.openCalls.isNotEmpty) break;
    }

    expect(backend.openInitialPositions, [const Duration(seconds: 26)]);
    expect(
      find.byKey(const ValueKey('media-progress-placeholder')),
      findsOneWidget,
    );
    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(
      find.byKey(const ValueKey('media-progress-elapsed-label')),
      findsNothing,
    );

    blockingBackend.openCompleter.complete();
    await pumpMediaReady(tester);
    for (var i = 0; i < 20; i += 1) {
      await tester.pump(const Duration(milliseconds: 50));
      if (find
              .byKey(const ValueKey('media-progress-elapsed-label'))
              .evaluate()
              .isNotEmpty &&
          find
              .byKey(const ValueKey('media-progress-remaining-label'))
              .evaluate()
              .isNotEmpty) {
        break;
      }
    }

    final elapsed = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-elapsed-label')),
    );
    final remaining = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-remaining-label')),
    );
    expect(elapsed.data, '0:26');
    expect(remaining.data, '-0:40');
  });

  testMediaWidgets('视频随心听 AppBar 提供与音频一致的定时停止入口', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    await tester.tap(find.byIcon(Icons.timer_outlined));
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('Sleep timer'), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);
    await tester.tap(find.text('5 min'));
    await tester.pump(const Duration(milliseconds: 500));

    expect(
      find.descendant(
        of: find.byType(AppBar),
        matching: find.textContaining(RegExp(r'^\d\d:\d\d$')),
      ),
      findsOneWidget,
    );
  });

  testMediaWidgets('列表模式字幕在当前自适应栏位内接入句子讲解回调', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final cardFinder = find.byType(ParagraphSentenceListCard);
    expect(cardFinder, findsOneWidget);
    expect(find.byType(TabBar), findsNothing);
    expect(find.byType(TabBarView), findsOneWidget);
    final card = tester.widget<ParagraphSentenceListCard>(cardFinder);
    expect(card.onSentenceExplanationTap, isNotNull);

    final cardRect = tester.getRect(cardFinder);
    final viewportWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(cardRect.left, greaterThan(0));
    expect(cardRect.right, closeTo(viewportWidth, 0.1));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('sparkle 打开非当前句讲解时不 seek 或改变随心听焦点', (tester) async {
    final audioItem = AudioItem(
      id: 'audio-screen',
      name: 'Screen Audio',
      audioPath: 'echo-loop-audio-screen.mp3',
      addedDate: DateTime(2026, 7, 24),
      transcriptSource: TranscriptSource.local,
    );
    audioItemDao.transcriptSrtStore['audio-screen'] =
        '1\n00:00:01,000 --> 00:00:03,000\nFirst sentence.\n';

    await tester.pumpWidget(
      createTestScreen(
        MediaPlaybackScreen(audioItem: audioItem),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester, requireVideoView: false);

    final card = tester.widget<ParagraphSentenceListCard>(
      find.byType(ParagraphSentenceListCard),
    );
    final screenContext = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(screenContext);
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);
    card.onSentenceExplanationTap!(transcriptSentences.last);
    await tester.pumpAndSettle();

    final detailContext = tester.element(find.text('Sentence Detail'));
    final extra = GoRouterState.of(detailContext).extra;
    expect(extra, isA<SentenceDetailArgs>());
    if (extra case final SentenceDetailArgs args) {
      final mediaEngine = container.read(mediaEngineProvider.notifier);
      final source = args.wordHighlightSource;
      expect(args.mediaSession, isNull);
      expect(
        args.startTimeMs,
        transcriptSentences.last.startTime.inMilliseconds,
      );
      expect(source.audioItemId, audioItem.id);
      expect(source.currentPosition, mediaEngine.currentPosition);
      expect(source.currentPosition, Duration.zero);
    }
    expect(backend.seekCalls, isEmpty);
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);

    Navigator.of(detailContext).pop();
    await tester.pumpAndSettle();
    expect(backend.seekCalls, isEmpty);
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);
    expect(container.read(mediaPlaybackProvider).position, Duration.zero);
  });

  testMediaWidgets('视频字幕长按菜单讲解非当前句，不 seek 或改变播放焦点', (tester) async {
    await tester.pumpWidget(
      createTestScreen(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester, requireVideoView: false);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MediaPlaybackScreen)),
    );
    await tester.longPress(
      find.byKey(const ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-1')),
    );
    await tester.pumpAndSettle();
    expect(backend.seekCalls, isEmpty);
    await tester.tap(find.byKey(const ValueKey('sentence-menu-explain')));
    await tester.pumpAndSettle();
    final detailContext = tester.element(find.text('Sentence Detail'));
    final extra = GoRouterState.of(detailContext).extra;
    expect(extra, isA<SentenceDetailArgs>());
    if (extra case final SentenceDetailArgs args) {
      expect(args.startTimeMs, transcriptSentences[1].startTime.inMilliseconds);
      expect(args.sentenceText, transcriptSentences[1].text);
      expect(args.audioItemId, item.id);
      expect(args.mediaSession, isNotNull);
    }
    expect(backend.seekCalls, isEmpty);
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);
    Navigator.of(detailContext).pop();
    await tester.pumpAndSettle();
    await releaseMediaPage(tester);
  });

  testMediaWidgets('讲解页面隐藏期间不跟随，返回后无动画定位最新当前句', (tester) async {
    final sentences = List<Sentence>.generate(
      24,
      (index) => Sentence(
        index: index,
        text: 'Sentence $index.',
        startTime: Duration(seconds: index * 3),
        endTime: Duration(seconds: index * 3 + 2),
      ),
    );
    await tester.pumpWidget(
      createTestScreen(
        MediaPlaybackScreen(audioItem: item),
        navigatorObservers: [rootRouteObserver],
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: sentences,
        ),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    const selectedIndex = 12;
    await controller.selectFullSentence(selectedIndex, autoPlay: false);
    await tester.pumpAndSettle();

    final scrollable = find.byType(ScrollablePositionedList);
    await tester.drag(scrollable, const Offset(0, -900));
    await tester.pumpAndSettle();

    final card = tester.widget<ParagraphSentenceListCard>(
      find.byType(ParagraphSentenceListCard),
    );
    card.onSentenceExplanationTap!(sentences[selectedIndex]);
    await tester.pumpAndSettle();
    expect(find.text('Sentence Detail'), findsOneWidget);

    // 模拟详情页覆盖期间当前播放句继续变化；底层字幕列表不应跟着滚动。
    const latestIndex = 8;
    await controller.selectFullSentence(latestIndex, autoPlay: false);

    Navigator.of(tester.element(find.text('Sentence Detail'))).pop();
    await tester.pumpAndSettle();

    final listRect = tester.getRect(scrollable);
    final selectedTile = find.byWidgetPredicate(
      (widget) =>
          widget is MaskedSentenceTile && widget.sentence.index == latestIndex,
    );
    expect(selectedTile, findsOneWidget);
    expect(
      tester.getRect(selectedTile).top,
      closeTo(listRect.top + listRect.height * 0.4, 3),
      reason: '讲解返回后应在列表重新显示前恢复当前句位置',
    );
    expect(
      tester.widget<Opacity>(find.byKey(kParagraphListInitialFocusKey)).opacity,
      1,
      reason: '从讲解页返回时列表保持可见并直接定位',
    );
  });

  /// 返回当前完整落在字幕列表视口内、可直接长按的句子索引。
  int? visibleSentenceIndex(WidgetTester tester, List<Sentence> sentences) {
    final listRect = tester.getRect(find.byType(ScrollablePositionedList));
    for (final sentence in sentences) {
      final hitArea = find.byKey(
        ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-${sentence.index}'),
      );
      if (hitArea.evaluate().isEmpty) continue;
      final rect = tester.getRect(hitArea);
      if (rect.top >= listRect.top && rect.bottom <= listRect.bottom) {
        return sentence.index;
      }
    }
    return null;
  }

  testMediaWidgets('字幕长按菜单关闭后不把列表拉回播放句，保留手动滚动位置', (tester) async {
    final sentences = List<Sentence>.generate(
      24,
      (index) => Sentence(
        index: index,
        text: 'Sentence $index.',
        startTime: Duration(seconds: index * 3),
        endTime: Duration(seconds: index * 3 + 2),
      ),
    );
    await tester.pumpWidget(
      createTestScreen(
        MediaPlaybackScreen(audioItem: item),
        navigatorObservers: [rootRouteObserver],
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: sentences,
        ),
      ),
    );
    await pumpMediaReady(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MediaPlaybackScreen)),
    );
    await container
        .read(mediaPlaybackProvider.notifier)
        .selectFullSentence(2, autoPlay: false);
    await tester.pumpAndSettle();

    // 用户把列表滚离播放句，然后长按一句打开菜单再关闭。
    final scrollable = find.byType(ScrollablePositionedList);
    await tester.drag(scrollable, const Offset(0, -1500));
    await tester.pumpAndSettle();
    final scrollState = tester.state<ScrollableState>(
      find.descendant(of: scrollable, matching: find.byType(Scrollable)).first,
    );
    final offsetBeforeMenu = scrollState.position.pixels;

    final targetIndex = visibleSentenceIndex(tester, sentences);
    if (targetIndex == null) fail('需要有可长按的可见句子');
    await tester.longPress(
      find.byKey(ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-$targetIndex')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('sentence-menu-copy')));
    // 只推进少量帧：手动滚动后的自动恢复跟随有 2 秒计时器，需排除它的干扰，
    // 只观察菜单关闭本身是否触发定位。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(
      scrollState.position.pixels,
      offsetBeforeMenu,
      reason: '弹出并关闭菜单不属于页面切换，不应把列表拉回播放句',
    );
  });

  testMediaWidgets('字幕长按菜单打开期间播放切句，关闭后列表定位到新当前句', (tester) async {
    final sentences = List<Sentence>.generate(
      24,
      (index) => Sentence(
        index: index,
        text: 'Sentence $index.',
        startTime: Duration(seconds: index * 3),
        endTime: Duration(seconds: index * 3 + 2),
      ),
    );
    await tester.pumpWidget(
      createTestScreen(
        MediaPlaybackScreen(audioItem: item),
        navigatorObservers: [rootRouteObserver],
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: sentences,
        ),
      ),
    );
    await pumpMediaReady(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(MediaPlaybackScreen)),
    );
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.selectFullSentence(2, autoPlay: false);
    await tester.pumpAndSettle();

    final scrollable = find.byType(ScrollablePositionedList);
    await tester.drag(scrollable, const Offset(0, -1500));
    await tester.pumpAndSettle();

    final targetIndex = visibleSentenceIndex(tester, sentences);
    if (targetIndex == null) fail('需要有可长按的可见句子');
    await tester.longPress(
      find.byKey(ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-$targetIndex')),
    );
    await tester.pumpAndSettle();

    // 菜单覆盖期间播放切到第 8 句，关闭菜单后列表应跟随到新句。
    const latestIndex = 8;
    await controller.selectFullSentence(latestIndex, autoPlay: false);
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('sentence-menu-copy')));
    await tester.pumpAndSettle();

    final listRect = tester.getRect(scrollable);
    final latestTile = find.byWidgetPredicate(
      (widget) =>
          widget is MaskedSentenceTile && widget.sentence.index == latestIndex,
    );
    expect(latestTile, findsOneWidget);
    expect(
      tester.getRect(latestTile).top,
      closeTo(listRect.top + listRect.height * 0.4, 3),
      reason: '菜单期间的播放句变化不能因为菜单关闭而丢失',
    );
  });

  testMediaWidgets('精听与列表模式往返保留手动滚动位置', (tester) async {
    final sentences = List<Sentence>.generate(
      24,
      (index) => Sentence(
        index: index,
        text: 'Sentence $index.',
        startTime: Duration(seconds: index * 3),
        endTime: Duration(seconds: index * 3 + 2),
      ),
    );
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: sentences,
        ),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    final scrollable = find.byType(ScrollablePositionedList);
    await tester.drag(scrollable, const Offset(0, -900));
    await tester.pumpAndSettle();

    final listRect = tester.getRect(scrollable);
    final trackedIndex = tester
        .widgetList<MaskedSentenceTile>(find.byType(MaskedSentenceTile))
        .map((tile) => tile.sentence.index)
        .firstWhere((index) => index > 0);
    final trackedSentence = find.byWidgetPredicate(
      (widget) =>
          widget is MaskedSentenceTile && widget.sentence.index == trackedIndex,
    );
    final trackedTop = tester.getRect(trackedSentence).top;
    expect(tester.getRect(trackedSentence).bottom, greaterThan(listRect.top));
    expect(trackedTop, lessThan(listRect.bottom));

    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: false),
    );
    await tester.pumpAndSettle();

    expect(
      tester.getRect(trackedSentence).top,
      closeTo(trackedTop, 2),
      reason: '播放焦点未变时，切换模式不应重置用户滚动位置',
    );
    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('精听期间当前句变化后切回列表直接定位最新句', (tester) async {
    final sentences = List<Sentence>.generate(
      24,
      (index) => Sentence(
        index: index,
        text: 'Sentence $index.',
        startTime: Duration(seconds: index * 3),
        endTime: Duration(seconds: index * 3 + 2),
      ),
    );
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: sentences,
        ),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await controller.selectFullSentence(12, autoPlay: false);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: false),
    );
    await tester.pumpAndSettle();

    final scrollable = find.byType(ScrollablePositionedList);
    final listRect = tester.getRect(scrollable);
    final selectedSentence = find.byWidgetPredicate(
      (widget) => widget is MaskedSentenceTile && widget.sentence.index == 12,
    );
    expect(selectedSentence, findsOneWidget);
    expect(
      tester.getRect(selectedSentence).top,
      closeTo(listRect.top + listRect.height * 0.4, 3),
      reason: '精听期间焦点变化时，列表应直接对齐最新当前句',
    );
    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('单句模式复用音频讲解视图并保留视频画面', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    // 单句讲解区可能包含持续刷新的异步内容，固定推进等待设置生效即可。
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.byType(FreePlayerSentencePager), findsOneWidget);
    expect(find.byType(SentenceExplanationView), findsOneWidget);
    expect(find.byType(PracticeProgressBar), findsNothing);
    expect(find.byType(PracticeSentenceInfoRow), findsOneWidget);
    expect(find.byType(DictionaryPanelHost), findsOneWidget);
    expect(find.byType(ParagraphSentenceListCard), findsNothing);
    expect(find.byKey(const ValueKey('fake-video-view')), findsOneWidget);
    expect(find.text('Sentence 1/2'), findsOneWidget);
    expect(find.text('0:01 - 0:03'), findsOneWidget);
    final swipeArea = find.byKey(kFullSingleSentenceSwipeAreaKey);
    final pagerRect = tester.getRect(swipeArea);
    final pagerRootRect = tester.getRect(find.byType(FreePlayerSentencePager));
    final infoRowRect = tester.getRect(find.byType(PracticeSentenceInfoRow));
    final pagerHostRect = tester.getRect(
      find.ancestor(of: swipeArea, matching: find.byType(Padding)).first,
    );
    expect(pagerRect.left, pagerHostRect.left + AppSpacing.m);
    expect(pagerRect.right, pagerHostRect.right - AppSpacing.m);
    expect(infoRowRect.left, pagerRootRect.left);
    expect(infoRowRect.right, pagerRootRect.right);
    expect(
      tester.getRect(find.byType(SentenceExplanationView).hitTestable()).left,
      pagerRect.left,
      reason: '随心听讲解内容应与已留白的滑动区左边缘对齐',
    );
    expect(
      tester.getRect(find.byType(SentenceExplanationView).hitTestable()).right,
      pagerRect.right,
      reason: '随心听讲解内容应与已留白的滑动区右边缘对齐',
    );
    final viewportWidth =
        tester.view.physicalSize.width / tester.view.devicePixelRatio;
    expect(pagerRect.left, greaterThan(0));
    expect(pagerRect.right, lessThan(viewportWidth));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    // 消耗测试环境中的启动保护定时器，避免卸载时留下 pending timer。
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('竖屏手机尺寸下单句模式讲解区应完整显示句子正文', (tester) async {
    final originalPhysicalSize = tester.view.physicalSize;
    final originalDevicePixelRatio = tester.view.devicePixelRatio;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(375, 667);
    addTearDown(() {
      tester.view.physicalSize = originalPhysicalSize;
      tester.view.devicePixelRatio = originalDevicePixelRatio;
    });

    final longSentences = <Sentence>[
      Sentence(
        index: 0,
        text: "And it's challenging too. Do you need any equipment?",
        startTime: const Duration(seconds: 1),
        endTime: const Duration(seconds: 3),
      ),
      Sentence(
        index: 1,
        text: 'Second sentence.',
        startTime: const Duration(seconds: 4),
        endTime: const Duration(seconds: 6),
      ),
    ];

    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: longSentences,
        ),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pump(const Duration(milliseconds: 500));

    final scrollView = find.descendant(
      of: find.byType(SentenceExplanationView),
      matching: find.byType(SingleChildScrollView),
    );
    expect(scrollView, findsOneWidget);
    final scrollable = find.descendant(
      of: scrollView,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(
      position.maxScrollExtent,
      0,
      reason:
          '视频可见时讲解区可用高度不应挤压到句子正文需要滚动才能看全，'
          '否则底部会被 SingleChildScrollView 裁掉一截',
    );

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('视频单句模式左滑切到下一句并保持暂停态', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pump(const Duration(milliseconds: 500));

    await tester.fling(
      find.byKey(kFullSingleSentenceSwipeAreaKey),
      const Offset(-500, 0),
      1000,
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(container.read(mediaPlaybackProvider).currentFullIndex, 1);
    expect(container.read(mediaPlaybackProvider).isPlaying, isFalse);
    expect(backend.seekCalls.last, const Duration(seconds: 4));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('播放中横滑切句等卡片停稳后再播放目标句', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await updatePlaybackSettings(
      tester,
      controller,
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pump(const Duration(milliseconds: 500));
    unawaited(controller.play());
    await tester.pump();
    expect(backend.playCalls, 1);

    final pager = find.byKey(kFullSingleSentenceSwipeAreaKey);
    final gesture = await tester.startGesture(tester.getCenter(pager));
    await gesture.moveBy(Offset(-tester.getSize(pager).width * 0.7, 0));
    await tester.pump(const Duration(milliseconds: 50));

    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);
    expect(backend.playCalls, 1);

    await gesture.up();
    await pumpUntil(
      tester,
      () => container.read(mediaPlaybackProvider).currentFullIndex == 1,
      reason: '分页停稳后应提交目标句',
    );
    await pumpUntil(
      tester,
      () => backend.playCalls == 2,
      reason: '目标句提交后应恢复播放',
    );

    expect(container.read(mediaPlaybackProvider).currentFullIndex, 1);
    expect(backend.playCalls, 2);
    expect(backend.seekCalls.last, const Duration(seconds: 4));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('播放中点击下一句等卡片动画结束后再播放目标句', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pump(const Duration(milliseconds: 500));
    unawaited(controller.play());
    await tester.pump();
    expect(backend.playCalls, 1);

    await tester.tap(find.widgetWithIcon(IconButton, Icons.skip_next_rounded));
    await tester.pump(const Duration(milliseconds: 100));
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 0);
    expect(backend.playCalls, 1);

    await pumpUntil(
      tester,
      () => container.read(mediaPlaybackProvider).currentFullIndex == 1,
      reason: '卡片动画结束后应提交目标句',
    );
    await pumpUntil(
      tester,
      () => backend.playCalls == 2,
      reason: '目标句提交后应恢复播放',
    );
    expect(container.read(mediaPlaybackProvider).currentFullIndex, 1);
    expect(backend.playCalls, 2);
    expect(backend.seekCalls.last, const Duration(seconds: 4));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('暂停时点击下一句完成切卡片但不自动播放', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pump(const Duration(milliseconds: 500));

    await tester.tap(find.widgetWithIcon(IconButton, Icons.skip_next_rounded));
    await pumpUntil(
      tester,
      () => container.read(mediaPlaybackProvider).currentFullIndex == 1,
      reason: '卡片动画结束后应提交目标句',
    );

    expect(container.read(mediaPlaybackProvider).currentFullIndex, 1);
    expect(container.read(mediaPlaybackProvider).isPlaying, isFalse);
    expect(backend.playCalls, 0);
    expect(backend.seekCalls.last, const Duration(seconds: 4));

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('第一句时上一句按钮禁用，下一句按钮启用', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final prevButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.skip_previous_rounded),
    );
    expect(prevButton.onPressed, isNull);

    final nextButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.skip_next_rounded),
    );
    expect(nextButton.onPressed, isNotNull);

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });

  testMediaWidgets('最后一句时下一句按钮禁用，上一句按钮启用', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    await container
        .read(mediaPlaybackProvider.notifier)
        .selectFullSentence(1, autoPlay: false);
    await tester.pumpAndSettle();

    final prevButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.skip_previous_rounded),
    );
    expect(prevButton.onPressed, isNotNull);

    final nextButton = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.skip_next_rounded),
    );
    expect(nextButton.onPressed, isNull);

    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 6));
  });
  for (final isAuthenticated in [true, false]) {
    testMediaWidgets('字幕列表中仅收藏句显示译文（已登录：$isAuthenticated）', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: [
            ...mediaOverrides(withTranscript: true),
            isAuthenticatedProvider.overrideWithValue(isAuthenticated),
            sentenceTranslationProvider.overrideWith(
              (ref, target) => Stream.value('译文:${target.sentenceIndex}'),
            ),
          ],
        ),
      );
      await pumpMediaReady(tester);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MediaPlaybackScreen)),
      );
      await container.read(mediaPlaybackProvider.notifier).toggleBookmark(1);
      await tester.pump();
      await tester.pump();

      expect(
        find.text('译文:1'),
        isAuthenticated ? findsOneWidget : findsNothing,
      );
      expect(find.text('译文:0'), findsNothing);

      // 隐藏字幕后译文仍占位（随原文遮蔽），列表不跳动
      if (isAuthenticated) {
        final position = tester.getRect(find.text('译文:1'));
        await tester.tap(find.byIcon(Icons.visibility));
        await tester.pump();
        await tester.pump();
        expect(tester.getRect(find.text('译文:1')), position);
        expect(find.text('译文:1').hitTestable(), findsNothing);
      }
    });
  }

  for (final withTranscript in [true, false]) {
    testMediaWidgets('底部状态行显示并持续更新本次学习时长（有字幕：$withTranscript）', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: mediaOverrides(withTranscript: withTranscript),
        ),
      );
      await pumpMediaReady(tester);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(MediaPlaybackScreen)),
      );
      final controller = container.read(mediaPlaybackProvider.notifier);
      final label = find.descendant(
        of: find.byKey(const ValueKey('media-info-bar')),
        matching: find.byKey(const ValueKey('media-info-study-elapsed')),
      );
      expect(label, findsOneWidget);
      final before = controller.elapsed;

      await tester.pump(const Duration(seconds: 3));

      expect(controller.elapsed, greaterThan(before));
      expect(
        find.descendant(
          of: label,
          matching: find.text(formatStudyElapsed(controller.elapsed)),
        ),
        findsOneWidget,
      );
      expect(formatStudyElapsed(controller.elapsed), isNot('00:00'));
    });
  }

  testMediaWidgets('底部收藏按钮在全文与收藏列表间双向切换', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);
    final l10n =
        AppLocalizations.of(tester.element(find.byType(MediaPlaybackScreen))) ??
        (throw StateError('播放器测试页缺少本地化配置'));
    final infoBar = find.byKey(const ValueKey('media-info-bar'));
    expect(
      find.byKey(const ValueKey('media-info-playlist-mode-icon')),
      findsNothing,
    );
    final sentenceModeIcon = find.byKey(
      const ValueKey('media-info-sentence-mode-icon'),
    );
    final labelListIcon = tester.widget<SvgPicture>(
      find.descendant(
        of: sentenceModeIcon,
        matching: find.byType(SvgPicture),
      ),
    );
    expect(
      (labelListIcon.bytesLoader as SvgAssetLoader).assetName,
      'assets/icon/text-long.svg',
    );
    expect(labelListIcon.width, 14);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.toggleBookmark(0);
    await tester.pump();

    final button = find.byKey(const ValueKey('media-playlist-mode-button'));
    expect(find.byIcon(Icons.bookmarks_outlined), findsOneWidget);
    expect(
      find.descendant(of: button, matching: find.text('1')),
      findsOneWidget,
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      container.read(mediaPlaybackProvider).playlistMode,
      PlaylistMode.bookmarks,
    );
    final selectedBookmarkIcon = find.descendant(
      of: button,
      matching: find.byIcon(Icons.bookmarks),
    );
    expect(selectedBookmarkIcon, findsOneWidget);
    expect(
      tester.widget<Icon>(selectedBookmarkIcon).color,
      AppTheme.bookmarkColor,
    );
    final bookmarkCountBadge = find.ancestor(
      of: selectedBookmarkIcon,
      matching: find.byType(Badge),
    );
    final badge = tester.widget<Badge>(bookmarkCountBadge);
    expect(badge.backgroundColor, AppTheme.bookmarkCountSelectedBadgeColor);
    expect(badge.textColor, AppTheme.bookmarkCountSelectedBadgeTextColor);
    expect(
      find.descendant(of: infoBar, matching: find.text(l10n.savedOnly)),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: infoBar,
        matching: find.byKey(const ValueKey('media-info-playlist-mode-icon')),
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<Icon>(
            find.byKey(const ValueKey('media-info-playlist-mode-icon')),
          )
          .icon,
      Icons.bookmarks,
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      container.read(mediaPlaybackProvider).playlistMode,
      PlaylistMode.full,
    );
    final fullModeBookmarkIcon = find.byIcon(Icons.bookmarks_outlined);
    expect(fullModeBookmarkIcon, findsOneWidget);
    final fullModeBookmarkBadge = find.ancestor(
      of: fullModeBookmarkIcon,
      matching: find.byType(Badge),
    );
    final fullModeBadge = tester.widget<Badge>(fullModeBookmarkBadge);
    expect(fullModeBadge.backgroundColor, AppTheme.bookmarkCountBadgeColor);
    expect(fullModeBadge.textColor, AppTheme.bookmarkCountBadgeTextColor);
    expect(
      find.byKey(const ValueKey('media-info-playlist-mode-icon')),
      findsNothing,
    );
  });

  testMediaWidgets('收藏列表播放中仍可点击正文、讲解按钮和书签热区', (tester) async {
    await tester.pumpWidget(
      createTestScreen(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.toggleBookmark(0);
    await controller.toggleBookmark(1);
    await controller.setPlaylistMode(PlaylistMode.bookmarks);
    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    unawaited(controller.play());
    await tester.pump(const Duration(milliseconds: 20));
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);

    // 模拟真实播放的高频 position stream。派生的收藏列表每次
    // 都是新 List 实例，但句子集合未变，不应重启自动滚动。
    for (var milliseconds = 1100; milliseconds <= 1400; milliseconds += 100) {
      backend.emitPosition(Duration(milliseconds: milliseconds));
      await tester.pump(const Duration(milliseconds: 80));
    }

    await tester.tap(
      find.byKey(const ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-1')),
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(container.read(mediaPlaybackProvider).currentBookmarkIndex, 1);

    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    await tester.tap(
      find.byKey(
        const ValueKey('$kMaskedSentenceExplanationHitAreaKeyPrefix-1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sentence Detail'), findsOneWidget);
    Navigator.of(tester.element(find.text('Sentence Detail'))).pop();
    await tester.pumpAndSettle();
    expect(find.byType(MediaPlaybackScreen), findsOneWidget);

    unawaited(controller.play());
    for (var frame = 0; frame < 10; frame += 1) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    for (var milliseconds = 4100; milliseconds <= 4400; milliseconds += 100) {
      backend.emitPosition(Duration(milliseconds: milliseconds));
      await tester.pump(const Duration(milliseconds: 80));
    }

    await tester.tap(
      find.byKey(const ValueKey('$kMaskedSentenceBookmarkHitAreaKeyPrefix-1')),
    );
    await tester.pump(const Duration(milliseconds: 20));
    expect(container.read(mediaPlaybackProvider).bookmarkedIndices, {0});

    await controller.pause();
    await tester.pump(const Duration(milliseconds: 220));
  });

  for (final fromMenu in [false, true]) {
    testMediaWidgets(fromMenu ? '长按菜单取消最后收藏后回全文并保留回退提示' : '收藏模式取消最后一条后回全文并提示', (
      tester,
    ) async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: mediaOverrides(withTranscript: true),
        ),
      );
      await pumpMediaReady(tester);

      final context = tester.element(find.byType(MediaPlaybackScreen));
      final container = ProviderScope.containerOf(context);
      final controller = container.read(mediaPlaybackProvider.notifier);
      await controller.toggleBookmark(1);
      await controller.setPlaylistMode(PlaylistMode.bookmarks);
      await tester.pumpAndSettle();

      if (fromMenu) {
        await tester.longPress(
          find.byKey(const ValueKey('$kMaskedSentenceBodyHitAreaKeyPrefix-1')),
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('sentence-menu-toggleBookmark')),
        );
      } else {
        final card = tester.widget<ParagraphSentenceListCard>(
          find.byType(ParagraphSentenceListCard),
        );
        card.onSentenceBookmarkToggle?.call(transcriptSentences[1]);
      }
      await tester.pumpAndSettle();

      final state = container.read(mediaPlaybackProvider);
      expect(state.playlistMode, PlaylistMode.full);
      expect(state.currentFullIndex, 1);
      expect(state.bookmarkedSentences, isEmpty);
      expect(
        find.text('No bookmarked sentences remain. Switched to Full Text.'),
        findsOneWidget,
      );
    });
  }

  testMediaWidgets('收藏精听连续取消倒数第二条和最后一条后仍保持精听', (tester) async {
    final fourSentences = [
      ...transcriptSentences,
      Sentence(
        index: 2,
        text: 'Third sentence.',
        startTime: const Duration(seconds: 7),
        endTime: const Duration(seconds: 9),
      ),
      Sentence(
        index: 3,
        text: 'Fourth sentence.',
        startTime: const Duration(seconds: 10),
        endTime: const Duration(seconds: 12),
      ),
    ];
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: fourSentences,
        ),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    for (var index = 0; index < fourSentences.length; index += 1) {
      await controller.toggleBookmark(index);
    }
    await controller.setPlaylistMode(PlaylistMode.bookmarks);
    await controller.selectBookmarkedSentence(2, autoPlay: false);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(kBookmarkSingleSentenceSwipeAreaKey), findsOneWidget);
    var view = tester.widget<FreePlayerSentencePager>(
      find.byType(FreePlayerSentencePager),
    );
    view.actions.onBookmarkToggle(2);
    await tester.pumpAndSettle();
    expect(container.read(mediaPlaybackProvider).currentBookmarkIndex, 3);

    view = tester.widget<FreePlayerSentencePager>(
      find.byType(FreePlayerSentencePager),
    );
    view.actions.onBookmarkToggle(3);
    await tester.pumpAndSettle();

    var state = container.read(mediaPlaybackProvider);
    expect(state.playlistMode, PlaylistMode.bookmarks);
    expect(state.bookmarkedIndices, {0, 1});
    expect(state.currentBookmarkIndex, 1);
    expect(state.settings.singleSentenceMode, isTrue);
    expect(find.byKey(kBookmarkSingleSentenceSwipeAreaKey), findsOneWidget);
    expect(find.byType(ParagraphSentenceListCard), findsNothing);

    final singleModeButton = find.byKey(
      const ValueKey('media-list-mode-toggle-button'),
    );
    await tester.tap(singleModeButton);
    await tester.pumpAndSettle();
    state = container.read(mediaPlaybackProvider);
    expect(state.settings.singleSentenceMode, isFalse);
    expect(find.byType(ParagraphSentenceListCard), findsOneWidget);

    final listModeButton = find.byKey(
      const ValueKey('media-list-mode-toggle-button'),
    );
    expect(tester.widget<IconButton>(listModeButton).iconSize, 22);
    expect(tester.getSize(listModeButton), const Size.square(48));
    await tester.tap(listModeButton);
    await tester.pumpAndSettle();
    expect(
      container.read(mediaPlaybackProvider).settings.singleSentenceMode,
      isTrue,
    );
    expect(find.byKey(kBookmarkSingleSentenceSwipeAreaKey), findsOneWidget);
  });

  testMediaWidgets('收藏精听讲解保留原文来源定位', (tester) async {
    final fullTranscript = [
      ...transcriptSentences,
      Sentence(
        index: 2,
        text: 'Third sentence.',
        startTime: const Duration(seconds: 7),
        endTime: const Duration(seconds: 9),
      ),
      Sentence(
        index: 3,
        text: 'Fourth sentence.',
        startTime: const Duration(seconds: 10),
        endTime: const Duration(seconds: 12),
      ),
    ];
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: fullTranscript,
        ),
      ),
    );
    await pumpMediaReady(tester);

    final context = tester.element(find.byType(MediaPlaybackScreen));
    final container = ProviderScope.containerOf(context);
    final controller = container.read(mediaPlaybackProvider.notifier);
    await controller.toggleBookmark(0);
    await controller.toggleBookmark(3);
    await controller.setPlaylistMode(PlaylistMode.bookmarks);
    await controller.selectBookmarkedSentence(3, autoPlay: false);
    await controller.updateSettings(
      container
          .read(mediaPlaybackProvider)
          .bookmarkSettings
          .copyWith(singleSentenceMode: true),
    );
    await tester.pumpAndSettle();

    final pager = tester.widget<FreePlayerSentencePager>(
      find.byType(FreePlayerSentencePager),
    );
    expect(pager.sentences.map((sentence) => sentence.index), [0, 3]);
    final explanation = tester.widget<SentenceExplanationView>(
      find.byType(SentenceExplanationView),
    );
    expect(explanation.audioItemId, item.id);
    expect(explanation.sentenceIndex, 3);
  });

  testMediaWidgets('320px 窄屏下五个底部控制按钮不溢出', (tester) async {
    final originalPhysicalSize = tester.view.physicalSize;
    final originalDevicePixelRatio = tester.view.devicePixelRatio;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 900);

    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(withTranscript: true),
      ),
    );
    await pumpMediaReady(tester);

    expect(
      find.byKey(const ValueKey('media-playlist-mode-button')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    // 先卸载小屏页面再恢复测试视口，避免恢复尺寸时旧树重布局
    // 产生迟到的 overflow，污染下一个 widget 用例。
    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.devicePixelRatio = originalDevicePixelRatio;
    tester.view.physicalSize = originalPhysicalSize;
    await tester.pump();
  });

  /// 在指定视口尺寸下运行用例；结束时先卸载页面再恢复视口，避免旧树按
  /// 恢复后的尺寸重布局产生迟到异常，污染下一个用例。
  Future<void> runWithViewSize(
    WidgetTester tester,
    Size size,
    Future<void> Function() body,
  ) async {
    final originalPhysicalSize = tester.view.physicalSize;
    final originalDevicePixelRatio = tester.view.devicePixelRatio;
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    await body();
    await releaseMediaPage(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    tester.view.devicePixelRatio = originalDevicePixelRatio;
    tester.view.physicalSize = originalPhysicalSize;
    await tester.pump();
  }

  const stackedLayoutKey = ValueKey('practice-media-split-stacked');
  const sideBySideLayoutKey = ValueKey('practice-media-split-side-by-side');

  testMediaWidgets('宽横屏视频独占左列，字幕与控制面板在右栏', (tester) async {
    await runWithViewSize(tester, const Size(360, 800), () async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: mediaOverrides(withTranscript: true),
        ),
      );
      await pumpMediaReady(tester);
      final narrowControlPanelHeight = tester
          .getSize(find.byKey(const ValueKey('media-control-panel')))
          .height;

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(sideBySideLayoutKey), findsOneWidget);
      final layoutRect = tester.getRect(find.byKey(sideBySideLayoutKey));
      final videoRect = tester.getRect(
        find.byKey(const ValueKey('media-video-canvas')),
      );
      final dividerRect = tester.getRect(
        find.byKey(const ValueKey('practice-media-split-divider')),
      );
      final transcriptRect = tester.getRect(
        find.byType(ParagraphSentenceListCard),
      );
      final controlPanelRect = tester.getRect(
        find.byKey(const ValueKey('media-control-panel')),
      );
      final infoBarRect = tester.getRect(
        find.byKey(const ValueKey('media-info-bar')),
      );
      expect(videoRect.right, lessThanOrEqualTo(dividerRect.left + 0.1));
      expect(transcriptRect.left, closeTo(dividerRect.right, 0.1));
      expect(controlPanelRect.left, closeTo(dividerRect.right, 0.1));
      expect(controlPanelRect.right, closeTo(layoutRect.right, 0.1));
      expect(controlPanelRect.bottom, closeTo(layoutRect.bottom, 0.1));
      expect(transcriptRect.bottom, closeTo(controlPanelRect.top, 0.1));
      // 右栏较窄时控制面板与手机单列一样紧凑。
      expect(controlPanelRect.height, closeTo(narrowControlPanelHeight, 0.5));
      expect(infoBarRect.center.dx, closeTo(controlPanelRect.center.dx, 0.1));
      // 视频不再与控制面板共享左列，画面按比例在左列垂直居中。
      expect(videoRect.center.dy, closeTo(layoutRect.center.dy, 0.5));
      expect(videoRect.width / videoRect.height, closeTo(16 / 9, 0.01));
    });
  });

  testMediaWidgets('布局方向按统一断点切换，隐藏视频轨时回到单列', (tester) async {
    await runWithViewSize(tester, const Size(1200, 1500), () async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: mediaOverrides(withTranscript: true),
        ),
      );
      await pumpMediaReady(tester);
      expect(find.byKey(stackedLayoutKey), findsOneWidget);

      tester.view.physicalSize = const Size(1200, 450);
      await tester.pump();
      expect(find.byKey(sideBySideLayoutKey), findsOneWidget);

      // 宽度不足 720 时即使是横向窗口也保持上下布局，保证右栏字幕可读。
      tester.view.physicalSize = const Size(700, 480);
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(find.byKey(stackedLayoutKey), findsOneWidget);

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pump();
      expect(find.byKey(sideBySideLayoutKey), findsOneWidget);

      final context = tester.element(find.byType(MediaPlaybackScreen));
      final controller = ProviderScope.containerOf(context)
          .read(mediaPlaybackProvider.notifier);
      await controller.setVisualTrackVisible(false);
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.byKey(sideBySideLayoutKey), findsNothing);
      expect(find.byKey(stackedLayoutKey), findsNothing);
      expect(
        find.byKey(const ValueKey('practice-media-split-divider')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('media-visual-collapsed-bar')),
        findsOneWidget,
      );
    });
  });

  // 回归：视频拉到最大时，字幕区与控制面板仍完整可见。
  testMediaWidgets('视频拉到最大时字幕区与控制面板不溢出', (tester) async {
    await runWithViewSize(tester, const Size(700, 700), () async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: mediaOverrides(
            withTranscript: true,
            mediaSplit: const PracticeMediaSplit(
              stackedVideoFraction: 0.95,
              sideBySideVideoFraction: 0.95,
            ),
          ),
        ),
      );
      await pumpMediaReady(tester);
      // 竖向视频的自然高度超过可用高度，视频高度只受学习区下限约束。
      backend.emitVideoAspectRatio(9 / 16);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(stackedLayoutKey), findsOneWidget);
      var videoRect = tester.getRect(
        find.byKey(const ValueKey('media-video-canvas')),
      );
      var transcriptRect = tester.getRect(
        find.byType(ParagraphSentenceListCard),
      );
      var controlPanelRect = tester.getRect(
        find.byKey(const ValueKey('media-control-panel')),
      );
      expect(videoRect.bottom, lessThanOrEqualTo(transcriptRect.top));
      expect(transcriptRect.height, greaterThan(0));
      expect(controlPanelRect.bottom, lessThanOrEqualTo(700));

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pump();
      backend.emitVideoAspectRatio(16 / 9);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byKey(sideBySideLayoutKey), findsOneWidget);
      videoRect = tester.getRect(
        find.byKey(const ValueKey('media-video-canvas')),
      );
      transcriptRect = tester.getRect(find.byType(ParagraphSentenceListCard));
      controlPanelRect = tester.getRect(
        find.byKey(const ValueKey('media-control-panel')),
      );
      expect(videoRect.right, lessThanOrEqualTo(transcriptRect.left));
      expect(
        controlPanelRect.width,
        greaterThanOrEqualTo(
          PracticeMediaSplitGeometry.sideBySideMinContentExtent,
        ),
      );
    });
  });

  testMediaWidgets('上下布局竖向视频按比例贴合，不铺满整行黑边', (tester) async {
    await runWithViewSize(tester, const Size(800, 1400), () async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: mediaOverrides(withTranscript: true),
        ),
      );
      await pumpMediaReady(tester);
      backend.emitVideoAspectRatio(9 / 16);
      await tester.pump();

      expect(find.byKey(stackedLayoutKey), findsOneWidget);
      final canvasRect = tester.getRect(
        find.byKey(const ValueKey('media-video-canvas')),
      );
      expect(canvasRect.width / canvasRect.height, closeTo(9 / 16, 0.01));
      expect(canvasRect.center.dx, closeTo(400, 0.5));
      expect(canvasRect.height, greaterThan(260));
    });
  });

  // 回归（troubleshooting 7.50）：加载占位必须画在最终布局的视频槽内。
  for (final (label, size, layoutKey) in const [
    ('宽屏', Size(1200, 800), sideBySideLayoutKey),
    ('窄屏', Size(390, 844), stackedLayoutKey),
  ]) {
    testMediaWidgets('$label加载中占位位于视频槽，内容区不可交互', (tester) async {
      await runWithViewSize(tester, size, () async {
        final transcriptCompleter = Completer<List<Sentence>>();
        await tester.pumpWidget(
          createTestApp(
            MediaPlaybackScreen(audioItem: item),
            overrides: mediaOverrides(
              withTranscript: true,
              transcriptFuture: transcriptCompleter.future,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 10));

        final canvas = find.byKey(const ValueKey('media-startup-canvas'));
        final controlPanel = find.byKey(const ValueKey('media-control-panel'));
        expect(find.byKey(layoutKey), findsOneWidget);
        expect(canvas, findsOneWidget);
        expect(
          find.byKey(const ValueKey('media-transcript-loading-indicator')),
          findsOneWidget,
        );
        if (layoutKey == sideBySideLayoutKey) {
          expect(
            tester.getRect(canvas).right,
            lessThanOrEqualTo(tester.getRect(controlPanel).left),
          );
        } else {
          expect(
            tester.getRect(canvas).bottom,
            lessThanOrEqualTo(tester.getRect(controlPanel).top),
          );
        }
        final ignoringAncestors = find.ancestor(
          of: controlPanel,
          matching: find.byWidgetPredicate(
            (widget) => widget is IgnorePointer && widget.ignoring,
          ),
        );
        expect(ignoringAncestors, findsWidgets);
        final loadingSurfaceState = tester.state(
          find.byType(MediaVisualSurface),
        );

        transcriptCompleter.complete(transcriptSentences);
        await pumpMediaReady(tester);
        expect(find.byKey(layoutKey), findsOneWidget);
        expect(canvas, findsNothing);
        // 回归：ready 去掉占位后视频画面原样保留，不重建纹理与遮罩。
        expect(
          tester.state(find.byType(MediaVisualSurface)),
          same(loadingSurfaceState),
        );
      });
    });
  }

  testMediaWidgets('跨断点保留字幕列表、视频画面与词典面板状态', (tester) async {
    await runWithViewSize(tester, const Size(390, 844), () async {
      await tester.pumpWidget(
        createTestApp(
          MediaPlaybackScreen(audioItem: item),
          overrides: mediaOverrides(withTranscript: true),
        ),
      );
      await pumpMediaReady(tester);
      expect(find.byKey(stackedLayoutKey), findsOneWidget);
      final listState = tester.state(find.byType(ParagraphSentenceListCard));
      final surfaceState = tester.state(find.byType(MediaVisualSurface));
      final panelHostState = tester.state(find.byType(DictionaryPanelHost));

      tester.view.physicalSize = const Size(1200, 800);
      await tester.pump();
      expect(find.byKey(sideBySideLayoutKey), findsOneWidget);
      // State 实例不变即说明滚动位置、遮罩与视频纹理、已打开的词典面板都被保留。
      expect(
        tester.state(find.byType(ParagraphSentenceListCard)),
        same(listState),
      );
      expect(tester.state(find.byType(MediaVisualSurface)), same(surfaceState));
      expect(
        tester.state(find.byType(DictionaryPanelHost)),
        same(panelHostState),
      );
      // 左右布局下词典面板只覆盖右栏，不遮挡视频。
      expect(
        find.ancestor(
          of: find.byType(MediaVisualSurface),
          matching: find.byType(DictionaryPanelHost),
        ),
        findsNothing,
      );

      tester.view.physicalSize = const Size(390, 844);
      await tester.pump();
      expect(find.byKey(stackedLayoutKey), findsOneWidget);
      expect(
        tester.state(find.byType(ParagraphSentenceListCard)),
        same(listState),
      );
      expect(
        tester.state(find.byType(DictionaryPanelHost)),
        same(panelHostState),
      );
    });
  });

  testMediaWidgets('macOS 未确认原生全屏时不进入窗口内伪全屏', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    await tester.tap(find.byKey(const ValueKey('media-visual-surface')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('media-subtitle-track-button')));
    await tester.pump();

    expect(backend.subtitleTrackDataCalls, [null, null]);

    await tester.tap(find.byKey(const ValueKey('media-fullscreen-button')));
    await tester.pumpAndSettle();

    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('No subtitles available'), findsOneWidget);
    expect(find.byIcon(Icons.fullscreen), findsOneWidget);
    expect(find.byKey(const ValueKey('fake-video-view')), findsOneWidget);
  });

  testMediaWidgets('生命周期切后台/回前台会断开并恢复视频轨', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    expect(backend.videoTrackCalls, [false, false, false, true]);
  });

  testMediaWidgets('播放进度变化时同步刷新已播和剩余时间', (tester) async {
    backend.setDuration(const Duration(minutes: 2));
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    expect(find.text('0:00'), findsOneWidget);
    expect(find.text('-2:00'), findsOneWidget);

    backend.emitPosition(const Duration(seconds: 10));
    await tester.pump(const Duration(milliseconds: 16));

    final elapsed = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-elapsed-label')),
    );
    final remaining = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-remaining-label')),
    );
    expect(elapsed.data, '0:10');
    expect(remaining.data, '-1:50');
  });

  testMediaWidgets('秒数字变化时单行时间标签和进度条宽度保持稳定', (tester) async {
    backend.setDuration(const Duration(hours: 2));
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    final progressBar = find.byKey(const ValueKey('media-progress-bar'));
    final initialProgressWidth = tester.getSize(progressBar).width;
    double? fixedElapsedLabelCenter;
    for (final (position, expectedElapsed, expectedRemaining) in [
      (const Duration(minutes: 9, seconds: 4), '9:04', '-1:50:56'),
      (const Duration(minutes: 10, seconds: 4), '10:04', '-1:49:56'),
      ...[4, 6, 7, 8, 9].map(
        (seconds) => (
          Duration(minutes: 59, seconds: seconds),
          '59:0$seconds',
          '-1:00:${(60 - seconds).toString().padLeft(2, '0')}',
        ),
      ),
    ]) {
      backend.emitPosition(position);
      await tester.pump(const Duration(milliseconds: 16));

      final elapsed = tester.widget<Text>(
        find.byKey(const ValueKey('media-progress-elapsed-label')),
      );
      final remaining = tester.widget<Text>(
        find.byKey(const ValueKey('media-progress-remaining-label')),
      );
      expect(elapsed.data, expectedElapsed);
      expect(remaining.data, expectedRemaining);
      final elapsedLabelRect = tester.getRect(
        find.byKey(const ValueKey('media-progress-elapsed-label')),
      );
      final expectedElapsedLabelCenter = fixedElapsedLabelCenter;
      if (expectedElapsedLabelCenter == null) {
        fixedElapsedLabelCenter = elapsedLabelRect.center.dx;
      } else {
        expect(
          elapsedLabelRect.center.dx,
          closeTo(expectedElapsedLabelCenter, 0.5),
        );
      }
      expect(elapsed.maxLines, 1);
      expect(elapsed.softWrap, isFalse);
      expect(remaining.maxLines, 1);
      expect(remaining.softWrap, isFalse);
      expect(tester.getSize(progressBar).width, initialProgressWidth);
      final progressRect = tester.getRect(progressBar);
      expect(
        tester
            .getRect(find.byKey(const ValueKey('media-progress-elapsed-slot')))
            .center
            .dy,
        closeTo(progressRect.center.dy, 0.5),
      );
      expect(
        tester
            .getRect(
              find.byKey(const ValueKey('media-progress-remaining-slot')),
            )
            .center
            .dy,
        closeTo(progressRect.center.dy, 0.5),
      );
      expect(
        tester
            .getSize(find.byKey(const ValueKey('media-progress-elapsed-slot')))
            .width,
        48,
      );
      expect(
        tester
            .getSize(
              find.byKey(const ValueKey('media-progress-remaining-slot')),
            )
            .width,
        48,
      );
    }
  });

  testMediaWidgets('恢复断点后进度条按正确比例显示', (tester) async {
    final semanticsHandle = tester.ensureSemantics();
    final playbackStateDao = _MockPlaybackStateDao();
    when(() => playbackStateDao.getByAudioId(item.id)).thenAnswer(
      (_) async => PlaybackState(
        audioItemId: item.id,
        positionMs: 26000,
        playlistMode: PlaylistMode.full.index,
        savedAt: DateTime(2026, 7, 27),
      ),
    );
    backend.setDuration(const Duration(seconds: 66));
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(playbackStateDao: playbackStateDao),
      ),
    );
    await pumpMediaReady(tester);
    await tester.pump(const Duration(milliseconds: 16));

    final elapsed = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-elapsed-label')),
    );
    final remaining = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-remaining-label')),
    );
    final progressSemantics = tester.getSemantics(
      find.byKey(const ValueKey('media-progress-bar')),
    );
    expect(elapsed.data, '0:26');
    expect(remaining.data, '-0:40');
    expect(progressSemantics.value, '39%');
    semanticsHandle.dispose();
  });

  testMediaWidgets('时间标签在固定列居中且进度条占据剩余宽度', (tester) async {
    backend.setDuration(const Duration(minutes: 2));
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    final barRect = tester.getRect(
      find.byKey(const ValueKey('media-progress-bar')),
    );
    final elapsedRect = tester.getRect(
      find.byKey(const ValueKey('media-progress-elapsed-label')),
    );
    final remainingRect = tester.getRect(
      find.byKey(const ValueKey('media-progress-remaining-label')),
    );
    final elapsedSlotRect = tester.getRect(
      find.byKey(const ValueKey('media-progress-elapsed-slot')),
    );
    final remainingSlotRect = tester.getRect(
      find.byKey(const ValueKey('media-progress-remaining-slot')),
    );
    final controlPanelRect = tester.getRect(
      find.byKey(const ValueKey('media-control-panel')),
    );

    expect(elapsedSlotRect.left, closeTo(controlPanelRect.left, 1));
    expect(remainingSlotRect.right, closeTo(controlPanelRect.right, 1));
    expect(elapsedSlotRect.width, 48);
    expect(remainingSlotRect.width, 48);
    expect(elapsedRect.center.dx, closeTo(elapsedSlotRect.center.dx, 0.5));
    expect(remainingRect.center.dx, closeTo(remainingSlotRect.center.dx, 0.5));
    expect(barRect.left, closeTo(controlPanelRect.left + 48, 1));
    expect(barRect.right, closeTo(controlPanelRect.right - 48, 1));
    expect(barRect.width, closeTo(controlPanelRect.width - 96, 1));
    expect(barRect.center.dx, closeTo(controlPanelRect.center.dx, 1));
  });

  testMediaWidgets('拖动进度圆点过程中实时刷新已播和剩余时间', (tester) async {
    backend.setDuration(const Duration(minutes: 2));
    final transcript = List<Sentence>.generate(
      24,
      (index) => Sentence(
        index: index,
        text: 'Sentence $index.',
        startTime: Duration(seconds: index * 5),
        endTime: Duration(seconds: index * 5 + 4),
      ),
    );
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: mediaOverrides(
          withTranscript: true,
          transcriptOverride: transcript,
        ),
      ),
    );
    await pumpMediaReady(tester);
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MediaPlaybackScreen)),
    );
    final controller = container.read(mediaPlaybackProvider.notifier);
    unawaited(controller.play());
    await tester.pump();

    final barRect = tester.getRect(
      find.byKey(const ValueKey('media-progress-bar')),
    );
    final firstSentence = find.byWidgetPredicate(
      (widget) => widget is MaskedSentenceTile && widget.sentence.index == 0,
    );
    final firstSentenceTop = tester.getRect(firstSentence).top;
    final gesture = await tester.startGesture(barRect.centerLeft);
    await tester.pump();
    // 播放仍在进行时，播放进度可能继续跨句；拖动期间列表不能跟随这些更新滚动。
    backend.emitPosition(const Duration(seconds: 20));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(
      tester.getRect(firstSentence).top,
      closeTo(firstSentenceTop, 1),
      reason: '拖动进度条期间暂停列表自动聚焦',
    );
    await gesture.moveTo(barRect.center);
    await tester.pump();

    final elapsed = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-elapsed-label')),
    );
    final remaining = tester.widget<Text>(
      find.byKey(const ValueKey('media-progress-remaining-label')),
    );
    expect(elapsed.data, '1:00');
    expect(remaining.data, '-1:00');
    expect(backend.seekCalls, isEmpty);

    await gesture.up();
    await tester.pump(const Duration(milliseconds: 16));

    expect(backend.seekCalls.last.inSeconds, closeTo(60, 1));
    expect(
      tester.widget<Opacity>(find.byKey(kParagraphListInitialFocusKey)).opacity,
      1,
      reason: '进度条 seek 后列表应保持可见',
    );
    await tester.pumpAndSettle();
    expect(
      container.read(mediaPlaybackProvider).sentenceFocusReason,
      SentenceFocusReason.navigation,
    );
    final listRect = tester.getRect(find.byType(ScrollablePositionedList));
    final selectedTile = find.byWidgetPredicate(
      (widget) => widget is MaskedSentenceTile && widget.sentence.index == 12,
    );
    expect(selectedTile, findsOneWidget);
    expect(
      tester.getRect(selectedTile).top,
      closeTo(listRect.top + listRect.height * 0.4, 3),
      reason: '进度条 seek 完成后当前句应落在 0.4 锚点',
    );
    await tester.pump(const Duration(milliseconds: 180));
  });

  testMediaWidgets('媒体循环设置与音频共用次数和间隔滑块', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    await tester.tap(find.byIcon(Icons.repeat));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(Switch));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(SegmentedButton<int>), findsNothing);
    expect(find.text('Repeat Count'), findsOneWidget);
    expect(find.text('Interval Duration'), findsOneWidget);
    expect(find.byType(Slider), findsNWidgets(2));

    final sliders = tester.widgetList<Slider>(find.byType(Slider)).toList();
    expect(sliders.first.min, 0);
    expect(sliders.first.max, 14);
    expect(sliders.first.divisions, 14);
    expect(sliders.last.min, 0);
    expect(sliders.last.max, 10);
    expect(sliders.last.divisions, 10);

    sliders.last.onChanged?.call(6);
    await tester.pump();
    final context = tester.element(find.byType(MediaPlaybackScreen));
    expect(
      ProviderScope.containerOf(context)
          .read(mediaPlaybackProvider)
          .settings
          .wholeInterval,
      const Duration(seconds: 6),
    );
  });

  testMediaWidgets('单句循环开启时循环按钮带 1，同时整篇循环也保留', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        MediaPlaybackScreen(audioItem: item),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    final container = ProviderScope.containerOf(
      tester.element(find.byType(MediaPlaybackScreen)),
    );
    final controller = container.read(mediaPlaybackProvider.notifier);
    await updatePlaybackSettings(
      tester,
      controller,
      container
          .read(mediaPlaybackProvider)
          .settings
          .copyWith(loopWhole: true, loopSentence: true),
    );
    await tester.pump();

    expect(
      find.widgetWithIcon(IconButton, Icons.repeat_one),
      findsOneWidget,
    );
  });

  testMediaWidgets('退出页面时异步释放媒体链路，不在 dispose 同步修改 provider', (tester) async {
    final showVideo = ValueNotifier<bool>(true);
    addTearDown(showVideo.dispose);
    await tester.pumpWidget(
      createTestApp(
        ValueListenableBuilder<bool>(
          valueListenable: showVideo,
          builder: (context, visible, child) {
            if (!visible) return const SizedBox.shrink();
            return MediaPlaybackScreen(audioItem: item);
          },
        ),
        overrides: dedupeOverrides([
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(router),
          mediaSplitOverride(),
        ]),
      ),
    );
    await pumpMediaReady(tester);

    showVideo.value = false;
    await tester.pump();

    expect(tester.takeException(), isNull);
    await tester.idle();
    await tester.pump();

    expect(tester.takeException(), isNull);
  });
}

class _MockPlaybackStateDao extends Mock implements PlaybackStateDao {}

class _FakePlaybackStatesCompanion extends Fake
    implements PlaybackStatesCompanion {}

class _TestFavoriteSentenceLifecycle extends Mock
    implements FavoriteSentenceLifecycle {
  _TestFavoriteSentenceLifecycle(this._bookmarkDao);

  final TestBookmarkDao _bookmarkDao;

  @override
  Future<void> save(String audioItemId, Sentence sentence) {
    return _bookmarkDao.addBookmark(
      BookmarksCompanion(
        audioItemId: Value(audioItemId),
        memorySubjectId: Value('test-$audioItemId-${sentence.index}'),
        sentenceText: Value(sentence.text),
        startTime: Value(sentence.startTime.inMilliseconds / 1000.0),
        endTime: Value(sentence.endTime.inMilliseconds / 1000.0),
        createdAt: Value(DateTime.now()),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> remove(String audioItemId, Sentence sentence) async {
    final located = await _bookmarkDao.getForSentence(audioItemId, sentence);
    await _bookmarkDao.softDeleteByIds(located.bookmarks.map((b) => b.id));
  }
}

class _BlockingOpenMediaPlayerBackend extends FakeMediaPlayerBackend {
  final openCompleter = Completer<void>();

  @override
  Future<void> open(
    String filePath, {
    Duration initialPosition = Duration.zero,
  }) async {
    await super.open(filePath, initialPosition: initialPosition);
    await openCompleter.future;
  }
}
