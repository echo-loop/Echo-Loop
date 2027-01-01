/// 迷你小窗的真实窗口测试。
///
/// 在真实 macOS / Windows 窗口上验证：进出小窗时播放状态不变，还原后窗口范围、
/// 置顶状态与进入前一致。
///
/// 运行：flutter test integration_test/mini_player_window_test.dart -d macos --flavor dev
library;

import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:echo_loop/database/app_database.dart' hide AudioItem;
import 'package:echo_loop/database/daos/playback_state_dao.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/mini_player/domain/mini_window_geometry.dart';
import 'package:echo_loop/features/mini_player/providers/mini_player_provider.dart';
import 'package:echo_loop/features/remote_config/remote_config.dart';
import 'package:echo_loop/features/user_region/user_region_bootstrapper.dart';
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/features/mini_player/providers/mini_player_settings_provider.dart';
import 'package:echo_loop/features/mini_player/widgets/mini_player_video.dart';
import 'package:echo_loop/main.dart';
import 'package:echo_loop/providers/audio_sentences_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/providers/media_playback/media_playback_provider.dart';
import 'package:echo_loop/router/app_router.dart';
import 'package:echo_loop/screens/media_playback_screen.dart';
import 'package:echo_loop/services/media_session_router.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../test/helpers/shared/fake_media_player_backend.dart';
import 'helpers/test_main_setup.dart';
import 'helpers/test_notifiers.dart';

class _MockPlaybackStateDao extends Mock implements PlaybackStateDao {}

class _FakePlaybackStatesCompanion extends Fake
    implements PlaybackStatesCompanion {}

