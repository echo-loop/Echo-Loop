import 'dart:async';

import 'package:echo_loop/features/mini_player/domain/mini_player_settings.dart';
import 'package:echo_loop/features/mini_player/domain/mini_window_geometry.dart';
import 'package:echo_loop/features/mini_player/providers/mini_player_provider.dart';
import 'package:echo_loop/features/mini_player/providers/mini_player_settings_provider.dart';
import 'package:echo_loop/features/mini_player/services/mini_window_service.dart';
import 'package:echo_loop/features/mini_player/widgets/mini_player_subtitle.dart';
import 'package:echo_loop/features/mini_player/widgets/mini_player_button.dart';
import 'package:echo_loop/features/mini_player/widgets/mini_player_controls.dart';
import 'package:echo_loop/features/mini_player/widgets/mini_player_host.dart';
import 'package:echo_loop/features/mini_player/widgets/mini_player_orb.dart';
import 'package:echo_loop/features/mini_player/widgets/mini_player_video.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart';
import 'package:echo_loop/l10n/app_localizations.dart';
import 'package:echo_loop/models/playback_settings.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/media_playback_state.dart';
import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/providers/media_playback/media_playback_provider.dart';
import 'package:echo_loop/theme/app_theme.dart';
import 'package:echo_loop/widgets/player_hotkey_scope.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:window_manager/window_manager.dart' show ResizeEdge;

/// 不接触真实窗口，只按调用更新界面收到的摆放方式和测试视图尺寸。
class _FakeMiniWindowService implements MiniWindowService {
  _FakeMiniWindowService(this.view);

  final TestFlutterView view;
  Completer<void>? enterGate;
  bool failsToEnter = false;
  Rect? enteredWith;
  int exitCalls = 0;
  int dragCalls = 0;
  MiniWindowBoundsCallback? onBoundsChanged;
  late ValueChanged<MiniWindowFrame> _onFrameChanged;
  MiniWindowFrame? frame;

  MiniWindowLayout? get layout => frame?.layout;

  @override
  Future<void> enter({
    required MiniWindowLayout layout,
    required Size size,
    required Rect? savedBounds,
    required ValueChanged<MiniWindowFrame> onFrameChanged,
    required MiniWindowBoundsCallback onBoundsChanged,
  }) async {
    enteredWith = savedBounds;
    this.onBoundsChanged = onBoundsChanged;
    _onFrameChanged = onFrameChanged;
    await enterGate?.future;
    if (failsToEnter) throw StateError('enter failed');
    _show(layout, size, panel: null);
  }

  @override
  Future<void> update({
    required MiniWindowLayout layout,
    required Size size,
    required MiniPanel? panel,
    required bool isActive,
  }) async => _show(
    layout,
    size,
    panel: panel,
    chrome: miniChromeInsets(layout, isExpanded: isActive || panel != null),
  );

  void _show(
    MiniWindowLayout layout,
    Size size, {
    required MiniPanel? panel,
    EdgeInsets chrome = EdgeInsets.zero,
  }) {
    final next = MiniWindowFrame(
      layout: layout,
      contentSize: size,
      insets: panel == null
          ? EdgeInsets.zero
          : panelInsets(panel, isBelow: true),
      panel: panel,
      chrome: chrome,
      anchor: Alignment.topLeft,
      isSettled: true,
    );
    frame = next;
    view.physicalSize = next.windowSize;
    _onFrameChanged(next);
  }

  /// 模拟窗口动画开始：界面已知道目标尺寸，窗口尚未到位。
  void showTransition(MiniWindowLayout layout) => _onFrameChanged(
    MiniWindowFrame(
      layout: layout,
      contentSize: layout.defaultSize,
      insets: EdgeInsets.zero,
      anchor: Alignment.topLeft,
      isSettled: false,
    ),
  );

  @override
  Future<void> exit() async {
    exitCalls++;
    view.physicalSize = _mainWindowSize;
  }

