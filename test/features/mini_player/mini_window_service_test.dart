import 'package:echo_loop/features/mini_player/domain/mini_window_geometry.dart';
import 'package:echo_loop/features/mini_player/services/mini_window_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 模拟原生窗口：按 window_manager 的协议维护窗口状态。
class _FakeNativeWindow {
  _FakeNativeWindow(this.messenger, {this.screenScale = 1}) {
    messenger
      ..setMockMethodCallHandler(_window, _handleWindow)
      ..setMockMethodCallHandler(_screens, _handleScreens)
      ..setMockMethodCallHandler(_native, (call) async {
        if (call.method == 'isMouseButtonDown') return isMouseButtonDown;
        if (call.method == 'startWindowDrag') {
          nativeDragCalls++;
          return null;
        }
        final args = call.arguments as Map;
        switch (call.method) {
          case 'setMiniWindowMode':
            isMiniWindowMode = args['enabled'] as bool;
          case 'setCloaked':
            isCloaked = args['cloaked'] as bool;
          case 'setWindowRegion':
            region = args.isEmpty
                ? null
                : Rect.fromLTRB(
                    (args['left'] as int).toDouble(),
                    (args['top'] as int).toDouble(),
                    (args['right'] as int).toDouble(),
                    (args['bottom'] as int).toDouble(),
                  );
        }
        return null;
      });
  }

  static const _window = MethodChannel('window_manager');
  static const _screens = MethodChannel(
    'dev.leanflutter.plugins/screen_retriever',
  );
  static const _native = MethodChannel('top.echo-loop/window');

  final TestDefaultBinaryMessenger messenger;
  final double screenScale;

  /// 系统坐标下的窗口范围。
  Rect bounds = const Rect.fromLTWH(100, 80, 1100, 750);
  final boundsHistory = <Rect>[];
  Size minimumSize = const Size(400, 600);
  bool isAlwaysOnTop = false;
  bool isMaximized = false;
  bool isFullScreen = false;
  bool isMaximizable = true;
  bool isMiniWindowMode = false;
  Size maximumSize = const Size(100000, 100000);
  bool isFrameless = false;
  String titleBarStyle = 'normal';
  bool failsOnAlwaysOnTop = false;
  bool isMouseButtonDown = false;
  int nativeDragCalls = 0;
  bool isCloaked = false;

  /// 可见区域（相对窗口左上角）；null 表示整个窗口。
  Rect? region;

  /// 屏幕上实际可见的范围。
  Rect get visibleBounds => region?.shift(bounds.topLeft) ?? bounds;

  Map<String, Object> get state => {
    'bounds': bounds,
    'minimumSize': minimumSize,
    'isAlwaysOnTop': isAlwaysOnTop,
    'isMaximized': isMaximized,
    'isFullScreen': isFullScreen,
    'isMaximizable': isMaximizable,
    'isMiniWindowMode': isMiniWindowMode,
    'maximumSize': maximumSize,
    'isFrameless': isFrameless,
    'titleBarStyle': titleBarStyle,
    'isCloaked': isCloaked,
    'region': ?region,
  };

  Future<void> emit(String event) => messenger.handlePlatformMessage(
    'window_manager',
    const StandardMethodCodec().encodeMethodCall(
      MethodCall('onEvent', {'eventName': event}),
    ),
    (_) {},
  );

  Future<Object?> _handleWindow(MethodCall call) async {
    final args = call.arguments is Map ? call.arguments as Map : const {};
    switch (call.method) {
      case 'getBounds':
        final ratio = _ratio(args);
        return {
          'x': bounds.left / ratio,
          'y': bounds.top / ratio,
          'width': bounds.width / ratio,
          'height': bounds.height / ratio,
        };
      case 'setBounds':
        // 与 Windows 原生实现一致：换算后向零截断。
        final ratio = _ratio(args);
        double native(String key) =>
            ((args[key] as double) * ratio).truncateToDouble();
        bounds = Rect.fromLTWH(
          native('x'),
          native('y'),
          native('width'),
          native('height'),
        );
        boundsHistory.add(bounds);
      case 'setMinimumSize':
        minimumSize = Size(args['width'] as double, args['height'] as double);
      case 'setMaximumSize':
        maximumSize = Size(args['width'] as double, args['height'] as double);
      case 'setAsFrameless':
        isFrameless = true;
      case 'isAlwaysOnTop':
        return isAlwaysOnTop;
      case 'setAlwaysOnTop':
        final value = args['isAlwaysOnTop'] as bool;
        if (value && failsOnAlwaysOnTop) {
          throw PlatformException(code: 'failed');
        }
        isAlwaysOnTop = value;
      case 'isMaximized':
        return isMaximized;
      case 'maximize':
        isMaximized = true;
      case 'unmaximize':
        isMaximized = false;
      case 'setMaximizable':
        isMaximizable = args['isMaximizable'] as bool;
      case 'isFullScreen':
        return isFullScreen;
      case 'setFullScreen':
        isFullScreen = args['isFullScreen'] as bool;
        if (!isFullScreen) emit('leave-full-screen');
      case 'setTitleBarStyle':
        titleBarStyle = args['titleBarStyle'] as String;
        isFrameless = false;
    }
    return true;
  }