void main() {
  setupIntegrationTestBinding();
  registerCommonSetUpAll();

  late Directory appDir;

  setUpAll(() async {
    registerFallbackValue(_FakePlaybackStatesCompanion());
    await windowManager.ensureInitialized();
    // 窗口被遮挡时 macOS 会停帧，测试期间始终置顶；非置顶状态的恢复由
    // mini_window_service_test 覆盖。
    await windowManager.setAlwaysOnTop(true);
    await windowManager.show();
    await windowManager.focus();
  });

  setUp(() async {
    appDir = await Directory.systemTemp.createTemp('echo-loop-mini-player-');
    appDataDirectoryOverride = appDir;
    await File('${appDir.path}/mini.mp4').writeAsBytes(const [0, 1, 2]);
  });

  tearDown(() async {
    appDataDirectoryOverride = null;
    if (await appDir.exists()) await appDir.delete(recursive: true);
  });

  testWidgets('进出小窗播放不中断，窗口恢复原样并记住小窗位置，可切换画面', (tester) async {
    final playbackStateDao = _MockPlaybackStateDao();
    when(() => playbackStateDao.getByAudioId(any()))
        .thenAnswer((_) async => null);
    when(() => playbackStateDao.saveState(any())).thenAnswer((_) async {});
    final backend = FakeMediaPlayerBackend();
    await tester.pumpWidget(
      createTestAppWithAudio(
        extraOverrides: [
          // 固定地区结果，启动门禁不等待真实网络请求。
          userRegionBootstrapProvider.overrideWith(
            (ref) async => const UserRegionBootstrapResult(
              isChinaUser: false,
              source: UserRegionDecisionSource.systemFallback,
              remoteConfig: RemoteConfig.defaults,
            ),
          ),
          mediaBackendFactoryProvider.overrideWithValue(() => backend),
          mediaSessionRouterProvider.overrideWithValue(
            MediaSessionRouter(defaultHandler: BaseAudioHandler()),
          ),
          playbackStateDaoProvider.overrideWithValue(playbackStateDao),
          audioSentencesProvider.overrideWith(
            (ref, audioItemId) async => createTestSentences(count: 12),
          ),
        ],
      ),
    );
    await safeSettle(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EchoLoopApp)),
    );
    final item = createTestAudioItem(
      id: 'mini-player-video',
      name: 'Mini Player Video',
      audioPath: 'mini.mp4',
    );
    final screen = find.byType(MediaPlaybackScreen, skipOffstage: false);
    // 冷启动重定向会覆盖过早的 push，有界重试。
    for (var attempt = 0; attempt < 5 && screen.evaluate().isEmpty; attempt++) {
      unawaited(
        container
            .read(appRouterProvider)
            .push(
              '/audio/${item.id}/${AppRoutes.mediaPlayerSegment}',
              extra: item,
            ),
      );
      await _settle(tester);
    }
    expect(screen, findsOneWidget);
    // 整篇播放的 Future 到播完才结束，不能等待。
    unawaited(container.read(mediaPlaybackProvider.notifier).play());
    await _settle(tester);
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);
    final screenState = tester.state(screen);
    final playCalls = backend.playCalls;
    final pauseCalls = backend.pauseCalls;
    final seekCalls = backend.seekCalls.length;

    final boundsBefore = await windowManager.getBounds();
    await _tapOpen(tester);
    await _waitForPhase(tester, container, MiniPlayerPhase.open);

    expect(tester.takeException(), isNull);
    expect(await windowManager.isAlwaysOnTop(), isTrue);
    expect(
      (await windowManager.getBounds()).size,
      MiniWindowLayout.compact.defaultSize,
    );
    // 移到屏幕中部，展开时不会因为贴近边缘而挪动字幕。
    await windowManager.setPosition(const Offset(300, 300));
    await _settle(tester);
    final compact = await windowManager.getBounds();

    // 打开设置时窗口向外扩展，小窗内容仍在屏幕原处。
    await _tapKey(tester, 'mini-player-settings');
    expect(await _contentOnScreen(tester), compact);
    await _tapSetting(tester, 'mini-player-toggle-video');
    expect(find.byType(MiniPlayerVideo), findsOneWidget);
    expect(
      (await _contentOnScreen(tester)).size,
      MiniWindowLayout.video.defaultSize,
    );

    // 画面和字幕都关闭后收成圆球。
    await _tapSetting(tester, 'mini-player-toggle-video');
    await _tapSetting(tester, 'mini-player-toggle-subtitle');
    await _closeSettings(tester);
    container.read(miniPlayerProvider.notifier).setActive(false);
    // 点击后控制条会保留几秒，等它收起。
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await _settle(tester);
    expect(
      (await windowManager.getBounds()).size,
      MiniWindowLayout.orb.defaultSize,
    );
    container.read(miniPlayerSettingsProvider.notifier).setShowsSubtitle(true);
    await _settle(tester);
    expect(
      (await windowManager.getBounds()).size,
      MiniWindowLayout.compact.defaultSize,
    );

    await _expectSticksToScreenEdges(tester, container);

    const moved = Rect.fromLTWH(200, 200, 420, 170);
    await windowManager.setBounds(moved);
    await _settle(tester);
    await _tapRestore(tester);
    await _waitForPhase(tester, container, MiniPlayerPhase.closed);

    expect(tester.takeException(), isNull);
    expect(await windowManager.getBounds(), boundsBefore);
    expect(await windowManager.isAlwaysOnTop(), isTrue);
    expect(tester.state(screen), same(screenState));
    expect(container.read(mediaPlaybackProvider).isPlaying, isTrue);
    expect(backend.playCalls, playCalls);
    expect(backend.pauseCalls, pauseCalls);
    expect(backend.seekCalls, hasLength(seekCalls));

    await _tapOpen(tester);
    await _waitForPhase(tester, container, MiniPlayerPhase.open);
    expect(await windowManager.getBounds(), moved);

    // 小窗期间离开播放页会自动还原。
    container.read(appRouterProvider).go(AppRoutes.study);
    await _waitForPhase(tester, container, MiniPlayerPhase.closed);
    expect(await windowManager.getBounds(), boundsBefore);
  });
}