  @override
  Future<void> startDragging() async => dragCalls++;

  @override
  Future<void> startResizing(ResizeEdge edge) async {}
}

const _mainWindowSize = Size(1100, 750);

class _FakeMediaPlayback extends MediaPlayback {
  _FakeMediaPlayback(this.initial);

  final MediaPlaybackState initial;
  final calls = <String>[];
  final updatedSettings = <PlaybackSettings>[];

  @override
  Future<void> updateSettings(PlaybackSettings next) async {
    updatedSettings.add(next);
    state = state.copyWith(settings: next);
  }

  @override
  MediaPlaybackState build() => initial;

  void emit(MediaPlaybackState next) => state = next;

  @override
  Future<void> play({bool resetWholeLoops = true}) async => calls.add('play');

  @override
  Future<void> pause() async => calls.add('pause');

  @override
  Future<void> previousSentence() async => calls.add('previous');

  @override
  Future<void> nextSentence() async => calls.add('next');

  @override
  Future<void> setVisualTrackVisible(bool visible) async {
    calls.add('video:$visible');
    state = state.copyWith(visualTrackVisible: visible);
  }

  @override
  Future<void> setVideoSubtitleVisible(bool visible) async {
    calls.add('videoSubtitle:$visible');
    state = state.copyWith(videoSubtitleVisible: visible);
  }
}

/// 记录自身是否被销毁重建的主界面替身。
class _MainPage extends StatefulWidget {
  const _MainPage({required this.onHotkey});

  final VoidCallback onHotkey;

  @override
  State<_MainPage> createState() => _MainPageState();
}

class _MainPageState extends State<_MainPage> {
  static int created = 0;

  @override
  void initState() {
    super.initState();
    created++;
  }

  @override
  Widget build(BuildContext context) => LearningHotkeyScope(
    onPlayPause: widget.onHotkey,
    child: const Scaffold(
      body: Column(
        children: [
          MiniPlayerButton(enabled: true, hasVideo: true),
          SizedBox(height: 400),
        ],
      ),
    ),
  );
}