  double _ratio(Map<dynamic, dynamic> args) =>
      defaultTargetPlatform == TargetPlatform.macOS
      ? 1
      : args['devicePixelRatio'] as double;

  Future<Object?> _handleScreens(MethodCall call) async => {
    'displays': [
      {
        'id': 'main',
        'size': {'width': 1920.0, 'height': 1080.0},
        'visiblePosition': {'dx': 0.0, 'dy': 0.0},
        'visibleSize': {'width': 1920.0, 'height': 1040.0},
        'scaleFactor': screenScale,
      },
    ],
  };

  void dispose() {
    for (final channel in [_window, _screens, _native]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  }
}

/// 测试里没有渲染循环，不等待出帧。
WindowManagerMiniWindowService createService({
  Duration transitionDuration = Duration.zero,
}) => WindowManagerMiniWindowService(
  transitionDuration: transitionDuration,
  waitForRender: () async {},
);

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late _FakeNativeWindow window;

  void useWindow(TargetPlatform platform, {double scale = 1}) {
    debugDefaultTargetPlatformOverride = platform;
    window = _FakeNativeWindow(
      binding.defaultBinaryMessenger,
      screenScale: scale,
    );
  }

  tearDown(() {
    window.dispose();
    debugDefaultTargetPlatformOverride = null;
  });

  test('macOS 进入后置顶并缩小，还原后窗口状态与进入前一致', () async {
    useWindow(TargetPlatform.macOS);
    final before = window.state;
    final service = createService();

    await service.enter(
      layout: MiniWindowLayout.compact,
      size: MiniWindowLayout.compact.defaultSize,
      onFrameChanged: (_) {},
      savedBounds: null,
      onBoundsChanged: (_, _, _) {},
    );
    expect(window.isAlwaysOnTop, isTrue);
    expect(window.titleBarStyle, 'hidden');
    expect(window.isMiniWindowMode, isTrue);
    expect(window.bounds, const Rect.fromLTWH(1656, 952, 240, 64));
    expect(window.minimumSize, const Size(240, 48));

    await service.exit();
    expect(window.state, before);
  });

  test('macOS 从系统全屏进入，还原后回到全屏', () async {
    useWindow(TargetPlatform.macOS);
    window.isFullScreen = true;
    final service = createService();

    await service.enter(
      layout: MiniWindowLayout.compact,
      size: MiniWindowLayout.compact.defaultSize,
      onFrameChanged: (_) {},
      savedBounds: null,
      onBoundsChanged: (_, _, _) {},
    );
    expect(window.isFullScreen, isFalse);

    await service.exit();
    expect(window.isFullScreen, isTrue);
  });

