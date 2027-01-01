import 'package:echo_loop/models/video_subtitle_mask.dart';
import 'package:echo_loop/widgets/common/media_visual_surface.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_app.dart';

void main() {
  const maskButton = ValueKey('media-subtitle-mask-button');
  const ccButton = ValueKey('media-subtitle-track-button');
  const fullscreenButton = ValueKey('media-fullscreen-button');
  const hideButton = ValueKey('media-hide-visual-button');

  Future<List<String>> pumpSurface(
    WidgetTester tester, {
    required MediaVisualControls controls,
    required bool isMaskEnabled,
    bool expanded = false,
    bool tapToShow = true,
  }) async {
    final calls = <String>[];
    await tester.pumpWidget(
      createTestApp(
        Scaffold(
          body: SizedBox(
            width: 400,
            height: 240,
            child: MediaVisualSurface(
              state: MediaVisualSurfaceState(
                visible: true,
                expanded: expanded,
                isPlaying: false,
                subtitleVisible: false,
                subtitleMask: VideoSubtitleMask(enabled: isMaskEnabled),
                videoAspectRatio: 16 / 9,
              ),
              actions: MediaVisualSurfaceActions(
                onShow: () => calls.add('show'),
                onHide: () => calls.add('hide'),
                onPlayPause: () => calls.add('play'),
                onSubtitleToggle: () => calls.add('cc'),
                onFullscreenToggle: () => calls.add('fullscreen'),
                onSubtitleMaskToggle: () => calls.add('mask'),
                onSubtitleMaskRectChanged: (_) {},
              ),
              buildVideoView: (_) => const SizedBox.expand(),
              fillAvailableHeight: true,
              controls: controls,
            ),
          ),
        ),
      ),
    );
    if (tapToShow) {
      // 点按画面显示悬浮控件。
      await tester.tap(find.byKey(const ValueKey('media-visual-surface')));
    }
    await tester.pump(const Duration(milliseconds: 200));
    return calls;
  }

  testWidgets('默认控件：遮罩、字幕、全屏、隐藏都可用', (tester) async {
    await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: true,
    );
    expect(find.byKey(maskButton), findsOneWidget);
    expect(find.byKey(ccButton), findsOneWidget);
    expect(find.byKey(fullscreenButton), findsOneWidget);
    expect(find.byKey(hideButton), findsOneWidget);
  });

  bool isControlInteractive(WidgetTester tester, Key key) {
    final ignorePointer = tester.widget<IgnorePointer>(
      find
          .ancestor(of: find.byKey(key), matching: find.byType(IgnorePointer))
          .first,
    );
    return !ignorePointer.ignoring;
  }

  testWidgets('全屏控件 3 秒无交互后隐藏，点击画面后重新显示', (tester) async {
    await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: true,
      expanded: true,
      tapToShow: false,
    );
    expect(
      isControlInteractive(
        tester,
        const ValueKey('media-visual-play-pause-button'),
      ),
      isTrue,
    );

    await tester.pump(const Duration(seconds: 3, milliseconds: 200));
    expect(
      isControlInteractive(
        tester,
        const ValueKey('media-visual-play-pause-button'),
      ),
      isFalse,
    );

    await tester.tap(find.byKey(const ValueKey('media-visual-surface')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      isControlInteractive(
        tester,
        const ValueKey('media-visual-play-pause-button'),
      ),
      isTrue,
    );
  });

  testWidgets('全屏控件隐藏后鼠标移动会重新显示', (tester) async {
    await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: true,
      expanded: true,
      tapToShow: false,
    );
    await tester.pump(const Duration(seconds: 3, milliseconds: 200));
    expect(
      isControlInteractive(
        tester,
        const ValueKey('media-visual-play-pause-button'),
      ),
      isFalse,
    );

    final position = tester.getCenter(
      find.byKey(const ValueKey('media-visual-surface')),
    );
    await tester.sendEventToBinding(
      PointerHoverEvent(position: position, kind: PointerDeviceKind.mouse),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(
      isControlInteractive(
        tester,
        const ValueKey('media-visual-play-pause-button'),
      ),
      isTrue,
    );
  });

  testWidgets('全屏按钮操作会从点击时重新计 3 秒', (tester) async {
    await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: true,
      expanded: true,
      tapToShow: false,
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.tap(
      find.byKey(const ValueKey('media-visual-play-pause-button')),
    );
    await tester.pump(const Duration(milliseconds: 200));

    await tester.pump(const Duration(seconds: 2, milliseconds: 500));
    expect(
      isControlInteractive(
        tester,
        const ValueKey('media-visual-play-pause-button'),
      ),
      isTrue,
    );
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      isControlInteractive(
        tester,
        const ValueKey('media-visual-play-pause-button'),
      ),
      isFalse,
    );
  });

  const surfaceKey = ValueKey('media-visual-surface');
  const playButton = ValueKey('media-visual-play-pause-button');

  testWidgets('触摸点按在显示与隐藏间切换，不触发播放', (tester) async {
    final calls = await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: false,
    );
    expect(isControlInteractive(tester, playButton), isTrue);

    // 避开中央播放按钮点按画面空白处。
    await tester.tapAt(
      tester.getTopLeft(find.byKey(surfaceKey)) + const Offset(20, 120),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(isControlInteractive(tester, playButton), isFalse);
    expect(calls, isEmpty);
  });

  testWidgets('鼠标移入显示、移出立即隐藏，单击画面切换播放', (tester) async {
    final calls = await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: false,
      tapToShow: false,
    );
    final rect = tester.getRect(find.byKey(surfaceKey));
    final blank = rect.topLeft + const Offset(20, 120);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: rect.bottomRight + const Offset(20, 20));
    addTearDown(mouse.removePointer);

    await mouse.moveTo(blank);
    await tester.pump(const Duration(milliseconds: 200));
    expect(isControlInteractive(tester, playButton), isTrue);

    await mouse.down(blank);
    await mouse.up();
    await tester.pump(const Duration(milliseconds: 200));
    expect(calls, ['play']);
    expect(isControlInteractive(tester, playButton), isTrue);

    await mouse.moveTo(rect.bottomRight + const Offset(20, 20));
    await tester.pump(const Duration(milliseconds: 200));
    expect(isControlInteractive(tester, playButton), isFalse);
  });

  testWidgets('鼠标停在控件上不自动隐藏，移开控件后重新计时', (tester) async {
    await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: false,
      tapToShow: false,
    );
    final rect = tester.getRect(find.byKey(surfaceKey));
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: rect.bottomRight + const Offset(20, 20));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(rect.topLeft + const Offset(20, 120));
    await tester.pump(const Duration(milliseconds: 200));

    await mouse.moveTo(rect.center);
    await tester.pump(const Duration(seconds: 5));
    expect(isControlInteractive(tester, playButton), isTrue);

    await mouse.moveTo(rect.topLeft + const Offset(20, 120));
    await tester.pump(const Duration(seconds: 3, milliseconds: 200));
    expect(isControlInteractive(tester, playButton), isFalse);
  });

  testWidgets('类型未知的指针点按不会被当作鼠标悬浮', (tester) async {
    final calls = await pumpSurface(
      tester,
      controls: const MediaVisualControls(),
      isMaskEnabled: false,
      tapToShow: false,
    );
    final blank =
        tester.getTopLeft(find.byKey(surfaceKey)) + const Offset(20, 120);

    // 部分 Android 设备上报 unknown 类型，并在按下前先发一个 hover 事件。
    await tester.sendEventToBinding(
      PointerHoverEvent(position: blank, kind: PointerDeviceKind.unknown),
    );
    await tester.tapAt(blank, kind: PointerDeviceKind.unknown);
    await tester.pump(const Duration(milliseconds: 200));

    expect(isControlInteractive(tester, playButton), isTrue);
    expect(calls, isEmpty);
  });

  const reviewControls = MediaVisualControls(
    showSubtitleTrackButton: false,
    showFullscreenButton: false,
  );

  testWidgets('复习模式：无字幕和全屏按钮，遮罩未开启时可开启', (tester) async {
    final calls = await pumpSurface(
      tester,
      controls: reviewControls,
      isMaskEnabled: false,
    );
    expect(find.byKey(ccButton), findsNothing);
    expect(find.byKey(fullscreenButton), findsNothing);
    expect(find.byKey(hideButton), findsOneWidget);

    await tester.tap(find.byKey(maskButton));
    expect(calls, ['mask']);
  });

  testWidgets('复习模式：遮罩已开启时仍可关闭', (tester) async {
    final calls = await pumpSurface(
      tester,
      controls: reviewControls,
      isMaskEnabled: true,
    );
    await tester.tap(find.byKey(maskButton));
    expect(calls, ['mask']);
  });
}