void main() {
  final sentences = [
    for (var i = 0; i < 3; i++)
      Sentence(
        index: i,
        text: 'Sentence number $i.',
        startTime: Duration(seconds: i),
        endTime: Duration(seconds: i + 1),
      ),
  ];
  final playing = MediaPlaybackState(
    audioItem: AudioItem(
      id: 'item',
      name: 'My Podcast',
      audioPath: 'a.mp3',
      addedDate: DateTime(2027),
    ),
    sentences: sentences,
    currentFullIndex: 0,
    isPlaying: true,
  );

  late _FakeMiniWindowService service;
  late _FakeMediaPlayback playback;
  late int mainHotkeys;

  Future<ProviderContainer> pumpApp(
    WidgetTester tester,
    MediaPlaybackState state,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    service = _FakeMiniWindowService(tester.view);
    playback = _FakeMediaPlayback(state);
    mainHotkeys = 0;
    _MainPageState.created = 0;
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = _mainWindowSize;
    final container = ProviderContainer(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        miniWindowServiceProvider.overrideWithValue(service),
        mediaPlaybackProvider.overrideWith(() => playback),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: AppTheme.light(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => MiniPlayerHost(child: child!),
          home: _MainPage(onHotkey: () => mainHotkeys++),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  const openButton = ValueKey('mini-player-open-button');
  const miniView = ValueKey('mini-player-view');
  const settingsButton = ValueKey('mini-player-settings');
  const settingsPanel = ValueKey('mini-player-settings-panel');
  const subtitleToggle = ValueKey('mini-player-toggle-subtitle');
  const videoToggle = ValueKey('mini-player-toggle-video');

  /// 打开小窗；[hover] 时鼠标停在小窗上，顶部栏和控制条随之出现。
  Future<void> openMini(WidgetTester tester, {bool hover = true}) async {
    await tester.tap(find.byKey(openButton));
    await tester.pumpAndSettle();
    if (!hover) return;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(120, 30));
    await tester.pumpAndSettle();
  }

  const desktop = TargetPlatformVariant({
    TargetPlatform.macOS,
    TargetPlatform.windows,
  });

  testWidgets('打开与还原期间主页面不重建、不按小窗尺寸布局，快捷键归属正确', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester);

    expect(tester.takeException(), isNull);
    expect(find.byKey(miniView), findsOneWidget);
    expect(find.byType(_MainPage), findsNothing);
    expect(
      tester.getSize(find.byType(_MainPage, skipOffstage: false)),
      const Size(1100, 750),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(playback.calls, ['pause']);
    expect(mainHotkeys, 0);

    await tester.tap(find.byKey(const ValueKey('mini-player-restore')));
    await tester.pumpAndSettle();

    expect(find.byKey(miniView), findsNothing);
    expect(service.exitCalls, 1);
    expect(_MainPageState.created, 1);
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(mainHotkeys, 1);
    // 开关小窗本身不触发任何播放操作。
    expect(playback.calls, ['pause']);
  }, variant: desktop);

  testWidgets('小窗跟随当前句，并控制同一个播放器', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester);

    expect(find.text('Sentence number 0.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mini-player-previous')));
    await tester.tap(find.byKey(const ValueKey('mini-player-next')));
    await tester.tap(find.byKey(const ValueKey('mini-player-play-pause')));
    // 第一句时上一句不可用。
    expect(playback.calls, ['next', 'pause']);

    playback.emit(playing.copyWith(currentFullIndex: 1, isPlaying: false));
    await tester.pump();
    expect(find.text('Sentence number 1.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('mini-player-play-pause')));
    expect(playback.calls.last, 'play');
  }, variant: desktop);

  double controlsOpacity(WidgetTester tester) => tester
      .widget<AnimatedOpacity>(
        find.byKey(const ValueKey('mini-player-controls')),
      )
      .opacity;

  testWidgets('平时隐藏控制按钮，鼠标移入或触摸后显示', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester, hover: false);
    expect(controlsOpacity(tester), 0);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 30));
    await tester.pump();
    expect(controlsOpacity(tester), 1);
    await mouse.moveTo(const Offset(-10, -10));
    await tester.pump();
    // 稍等再收起，擦过边缘时不闪动。
    expect(controlsOpacity(tester), 1);
    await tester.pump(const Duration(seconds: 2));
    expect(controlsOpacity(tester), 0);

    await tester.tapAt(const Offset(100, 30));
    await tester.pump();
    expect(controlsOpacity(tester), 1);
    await tester.pump(const Duration(seconds: 4));
    expect(controlsOpacity(tester), 0);
    await mouse.removePointer();
  }, variant: desktop);

  /// [target] 受祖先 Opacity 叠加后的不透明度。
  double effectiveOpacity(WidgetTester tester, Finder target) => tester
      .widgetList<Opacity>(
        find.ancestor(of: target, matching: find.byType(Opacity)),
      )
      .fold(1, (opacity, widget) => opacity * widget.opacity);

  double backgroundAlpha(WidgetTester tester) =>
      tester.widget<Material>(find.byKey(miniView)).color!.a;

  testWidgets('设置以浮窗显示在小窗外，改动立即反映在小窗上并保留', (tester) async {
    final container = await pumpApp(tester, playing);
    await openMini(tester);
    final contentBefore = tester.getRect(find.byKey(miniView));

    Color? settingsBackground() => tester
        .widget<IconButton>(find.byKey(settingsButton))
        .style!
        .backgroundColor
        ?.resolve({});
    expect(settingsBackground()?.a ?? 0, 0);

    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    // 浮窗打开时设置按钮处于激活状态。
    expect(settingsBackground()!.a, greaterThan(0));
    expect(tester.getRect(find.byKey(miniView)), contentBefore);
    expect(
      tester.getRect(find.byKey(settingsPanel)).overlaps(contentBefore),
      isFalse,
    );
    expect(find.text('Sentence number 0.'), findsOneWidget);
    // 音频没有画面，不提供画面开关。
    expect(find.byKey(videoToggle), findsNothing);

    await tester.drag(
      find.byKey(const ValueKey('mini-player-opacity')),
      const Offset(-500, 0),
    );
    await tester.pumpAndSettle();
    expect(backgroundAlpha(tester), closeTo(0.2, 0.005));
    // 只有背景变透明，字幕和按钮保持清晰。
    expect(effectiveOpacity(tester, find.text('Sentence number 0.')), 1);
    expect(
      effectiveOpacity(
        tester,
        find.byKey(const ValueKey('mini-player-play-pause')),
      ),
      1,
    );
    expect(service.dragCalls, 0);
    // 设置浮窗自身不受透明度影响。
    expect(effectiveOpacity(tester, find.byKey(settingsPanel)), 1);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(settingsPanel), findsNothing);
    expect(settingsBackground()?.a ?? 0, 0);
    // 操作过滑块后，快捷键仍然可用。
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    expect(playback.calls, ['pause']);

    final miniPlayer = container.read(miniPlayerProvider.notifier);
    await miniPlayer.close();
    await tester.pumpAndSettle();
    container.invalidate(miniPlayerSettingsProvider);
    await miniPlayer.open(hasVideo: false);
    await tester.pumpAndSettle();
    expect(backgroundAlpha(tester), closeTo(0.2, 0.005));
  }, variant: desktop);

  testWidgets('字幕和画面都关闭时收成圆球，悬停展开为控制条', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester, hover: false);
    // 触摸一下让控制按钮出现。
    await tester.tapAt(const Offset(120, 30));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(subtitleToggle));
    await tester.pumpAndSettle();
    // 设置打开时保持控制条。
    expect(service.layout, MiniWindowLayout.controls);
    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(service.layout, MiniWindowLayout.orb);
    expect(find.byType(MiniPlayerOrb), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(22, 22));
    await tester.pumpAndSettle();
    expect(service.layout, MiniWindowLayout.controls);
    await tester.tap(find.byKey(const ValueKey('mini-player-next')));
    expect(playback.calls, ['next']);

    // 鼠标移出后稍等一会再收成圆球，期间移回来仍可操作。
    await mouse.moveTo(const Offset(-10, -10));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(service.layout, MiniWindowLayout.controls);
    await mouse.moveTo(const Offset(22, 22));
    await tester.pump(const Duration(seconds: 4));
    expect(service.layout, MiniWindowLayout.controls);

    await mouse.moveTo(const Offset(-10, -10));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(service.layout, MiniWindowLayout.orb);

    // 鼠标在外面时关闭浮窗，同样稍等再收起。
    await mouse.moveTo(const Offset(22, 22));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    await mouse.moveTo(const Offset(-10, -10));
    await tester.pump(const Duration(seconds: 4));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 1500));
    expect(service.layout, MiniWindowLayout.controls);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(service.layout, MiniWindowLayout.orb);
    expect(tester.takeException(), isNull);
    await mouse.removePointer();
  }, variant: desktop);

  testWidgets('切换途中主界面随窗口缩小淡出，小窗淡入', (tester) async {
    final container = await pumpApp(tester, playing);
    service.enterGate = Completer<void>();
    final opening = container
        .read(miniPlayerProvider.notifier)
        .open(hasVideo: false);
    await tester.pump();
    // 窗口开始变化前画面仍是主界面；空画面会让 macOS 调整窗口时卡住。
    expect(find.byType(_MainPage), findsOneWidget);
    expect(tester.getSize(find.byType(_MainPage)), _mainWindowSize);

    service.showTransition(MiniWindowLayout.compact);
    tester.view.physicalSize = const Size(670, 425);
    await tester.pump();
    expect(tester.takeException(), isNull);
    // 主界面整体缩放，不按途中尺寸重新布局。
    expect(tester.getSize(find.byType(_MainPage)), _mainWindowSize);
    expect(tester.getRect(find.byType(_MainPage)).width, closeTo(670, 0.1));
    expect(find.byKey(miniView), findsOneWidget);

    service.enterGate!.complete();
    await opening;
    await tester.pumpAndSettle();
    expect(find.byType(_MainPage), findsNothing);
    expect(_MainPageState.created, 1);
  }, variant: desktop);

  testWidgets('小窗拉宽后，设置浮窗仍与控制条对齐', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester);
    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    for (final width in [240.0, 430.0]) {
      tester.view.physicalSize = Size(width, 254);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.byKey(settingsPanel)).left,
        tester.getRect(find.byType(MiniPlayerControls)).left,
      );
    }
  }, variant: desktop);

  testWidgets('控制条五个按钮等间距', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester);
    final centers = [
      for (final name in ['settings', 'previous', 'play-pause', 'next', 'loop'])
        tester.getCenter(find.byKey(ValueKey('mini-player-$name'))).dx,
    ];
    final gaps = {
      for (var i = 1; i < centers.length; i++) centers[i] - centers[i - 1],
    };
    expect(gaps, hasLength(1));
  }, variant: desktop);

  testWidgets('视频可切换画面，还原后恢复主页面的画面与字幕状态', (tester) async {
    final container = await pumpApp(
      tester,
      playing.copyWith(
        audioItem: AudioItem(
          id: 'video',
          name: 'My Video',
          audioPath: 'a.mp4',
          addedDate: DateTime(2027),
        ),
        visualTrackVisible: false,
        videoSubtitleVisible: true,
      ),
    );
    await openMini(tester);
    expect(service.layout, MiniWindowLayout.compact);

    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(videoToggle));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(service.layout, MiniWindowLayout.video);
    expect(find.byType(MiniPlayerVideo), findsOneWidget);
    // 画面作为字幕的背景随设置变透明，底色不重复叠加。
    expect(
      effectiveOpacity(tester, find.byType(MiniPlayerVideo)),
      MiniPlayerSettings.defaultOpacity,
    );
    expect(backgroundAlpha(tester), 0);
    expect(playback.calls, ['video:true', 'videoSubtitle:false']);
    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    expect(find.text('Sentence number 0.'), findsOneWidget);

    playback.calls.clear();
    await container.read(miniPlayerProvider.notifier).close();
    await tester.pumpAndSettle();
    expect(playback.calls, ['video:false', 'videoSubtitle:true']);

    // 同一设置下播放音频时仍用紧凑布局。
    await container.read(miniPlayerProvider.notifier).open(hasVideo: false);
    expect(service.layout, MiniWindowLayout.compact);
    await container.read(miniPlayerProvider.notifier).close();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 4));
  }, variant: desktop);

  testWidgets('无字幕材料显示名称，切句按钮变为快退快进', (tester) async {
    await pumpApp(tester, playing.copyWith(sentences: const []));
    await openMini(tester);
    expect(find.text('My Podcast'), findsOneWidget);
    expect(find.byIcon(Icons.replay_10_rounded), findsOneWidget);
  }, variant: desktop);

  testWidgets('最小尺寸下超长字幕可滚动且不溢出', (tester) async {
    await pumpApp(
      tester,
      playing.copyWith(
        sentences: [sentences.first.copyWith(text: 'very long words ' * 60)],
      ),
    );
    await openMini(tester, hover: false);
    tester.view.physicalSize = const Size(240, 48);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  }, variant: desktop);

  testWidgets('字幕字号随小窗尺寸缩放', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester, hover: false);
    Future<double> fontSizeAt(Size size) async {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      return tester
          .widget<Text>(find.text('Sentence number 0.'))
          .style!
          .fontSize!;
    }

    final initial = await fontSizeAt(const Size(240, 64));
    final large = await fontSizeAt(const Size(480, 128));
    expect(large, initial * 2);
    // 只拉宽不加高时字号不变，避免字幕被挤出窗口。
    expect(await fontSizeAt(const Size(900, 64)), initial);
    expect(await fontSizeAt(const Size(2400, 1000)), 48);
  }, variant: desktop);

  testWidgets('默认深色样式，样式与字幕颜色立即生效并保留', (tester) async {
    final container = await pumpApp(tester, playing);
    await openMini(tester);
    Color background() => tester.widget<Material>(find.byKey(miniView)).color!;
    Color textColor() =>
        tester.widget<Text>(find.text('Sentence number 0.')).style!.color!;
    Brightness brightness() =>
        ThemeData.estimateBrightnessForColor(background().withValues(alpha: 1));

    // 应用主题为浅色，小窗仍默认深色半透明。
    expect(brightness(), Brightness.dark);
    expect(background().a, closeTo(MiniPlayerSettings.defaultOpacity, 0.005));

    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mini-player-color-yellow')));
    await tester.pumpAndSettle();
    expect(textColor(), MiniSubtitleColor.yellow.resolve(Brightness.dark));

    await tester.tap(find.byKey(const ValueKey('mini-player-style-light')));
    await tester.pumpAndSettle();
    expect(brightness(), Brightness.light);
    expect(textColor(), MiniSubtitleColor.yellow.resolve(Brightness.light));
    expect(tester.takeException(), isNull);

    container.invalidate(miniPlayerSettingsProvider);
    final saved = container.read(miniPlayerSettingsProvider);
    expect(saved.style, MiniPlayerStyle.light);
    expect(saved.subtitleColor, MiniSubtitleColor.yellow);
  }, variant: desktop);

  testWidgets('字幕字号可手动设置或恢复自适应，仅在显示字幕时提供', (tester) async {
    final container = await pumpApp(tester, playing);
    await openMini(tester);
    const slider = ValueKey('mini-player-font-size');
    const auto = ValueKey('mini-player-font-size-auto');
    double fontSize() =>
        tester.widget<Text>(find.text('Sentence number 0.')).style!.fontSize!;
    double? setting() =>
        container.read(miniPlayerSettingsProvider).subtitleFontSize;

    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    expect(setting(), isNull);
    final autoSize = fontSize();

    await tester.drag(find.byKey(slider), const Offset(500, 0));
    await tester.pumpAndSettle();
    expect(setting(), MiniPlayerSettings.maximumSubtitleFontSize);
    // 手动字号不随内容缩小，放不下时滚动。
    expect(fontSize(), MiniPlayerSettings.maximumSubtitleFontSize);
    expect(tester.takeException(), isNull);
    container.invalidate(miniPlayerSettingsProvider);
    expect(setting(), MiniPlayerSettings.maximumSubtitleFontSize);

    await tester.tap(find.byKey(auto));
    await tester.pumpAndSettle();
    expect(setting(), isNull);
    expect(fontSize(), autoSize);
    container.invalidate(miniPlayerSettingsProvider);
    expect(setting(), isNull);

    // 关闭自适应时沿用当前字号。
    await tester.tap(find.byKey(auto));
    await tester.pumpAndSettle();
    expect(setting(), autoSize);

    await tester.tap(find.byKey(subtitleToggle));
    await tester.pumpAndSettle();
    expect(find.byKey(slider), findsNothing);
  }, variant: desktop);

  test('画面上的字幕字号增长更慢且有上限，纯字幕布局按尺寸等比放大', () {
    double video(Size size) =>
        MiniPlayerSubtitle.fontSizeFor(size, layout: MiniWindowLayout.video);
    expect(video(const Size(240, 135)), 14);
    expect(video(const Size(354, 227)), closeTo(17, 0.5));
    expect(video(const Size(1920, 1080)), 28);
    expect(
      MiniPlayerSubtitle.fontSizeFor(
        const Size(480, 128),
        layout: MiniWindowLayout.compact,
      ),
      32,
    );
  });

  testWidgets('顶部栏显示句子进度，拖动图标可移动窗口', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester, hover: false);
    final total = playing.playableSentences.length;
    expect(find.text('1 / $total'), findsOneWidget);
    playback.emit(playing.copyWith(currentFullIndex: 1));
    await tester.pump();
    expect(find.text('2 / $total'), findsOneWidget);

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(100, 30));
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const ValueKey('mini-player-drag-handle')),
      const Offset(30, 0),
      kind: PointerDeviceKind.mouse,
    );
    expect(service.dragCalls, 1);
    await mouse.removePointer();
  }, variant: desktop);

  testWidgets('循环按钮打开与主页面共享的循环设置，与小窗设置互斥', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester);
    const loopButton = ValueKey('mini-player-loop');
    const loopPanel = ValueKey('mini-player-loop-panel');

    await tester.tap(find.byKey(settingsButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(loopButton));
    await tester.pumpAndSettle();
    expect(find.byKey(settingsPanel), findsNothing);
    expect(find.byKey(loopPanel), findsOneWidget);

    // 小窗用自己的样式，不复用主页面的浮层组件。
    expect(find.byType(Switch), findsNothing);
    await tester.tap(
      find.byKey(const ValueKey('mini-player-toggle-loop-whole')),
    );
    await tester.pumpAndSettle();
    expect(playback.updatedSettings.single.loopWhole, isTrue);
    await tester.drag(
      find.byKey(const ValueKey('mini-player-loop-whole-count')),
      const Offset(500, 0),
    );
    await tester.pumpAndSettle();
    expect(playback.updatedSettings.last.wholeLoopCount, 0);
    expect(find.text('∞'), findsOneWidget);
    await tester.tap(
      find.byKey(const ValueKey('mini-player-toggle-loop-sentence')),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // 两组都展开时仍在预留高度内，不需要滚动。
    expect(
      tester.getSize(find.byKey(loopPanel)).height,
      lessThanOrEqualTo(MiniPanel.loop.size.height),
    );
    final scrollable = tester.state<ScrollableState>(
      find
          .descendant(
            of: find.byKey(loopPanel),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(scrollable.position.maxScrollExtent, 0);

    await tester.tap(find.byKey(loopButton));
    await tester.pumpAndSettle();
    expect(find.byKey(loopPanel), findsNothing);
    // 浮窗关闭后按钮不再高亮，即使循环仍开启。
    expect(
      tester
          .widget<IconButton>(find.byKey(loopButton))
          .style!
          .backgroundColor
          ?.resolve({}),
      isNull,
    );
  }, variant: desktop);

  testWidgets('纯字幕布局平时只有字幕，移入后向上下扩展，字幕尺寸不变', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester, hover: false);
    final subtitle = find.text('Sentence number 0.');
    expect(service.frame!.chrome, EdgeInsets.zero);
    expect(tester.view.physicalSize, MiniWindowLayout.compact.defaultSize);
    final before = tester.getRect(subtitle);
    // 收起时看不见的按钮不能挡住字幕或响应点击。
    expect(
      find.byKey(const ValueKey('mini-player-restore')).hitTestable(),
      findsNothing,
    );

    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(120, 30));
    await tester.pumpAndSettle();
    expect(service.frame!.chrome, const EdgeInsets.only(top: 28, bottom: 40));
    // 假窗口固定左上角，内容随扩展下移 28；尺寸与相对位置不变。
    expect(tester.getRect(subtitle), before.shift(const Offset(0, 28)));

    await mouse.moveTo(const Offset(-10, -10));
    await tester.pump(const Duration(seconds: 2));
    // 收起时不淡出，否则顶部栏和控制条会叠在字幕上。
    await tester.pump();
    for (final key in ['mini-player-header', 'mini-player-controls']) {
      final fade = tester.widget<FadeTransition>(
        find
            .descendant(
              of: find.byKey(ValueKey(key)),
              matching: find.byType(FadeTransition),
            )
            .first,
      );
      expect(fade.opacity.value, 0, reason: key);
    }
    await tester.pumpAndSettle();
    expect(service.frame!.chrome, EdgeInsets.zero);
    expect(tester.getRect(subtitle), before);
    await mouse.removePointer();
  }, variant: desktop);

  testWidgets('循环按钮用图标区分单句循环，用蓝色表示整篇循环', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester);
    for (final (whole, sentence) in [
      (false, false),
      (true, false),
      (false, true),
      (true, true),
    ]) {
      playback.emit(
        playing.copyWith(
          settings: playing.settings.copyWith(
            loopWhole: whole,
            loopSentence: sentence,
          ),
        ),
      );
      await tester.pump();
      final button = find.byKey(const ValueKey('mini-player-loop'));
      final icon = tester.widget<Icon>(
        find.descendant(of: button, matching: find.byType(Icon)),
      );
      final reason = 'whole=$whole sentence=$sentence';
      expect(
        icon.icon,
        sentence ? Icons.repeat_one_rounded : Icons.repeat_rounded,
        reason: reason,
      );
      expect(
        icon.color,
        whole ? Theme.of(tester.element(button)).colorScheme.primary : null,
        reason: reason,
      );
    }
  }, variant: desktop);

  testWidgets('拖动空白处移动窗口', (tester) async {
    await pumpApp(tester, playing);
    await openMini(tester);
    await tester.drag(
      find.text('Sentence number 0.'),
      const Offset(60, 40),
      kind: PointerDeviceKind.mouse,
    );
    expect(service.dragCalls, 1);
  }, variant: desktop);

  testWidgets('记住小窗位置，下次打开时使用', (tester) async {
    final container = await pumpApp(tester, playing);
    final miniPlayer = container.read(miniPlayerProvider.notifier);
    await miniPlayer.open(hasVideo: false);
    expect(service.enteredWith, isNull);
    service.onBoundsChanged!(
      MiniWindowLayout.compact,
      const Rect.fromLTWH(-20, 30.5, 400, 160),
      const Size(400, 160),
    );
    await miniPlayer.close();
    await miniPlayer.open(hasVideo: false);
    expect(service.enteredWith, const Rect.fromLTWH(-20, 30.5, 400, 160));
    expect(service.frame!.contentSize, const Size(400, 160));
    await miniPlayer.close();
    await tester.pumpAndSettle();
  }, variant: desktop);

  testWidgets('打开途中要求关闭时，打开完成后立即还原', (tester) async {
    final container = await pumpApp(tester, playing);
    service.enterGate = Completer<void>();
    final miniPlayer = container.read(miniPlayerProvider.notifier);
    final opening = miniPlayer.open(hasVideo: false);
    await miniPlayer.close();
    expect(service.exitCalls, 0);
    service.enterGate!.complete();
    await opening;
    expect(service.exitCalls, 1);
    expect(container.read(miniPlayerProvider).phase, MiniPlayerPhase.closed);
    await tester.pumpAndSettle();
  }, variant: desktop);

  testWidgets('切换失败时留在主页面并提示', (tester) async {
    await pumpApp(tester, playing);
    service.failsToEnter = true;
    await tester.tap(find.byKey(openButton));
    // toast 在后续帧插入 Overlay 并播放入场动画。
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byKey(miniView), findsNothing);
    expect(find.textContaining('mini player'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }, variant: desktop);

  testWidgets(
    '移动端与 Linux 没有入口，也无法打开',
    (tester) async {
      final container = await pumpApp(tester, playing);
      expect(find.byKey(openButton), findsNothing);
      expect(
        await container.read(miniPlayerProvider.notifier).open(hasVideo: false),
        isFalse,
      );
      expect(service.onBoundsChanged, isNull);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
      TargetPlatform.linux,
    }),
  );
}