  test('两个平台进入小窗时都通知原生层，还原后撤销', () async {
    for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
      useWindow(platform);
      final service = createService();
      await service.enter(
        layout: MiniWindowLayout.compact,
        size: MiniWindowLayout.compact.defaultSize,
        onFrameChanged: (_) {},
        savedBounds: null,
        onBoundsChanged: (_, _, _) {},
      );
      expect(window.isMiniWindowMode, isTrue, reason: platform.name);
      await service.exit();
      expect(window.isMiniWindowMode, isFalse, reason: platform.name);
    }
  });

  test('Windows 高缩放比下从最大化进入，还原后尺寸无误差并重新最大化', () async {
    // 测试视图的 devicePixelRatio 为 3。
    useWindow(TargetPlatform.windows, scale: 3);
    window
      ..isMaximized = true
      ..bounds = const Rect.fromLTWH(-101, 83, 1301, 1801);
    final before = window.state;
    final service = createService();

    await service.enter(
      layout: MiniWindowLayout.compact,
      size: MiniWindowLayout.compact.defaultSize,
      onFrameChanged: (_) {},
      savedBounds: null,
      onBoundsChanged: (_, _, _) {},
    );
    expect(window.isMaximized, isFalse);
    // 窗口比可见内容大一圈透明画布。
    expect(window.visibleBounds.size, const Size(720, 192));
    expect(window.isCloaked, isFalse);

    await service.exit();
    expect(window.state, before);
  });

  test('还原时回报最终位置，下次进入使用该位置', () async {
    useWindow(TargetPlatform.macOS);
    final service = createService();
    final reported = <Rect>[];

    await service.enter(
      layout: MiniWindowLayout.compact,
      size: MiniWindowLayout.compact.defaultSize,
      onFrameChanged: (_) {},
      savedBounds: null,
      onBoundsChanged: (_, bounds, _) => reported.add(bounds),
    );
    window.bounds = const Rect.fromLTWH(20, 30, 240, 64);
    await service.exit();
    expect(reported, [const Rect.fromLTWH(20, 30, 240, 64)]);

    await service.enter(
      layout: MiniWindowLayout.compact,
      size: MiniWindowLayout.compact.defaultSize,
      onFrameChanged: (_) {},
      savedBounds: reported.single,
      onBoundsChanged: (_, _, _) {},
    );
    expect(window.bounds, reported.single);
    await service.exit();
  });

  test('进出小窗时窗口逐步缩放，不一步跳到目标尺寸', () async {
    useWindow(TargetPlatform.macOS);
    final service = WindowManagerMiniWindowService(
      transitionDuration: const Duration(milliseconds: 200),
    );
    const mainBounds = Rect.fromLTWH(100, 80, 1100, 750);

    window.boundsHistory.clear();
    await service.enter(
      layout: MiniWindowLayout.compact,
      size: MiniWindowLayout.compact.defaultSize,
      onFrameChanged: (_) {},
      savedBounds: null,
      onBoundsChanged: (_, _, _) {},
    );
    final shrinking = [for (final rect in window.boundsHistory) rect.width];
    expect(shrinking.length, greaterThan(5));
    expect(shrinking, shrinking.toList()..sort((a, b) => b.compareTo(a)));

    window.boundsHistory.clear();
    await service.exit();
    final growing = [for (final rect in window.boundsHistory) rect.width];
    expect(growing.length, greaterThan(5));
    expect(growing, growing.toList()..sort());
    expect(window.bounds, mainBounds);
  });

  test('进入中途失败时恢复主窗口并抛出异常', () async {
    useWindow(TargetPlatform.macOS);
    final before = window.state;
    window.failsOnAlwaysOnTop = true;

    await expectLater(
      createService().enter(
        layout: MiniWindowLayout.compact,
        size: MiniWindowLayout.compact.defaultSize,
        onFrameChanged: (_) {},
        savedBounds: null,
        onBoundsChanged: (_, _, _) {},
      ),
      throwsA(isA<PlatformException>()),
    );
    expect(window.state, before);
  });

  test('启动时窗口仍是小窗则恢复为主窗口；窗口正常时不改动', () async {
    useWindow(TargetPlatform.macOS);
    final normal = window.state;
    await WindowManagerMiniWindowService().ensureMainWindow();
    expect(window.state, normal);

    await createService().enter(
      layout: MiniWindowLayout.orb,
      size: MiniWindowLayout.orb.defaultSize,
      onFrameChanged: (_) {},
      savedBounds: null,
      onBoundsChanged: (_, _, _) {},
    );
    // 新实例没有进入小窗前的记录，等同于重新启动后的状态。
    await WindowManagerMiniWindowService().ensureMainWindow();
    expect(window.bounds.size, const Size(1100, 750));
    expect({...window.state}..remove('bounds'), {...normal}..remove('bounds'));
  });

  test('Windows 打开浮窗、展开按钮只改可见区域，不改变窗口大小', () async {
    useWindow(TargetPlatform.windows, scale: 3);
    final service = createService();
    const content = Rect.fromLTWH(600, 600, 720, 192);
    await service.enter(
      layout: MiniWindowLayout.compact,
      size: MiniWindowLayout.compact.defaultSize,
      savedBounds: content,
      onFrameChanged: (_) {},
      onBoundsChanged: (_, _, _) {},
    );
    final canvas = window.bounds;
    expect(window.visibleBounds, content);

    for (final (panel, isActive) in [
      (null, true),
      (MiniPanel.settings, true),
      (MiniPanel.loop, true),
      (null, false),
    ]) {
      window.boundsHistory.clear();
      await service.update(
        layout: MiniWindowLayout.compact,
        size: MiniWindowLayout.compact.defaultSize,
        panel: panel,
        isActive: isActive,
      );
      expect(window.boundsHistory, everyElement(canvas));
    }
    expect(window.visibleBounds, content);
    await service.exit();
    expect(window.region, isNull);
  });

  group('小窗内调整', () {
    final frames = <MiniWindowFrame>[];
    final reported = <(MiniWindowLayout, Rect, Size)>[];

    Future<WindowManagerMiniWindowService> enter(
      MiniWindowLayout layout,
      Rect savedBounds,
    ) async {
      frames.clear();
      reported.clear();
      final service = createService();
      await service.enter(
        layout: layout,
        size: savedBounds.size,
        savedBounds: savedBounds,
        onFrameChanged: frames.add,
        onBoundsChanged: (layout, bounds, size) =>
            reported.add((layout, bounds, size)),
      );
      return service;
    }

    Future<void> update(
      WindowManagerMiniWindowService service,
      MiniWindowLayout layout, {
      MiniPanel? panel,
      bool isActive = false,
    }) => service.update(
      layout: layout,
      size: layout.defaultSize,
      panel: panel,
      isActive: isActive,
    );

    test('打开设置只向外扩展窗口，内容在屏幕上不动，回报位置不含设置', () async {
      useWindow(TargetPlatform.macOS);
      // 靠右下角：设置放不进下方，改到上方。
      const content = Rect.fromLTWH(1660, 930, 260, 100);
      final service = await enter(MiniWindowLayout.compact, content);

      await update(
        service,
        MiniWindowLayout.compact,
        panel: MiniPanel.settings,
      );
      // 扩展出控制条后越过屏幕底边，整体上移 30。
      expect(window.bounds, const Rect.fromLTRB(1660, 690, 1920, 1040));
      expect(frames.last.insets, const EdgeInsets.only(top: 182));
      expect(frames.last.isSettled, isTrue);
      expect(
        (frames.last.insets + frames.last.chrome).deflateRect(window.bounds),
        content.shift(const Offset(0, -30)),
      );

      // 关闭字幕后内容变矮，设置浮窗留在原处。
      await update(
        service,
        MiniWindowLayout.controls,
        panel: MiniPanel.settings,
      );
      expect(window.bounds.topLeft, const Offset(1660, 720));
      expect(
        frames.last.insets.deflateRect(window.bounds),
        const Rect.fromLTWH(1660, 902, 260, 72),
      );

      await service.exit();
      expect(reported.first, (MiniWindowLayout.compact, content, content.size));
      // 控制条按收起后的圆球位置记录。
      expect(reported.last.$2, const Rect.fromLTWH(1876, 930, 44, 44));
    });

    test('下方有空间时设置放在下方', () async {
      useWindow(TargetPlatform.macOS);
      const content = Rect.fromLTWH(100, 300, 240, 100);
      final service = await enter(MiniWindowLayout.compact, content);
      await update(
        service,
        MiniWindowLayout.compact,
        panel: MiniPanel.settings,
      );
      expect(window.bounds, const Rect.fromLTWH(100, 272, 240, 350));
      expect(frames.last.isPanelBelow, isTrue);
      await update(service, MiniWindowLayout.compact);
      expect(window.bounds, content);
      await service.exit();
    });

    test('切换内容时宽度保持不变，只调整高度', () async {
      useWindow(TargetPlatform.macOS);
      final service = await enter(
        MiniWindowLayout.compact,
        const Rect.fromLTWH(100, 300, 400, 150),
      );
      await update(service, MiniWindowLayout.video);
      // 画面高度按 16:9 随宽度调整。
      expect(window.bounds.size, const Size(400, 225));
      await update(service, MiniWindowLayout.controls);
      expect(window.bounds.size, const Size(400, 72));
      // 控制条只能改宽度，高度固定。
      expect(window.minimumSize, const Size(240, 72));
      expect(window.maximumSize.height, 72);
      expect(window.maximumSize.width, greaterThan(400));
      await update(service, MiniWindowLayout.compact);
      expect(window.bounds.size, const Size(400, 64));
      expect(window.bounds.left, 100);
      expect(window.minimumSize, const Size(240, 48));
      await service.exit();
    });

    test('操作时向上下扩展，内容不动；靠屏幕边缘时挪回来，收起后复原', () async {
      useWindow(TargetPlatform.macOS);
      for (final (content, expanded) in [
        (
          const Rect.fromLTWH(100, 300, 240, 64),
          const Rect.fromLTWH(100, 272, 240, 132),
        ),
        (
          const Rect.fromLTWH(100, 976, 240, 64),
          const Rect.fromLTWH(100, 908, 240, 132),
        ),
      ]) {
        final service = await enter(MiniWindowLayout.compact, content);
        await update(service, MiniWindowLayout.compact, isActive: true);
        expect(window.bounds, expanded);
        // 展开时缩放窗口也要给字幕留出高度，否则收起后小窗会看不见。
        expect(window.minimumSize, const Size(240, 116));
        await update(service, MiniWindowLayout.compact);
        expect(window.bounds, content);
        await service.exit();
        expect(reported.last.$2, content);
      }
    });

    test('拖动缩放期间不收起，松开鼠标后再收起', () async {
      useWindow(TargetPlatform.macOS);
      const content = Rect.fromLTWH(100, 300, 240, 64);
      final service = await enter(MiniWindowLayout.compact, content);
      await update(service, MiniWindowLayout.compact, isActive: true);
      window.isMouseButtonDown = true;
      final collapsing = update(service, MiniWindowLayout.compact);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(window.bounds.height, 132);
      window.isMouseButtonDown = false;
      await collapsing;
      expect(window.bounds, content);
      await service.exit();
    });

    test('macOS 拖动走原生实现，不使用插件的过期鼠标事件', () async {
      useWindow(TargetPlatform.macOS);
      final service = await enter(
        MiniWindowLayout.compact,
        const Rect.fromLTWH(100, 300, 240, 64),
      );
      await service.startDragging();
      expect(window.nativeDragCalls, 1);
      await service.exit();
    });

    test('圆球展开后收起，回到原来的位置', () async {
      useWindow(TargetPlatform.macOS);
      // 展开后的控制条中心会越过屏幕中线，收起方向仍应与展开时一致。
      for (final left in [100.0, 940.0, 1800.0]) {
        final orb = Rect.fromLTWH(left, 500, 44, 44);
        final service = await enter(MiniWindowLayout.orb, orb);
        for (var i = 0; i < 2; i++) {
          await update(service, MiniWindowLayout.controls);
          expect(window.bounds.size, const Size(240, 72));
          expect(window.bounds.contains(orb.center), isTrue);
          expect(window.maximumSize.height, 72);
          await update(service, MiniWindowLayout.orb);
          expect(window.bounds, orb);
        }
        await service.exit();
      }
    });

    test('控制条拖出屏幕后立即收起，圆球仍完整显示在屏幕内', () async {
      useWindow(TargetPlatform.macOS);
      const screen = Rect.fromLTWH(0, 0, 1920, 1040);
      for (final topLeft in [
        const Offset(-200, 500),
        const Offset(1900, 1030),
      ]) {
        final service = await enter(
          MiniWindowLayout.orb,
          const Rect.fromLTWH(1000, 500, 44, 44),
        );
        await update(service, MiniWindowLayout.controls);
        window.bounds = topLeft & window.bounds.size;
        await update(service, MiniWindowLayout.orb);
        expect(window.bounds.size, const Size(44, 44));
        expect(screen.expandToInclude(window.bounds), screen);
        await service.exit();
      }
    });

    test('拖动结束后把越出屏幕的小窗收回，按住鼠标时不移动', () async {
      useWindow(TargetPlatform.macOS);
      final service = await enter(
        MiniWindowLayout.compact,
        const Rect.fromLTWH(1000, 500, 240, 100),
      );
      const outside = Rect.fromLTWH(1850, 1000, 240, 100);
      window
        ..bounds = outside
        ..isMouseButtonDown = true;
      await window.emit('move');
      await window.emit('moved');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      expect(window.bounds, outside);

      window.isMouseButtonDown = false;
      await Future<void>.delayed(const Duration(milliseconds: 600));
      const inside = Rect.fromLTWH(1680, 940, 240, 100);
      expect(window.bounds, inside);
      expect(reported.last.$2, inside);
      await service.exit();
    });

    /// 模拟用户把窗口拖到 [topLeft]，等待停稳处理完成。
    Future<void> drag(Offset topLeft) async {
      window.bounds = topLeft & window.bounds.size;
      await window.emit('moved');
      await Future<void>.delayed(const Duration(milliseconds: 600));
    }

    test('展开状态下拖到屏幕上下边缘，收起后字幕仍贴边', () async {
      useWindow(TargetPlatform.macOS);
      for (final (topLeft, collapsed) in [
        (const Offset(300, 908), const Rect.fromLTWH(300, 976, 240, 64)),
        (const Offset(300, 0), const Rect.fromLTWH(300, 0, 240, 64)),
        // 拖出屏幕时先收回，再贴边。
        (const Offset(300, 1000), const Rect.fromLTWH(300, 976, 240, 64)),
        // 没有贴边时字幕留在原处。
        (const Offset(300, 500), const Rect.fromLTWH(300, 528, 240, 64)),
      ]) {
        final service = await enter(
          MiniWindowLayout.compact,
          const Rect.fromLTWH(100, 300, 240, 64),
        );
        await update(service, MiniWindowLayout.compact, isActive: true);
        await drag(topLeft);
        await update(service, MiniWindowLayout.compact);
        expect(window.bounds, collapsed);
        await service.exit();
      }
    });

    test('展开时窗口刚好到达底边但用户没有拖动，收起后回到原处', () async {
      useWindow(TargetPlatform.macOS);
      const content = Rect.fromLTWH(100, 952, 240, 64);
      final service = await enter(MiniWindowLayout.compact, content);
      await update(service, MiniWindowLayout.compact, isActive: true);
      // 程序调整窗口同样会触发移动事件。
      await window.emit('moved');
      await Future<void>.delayed(const Duration(milliseconds: 600));
      await update(service, MiniWindowLayout.compact);
      expect(window.bounds, content);
      await service.exit();
    });

    test('设置打开时拖到底边，关闭后字幕贴底', () async {
      useWindow(TargetPlatform.macOS);
      final service = await enter(
        MiniWindowLayout.compact,
        const Rect.fromLTWH(100, 300, 240, 64),
      );
      await update(
        service,
        MiniWindowLayout.compact,
        panel: MiniPanel.settings,
      );
      await drag(Offset(0, 1040 - window.bounds.height));
      await update(service, MiniWindowLayout.compact);
      expect(window.bounds, const Rect.fromLTWH(0, 976, 240, 64));
      await service.exit();
    });

    test('控制条拖到屏幕角落后收起，圆球停在同一角落', () async {
      useWindow(TargetPlatform.macOS);
      for (final (start, topLeft, orb) in [
        (
          const Offset(100, 800),
          const Offset(1680, 968),
          const Rect.fromLTWH(1876, 996, 44, 44),
        ),
        (
          const Offset(1800, 800),
          const Offset(0, 0),
          const Rect.fromLTWH(0, 0, 44, 44),
        ),
      ]) {
        final service = await enter(
          MiniWindowLayout.orb,
          start & const Size(44, 44),
        );
        await update(service, MiniWindowLayout.controls);
        await drag(topLeft);
        await update(service, MiniWindowLayout.orb);
        expect(window.bounds, orb);
        expect(reported.last.$2, orb);
        // 再次展开、收起仍在原处。
        await update(service, MiniWindowLayout.controls);
        await update(service, MiniWindowLayout.orb);
        expect(window.bounds, orb);
        await service.exit();
      }
    });

    test('贴着顶边切换内容，仍然贴顶', () async {
      useWindow(TargetPlatform.macOS);
      final service = await enter(
        MiniWindowLayout.compact,
        const Rect.fromLTWH(100, 300, 240, 64),
      );
      await drag(const Offset(300, 0));
      await update(service, MiniWindowLayout.orb);
      expect(window.bounds, const Rect.fromLTWH(300, 0, 44, 44));
      await service.exit();
    });

    test('紧接着还原时，未完成的调整不影响主窗口', () async {
      for (final platform in [TargetPlatform.macOS, TargetPlatform.windows]) {
        useWindow(platform);
        final before = window.state;
        final service = await enter(
          MiniWindowLayout.compact,
          const Rect.fromLTWH(100, 300, 240, 100),
        );
        await Future.wait([
          update(service, MiniWindowLayout.video, panel: MiniPanel.settings),
          service.exit(),
          update(service, MiniWindowLayout.orb),
        ]);
        expect(window.state, before);
      }
    });
  });
}