/// 展开状态下把窗口放到屏幕边缘，收起后字幕和圆球仍贴边。
///
/// 用程序移动窗口代替鼠标拖动，两者走同一套停稳处理。结束时回到纯字幕布局。
Future<void> _expectSticksToScreenEdges(
  WidgetTester tester,
  ProviderContainer container,
) async {
  final display = await screenRetriever.getPrimaryDisplay();
  final screen = display.visiblePosition! & display.visibleSize!;
  final player = container.read(miniPlayerProvider.notifier);
  final settings = container.read(miniPlayerSettingsProvider.notifier);

  Future<Rect> dropAndCollapse(Offset Function(Size window) topLeft) async {
    player.setActive(true);
    await _settle(tester);
    final size = (await windowManager.getBounds()).size;
    await windowManager.setBounds(topLeft(size) & size);
    await _settle(tester);
    player.setActive(false);
    await _settle(tester);
    return windowManager.getBounds();
  }

  final bottom = await dropAndCollapse(
    (window) => Offset(screen.left + 300, screen.bottom - window.height),
  );
  expect(bottom.size, MiniWindowLayout.compact.defaultSize);
  expect(bottom.bottomLeft, Offset(screen.left + 300, screen.bottom));

  final top = await dropAndCollapse(
    (_) => Offset(screen.left + 300, screen.top),
  );
  expect(top.topLeft, Offset(screen.left + 300, screen.top));

  settings.setShowsSubtitle(false);
  await _settle(tester);
  final bottomRight = await dropAndCollapse(
    (window) => screen.bottomRight - Offset(window.width, window.height),
  );
  expect(bottomRight.size, MiniWindowLayout.orb.defaultSize);
  expect(bottomRight.bottomRight, screen.bottomRight);

  final topLeft = await dropAndCollapse((_) => screen.topLeft);
  expect(topLeft.topLeft, screen.topLeft);

  settings.setShowsSubtitle(true);
  await _settle(tester);
}

/// 播放中页面持续有动画，只做有界推进。
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 小窗内容（不含控制条和设置浮窗）在屏幕上的范围。
Future<Rect> _contentOnScreen(WidgetTester tester) async {
  final window = await windowManager.getBounds();
  final chrome = _container(tester).read(miniPlayerProvider).frame!.chrome;
  return chrome
      .deflateRect(
        tester.getRect(find.byKey(const ValueKey('mini-player-view'))),
      )
      .shift(window.topLeft);
}

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(EchoLoopApp)));

/// 点击设置浮窗中的开关。运行测试时切到其他应用会让浮窗自动收起，需要时重新打开。
Future<void> _tapSetting(WidgetTester tester, String key) async {
  if (find.byKey(ValueKey(key)).evaluate().isEmpty) {
    await _tapKey(tester, 'mini-player-settings');
  }
  await _tapKey(tester, key);
}

/// 收起设置浮窗；已自动收起时不操作。
Future<void> _closeSettings(WidgetTester tester) async {
  final panel = find.byKey(const ValueKey('mini-player-settings-panel'));
  if (panel.evaluate().isNotEmpty) {
    await _tapKey(tester, 'mini-player-settings');
  }
}

Future<void> _tapKey(WidgetTester tester, String key) async {
  // 纯字幕布局的按钮在操作小窗时才出现。
  _container(tester).read(miniPlayerProvider.notifier).setActive(true);
  await _settle(tester);
  await tester.tap(find.byKey(ValueKey(key)));
  await _settle(tester);
}

Future<void> _tapOpen(WidgetTester tester) async {
  await tester.tap(find.byKey(const ValueKey('mini-player-open-button')));
}

Future<void> _tapRestore(WidgetTester tester) async {
  _container(tester).read(miniPlayerProvider.notifier).setActive(true);
  await _settle(tester);
  await tester.tap(find.byKey(const ValueKey('mini-player-restore')));
}

Future<void> _waitForPhase(
  WidgetTester tester,
  ProviderContainer container,
  MiniPlayerPhase phase,
) async {
  for (var i = 0; i < 50; i++) {
    if (container.read(miniPlayerProvider).phase == phase) break;
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(container.read(miniPlayerProvider).phase, phase);
  await _settle(tester);
}
