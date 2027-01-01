import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show WidgetsBinding;
import 'package:screen_retriever/screen_retriever.dart';
import 'package:window_manager/window_manager.dart';

import '../../../services/app_logger.dart';
import '../../../services/app_window_service.dart';
import '../domain/mini_window_geometry.dart';

/// 用户移动或缩放小窗后的回报：[bounds] 为内容范围（系统坐标），可原样作为下次的
/// `savedBounds`；[size] 为内容尺寸（逻辑像素）。均不含设置浮窗。
typedef MiniWindowBoundsCallback = void Function(
  MiniWindowLayout layout,
  Rect bounds,
  Size size,
);

/// 主窗口与迷你小窗之间的切换能力，只处理窗口本身，不涉及播放和界面。
abstract interface class MiniWindowService {
  /// 把主窗口平滑缩小为置顶小窗；失败时恢复原窗口并抛出异常。
  ///
  /// [size] 为内容尺寸（逻辑像素）。内容的摆放方式变化时回调 [onFrameChanged]，
  /// 界面据此布局；用户移动或缩放小窗后回调 [onBoundsChanged]。
  Future<void> enter({
    required MiniWindowLayout layout,
    required Size size,
    required Rect? savedBounds,
    required ValueChanged<MiniWindowFrame> onFrameChanged,
    required MiniWindowBoundsCallback onBoundsChanged,
  });

  /// 切换内容布局、打开或关闭设置浮窗；不在小窗时无操作。
  ///
  /// 布局不变时保留用户当前的内容尺寸，忽略 [size]；切换布局时宽度保持不变。
  Future<void> update({
    required MiniWindowLayout layout,
    required Size size,
    required MiniPanel? panel,
    required bool isActive,
  });

  /// 恢复进入小窗前的窗口状态；不在小窗时无操作。
  Future<void> exit();

  /// 开始用鼠标拖动窗口。
  Future<void> startDragging();

  /// 开始用鼠标从 [edge] 调整尺寸；仅 Windows 需要，macOS 由系统处理。
  Future<void> startResizing(ResizeEdge edge);
}

/// 进入小窗前的主窗口状态。
class _MainWindowSnapshot {
  const _MainWindowSnapshot({
    required this.bounds,
    required this.isMaximized,
    required this.isFullScreen,
    required this.isAlwaysOnTop,
  });

  final Rect bounds;
  final bool isMaximized;
  final bool isFullScreen;
  final bool isAlwaysOnTop;
}

/// 基于 window_manager 的实现，支持 macOS 与 Windows。
///
/// Windows 改变窗口大小时，界面画出新画面之前系统会把旧画面贴在新窗口左上角，表现为
/// 闪烁。因此 Windows 的小窗使用一块比可见内容大的透明窗口（画布），打开浮窗、展开
/// 按钮只改变窗口的可见区域，不改变窗口大小；进出小窗时先隐藏窗口，画好后再显示。
///
/// 窗口范围统一使用系统坐标（macOS 为点，Windows 为物理像素）。window_manager 在
/// Windows 上用当前屏幕的缩放比换算逻辑坐标，跨不同缩放比的屏幕时同一逻辑坐标会
/// 指向不同位置，不能直接保存。
class WindowManagerMiniWindowService
    with WindowListener
    implements MiniWindowService {
  WindowManagerMiniWindowService({
    WindowManager? manager,
    ScreenRetriever? screens,
    this._transitionDuration = const Duration(milliseconds: 280),
    Future<void> Function()? waitForRender,
  }) : _waitForRender = waitForRender ?? _waitForNextFrame,
       _manager = manager ?? windowManager,
       _screens = screens ?? screenRetriever;

  static const _logTag = 'MiniWindow';
  static const _nativeChannel = MethodChannel('top.echo-loop/window');
  static const _boundsReportDelay = Duration(milliseconds: 400);
  static const _transitionTimeout = Duration(seconds: 3);

  /// 插件没有“取消最大尺寸”的接口，用足够大的尺寸代替。
  static const _unlimitedSize = Size(100000, 100000);
  static const _defaultMainWindowSize = Size(1100, 750);
  static const _mouseReleasePollInterval = Duration(milliseconds: 100);
  static const _pollInterval = Duration(milliseconds: 30);

  /// 动画期间调整窗口的间隔；实际帧率由系统的窗口刷新决定。
  static const _transitionStepInterval = Duration(milliseconds: 8);

  /// 画布在可见内容四周预留的空间（逻辑像素），须放得下浮窗、扩展部分，以及圆球
  /// 展开成的控制条。
  static const _canvasMargin = EdgeInsets.symmetric(
    horizontal: 200,
    vertical: 256,
  );

  /// 界面完成布局到画面真正呈现之间的余量。
  static const _presentDelay = Duration(milliseconds: 48);
  static const _renderTimeout = Duration(milliseconds: 500);

  static Future<void> _waitForNextFrame() async {
    final binding = WidgetsBinding.instance..scheduleFrame();
    // 窗口不可见时系统可能不再出帧，不能无限等待。
    await binding.endOfFrame.timeout(_renderTimeout, onTimeout: () {});
    await Future<void>.delayed(_presentDelay);
  }

  final Duration _transitionDuration;
  final Future<void> Function() _waitForRender;
  final WindowManager _manager;
  final ScreenRetriever _screens;

  _MainWindowSnapshot? _snapshot;
  MiniWindowBoundsCallback? _onBoundsChanged;
  ValueChanged<MiniWindowFrame>? _onFrameChanged;
  MiniWindowFrame? _frame;

  /// 画布中可见内容四周不显示的部分（逻辑像素）；macOS 和主窗口恒为零。
  EdgeInsets _hidden = EdgeInsets.zero;

  /// 为放进屏幕而挪动的距离，以及挪动后的窗口范围。
  Offset _shift = Offset.zero;
  Rect? _shiftedWindow;

  /// 小窗靠屏幕右侧时固定右边缘、向左展开，否则相反。
  bool _keepsRight = false;

  /// 用户是否把窗口放在了屏幕顶边；控制条收成圆球时据此贴顶。
  bool _keepsTop = false;
  Future<void> _lastOperation = Future<void>.value();
  Timer? _boundsReportTimer;
  Completer<void>? _leaveFullScreen;

  bool get _isMacOS => defaultTargetPlatform == TargetPlatform.macOS;

  /// 窗口操作逐个执行，避免还原后又被未完成的布局或透明度调整改掉。
  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _lastOperation.then((_) => operation());
    // 失败由各自的调用方处理，不阻塞后续操作。
    _lastOperation = result.then<void>((_) {}, onError: (Object _) {});
    return result;
  }

  @override
  Future<void> enter({
    required MiniWindowLayout layout,
    required Size size,
    required Rect? savedBounds,
    required ValueChanged<MiniWindowFrame> onFrameChanged,
    required MiniWindowBoundsCallback onBoundsChanged,
  }) => _enqueue(
    () => _enter(
      layout: layout,
      size: size,
      savedBounds: savedBounds,
      onFrameChanged: onFrameChanged,
      onBoundsChanged: onBoundsChanged,
    ),
  );

  @override
  Future<void> update({
    required MiniWindowLayout layout,
    required Size size,
    required MiniPanel? panel,
    required bool isActive,
  }) => _enqueue(() => _update(layout, size, panel, isActive));

  @override
  Future<void> exit() => _enqueue(_exit);

  @override
  Future<void> startDragging() => _isMacOS
      // 插件发起的是系统拖动，会触发屏幕边缘吸附；且沿用最近一次事件的坐标，小窗
      // 刚改过大小或刚被点击激活时窗口会跳变。原生层按当前鼠标位置自行移动窗口。
      ? _nativeChannel.invokeMethod<void>('startWindowDrag')
      : _manager.startDragging();

  @override
  Future<void> startResizing(ResizeEdge edge) async {
    // 缩放途中界面跟着变大，先取消可见区域限制，停稳后再恢复。
    if (!_isMacOS) await _setNativeRegion(null);
    await _manager.startResizing(edge);
  }

  Future<void> _enter({
    required MiniWindowLayout layout,
    required Size size,
    required Rect? savedBounds,
    required ValueChanged<MiniWindowFrame> onFrameChanged,
    required MiniWindowBoundsCallback onBoundsChanged,
  }) async {
    if (_snapshot != null) return;
    await _manager.ensureInitialized();
    final snapshot = await _captureMainWindow();
    _snapshot = snapshot;
    _onFrameChanged = onFrameChanged;
    try {
      final workAreas = await _readWorkAreas();
      final content =
          resolveMiniWindowBounds(
            size: size,
            savedBounds: savedBounds,
            mainWindowBounds: snapshot.bounds,
            workAreas: workAreas,
          ) ??
          snapshot.bounds.topLeft & size * _nativeScale;
      _keepsRight =
          findWorkArea(workAreas, content)?.isOnRightHalf(content) ?? false;
      if (!_isMacOS) await _setNativeCloaked(true);
      await _applyMiniWindowStyle();
      final frame = MiniWindowFrame(
        layout: layout,
        contentSize: size,
        insets: EdgeInsets.zero,
        anchor: Alignment.topLeft,
        isSettled: false,
      );
      await _manager.setAlwaysOnTop(true);
      if (_isMacOS) {
        await _manager.setMinimumSize(layout.minimumSize);
        _emit(frame);
        await _animateNativeBounds(snapshot.bounds, content);
        await _applySizeLimits(frame);
        _emit(frame.settle());
      } else {
        _hidden = _canvasMargin;
        await _applySizeLimits(frame);
        await _setNativeBounds(content);
        _emit(frame.settle());
        await _showRegion();
        await _setNativeCloaked(false);
      }
    } catch (error) {
      AppLogger.log(_logTag, '进入小窗失败，恢复主窗口 error=$error');
      await _exit();
      rethrow;
    }
    _onBoundsChanged = onBoundsChanged;
    _manager.addListener(this);
    AppLogger.log(_logTag, '已进入小窗 saved=$savedBounds main=${snapshot.bounds}');
  }

  Future<void> _update(
    MiniWindowLayout layout,
    Size size,
    MiniPanel? panel,
    bool isActive,
  ) async {
    final previous = _frame;
    if (previous == null) return;
    final chrome = miniChromeInsets(
      layout,
      isExpanded: isActive || panel != null,
    );
    if (previous.layout == layout &&
        previous.panel == panel &&
        previous.chrome == chrome) {
      return;
    }
    // 拖动边缘缩放时指针会移出小窗，松手后再收起，避免与缩放冲突。
    while (_isMacOS &&
        chrome.vertical < previous.chrome.vertical &&
        await _isMouseButtonDown()) {
      await Future<void>.delayed(_mouseReleasePollInterval);
    }
    if (_isMacOS && await _manager.isFullScreen()) await _exitFullScreen();
    // 先保存用户在当前布局下的位置和尺寸。
    _boundsReportTimer?.cancel();
    await _reportBounds();

    final scale = _nativeScale;
    final oldWindow = await _getNativeBounds();
    final workAreas = await _readWorkAreas();
    // 拖动后可能还没等到停稳处理就要调整。
    final moved = findNearestWorkArea(workAreas, _contentIn(oldWindow));
    if (moved != null) _adoptUserMove(oldWindow, moved);
    final oldContent = _contentIn(oldWindow);
    // 控制条可能被拖到中心已在屏幕外，仍要按最近的屏幕把圆球收回来。
    final area = findNearestWorkArea(workAreas, oldContent);
    // 设置打开或控制条展开期间不改变方向，否则收起时回不到原来的位置。
    if (area != null &&
        !previous.showsPanel &&
        previous.layout != MiniWindowLayout.controls) {
      _keepsRight = area.isOnRightHalf(oldContent);
    }
    // 布局不变时内容原地不动，扩展部分和浮窗向外长出。
    var content = oldContent;
    if (previous.layout != layout) {
      final contentSize = switchedContentSize(
        previous: previous.layout,
        next: layout,
        current: oldContent.size / scale,
        preferred: size,
      );
      final card = resizeFromCorner(
        (previous.chrome * scale).inflateRect(oldContent),
        chrome.inflateSize(contentSize) * scale,
        keepsRight: _keepsRight,
        // 设置打开时固定靠近设置的一边，浮窗因此留在鼠标下。
        keepsBottom:
            !_keepsTop &&
            (!(previous.showsPanel && panel != null) || previous.isPanelBelow),
      );
      content = (chrome * scale).deflateRect(card);
    }
    // 浮窗高度不同，切换种类时重新判断能否放在下方。
    final isBelow = panel == null || previous.panel == panel
        ? previous.isPanelBelow
        : area == null ||
              canPlacePanelBelow(
                (chrome * scale).inflateRect(content),
                area,
                panel,
              );
    final insets = panel == null
        ? EdgeInsets.zero
        : panelInsets(panel, isBelow: isBelow);
    final target = ((insets + chrome) * scale).inflateRect(content);
    // 超出屏幕时整体挪回，收起后再回到原处。
    final window = area == null ? target : fitInside(target, area.bounds);
    final frame = MiniWindowFrame(
      layout: layout,
      contentSize: content.size / scale,
      insets: insets,
      chrome: chrome,
      panel: panel,
      // 窗口尚未调整时，内容按目标在屏幕上的位置摆放。
      anchor: Alignment(
        _anchorAlignment(
          window.left - oldWindow.left,
          oldWindow.width - window.width,
        ),
        _anchorAlignment(
          window.top - oldWindow.top,
          oldWindow.height - window.height,
        ),
      ),
      isSettled: false,
    );
    if (_isMacOS) {
      // 界面先按目标布局摆放，再调整窗口，途中不会出现内容被压缩的画面。
      _emit(frame);
      await _applySizeLimits(frame);
      await _setNativeBounds(window);
      _emit(frame.settle());
    } else {
      _frame = frame.settle();
      await _placeOnCanvas(window);
    }
    _shift = window.topLeft - target.topLeft;
    _shiftedWindow = await _getNativeBounds();
  }

  void _emit(MiniWindowFrame frame) {
    final placed = frame.withHidden(_hidden);
    _frame = placed;
    _onFrameChanged?.call(placed);
  }

  /// 把可见内容放到 [visible]。画布放得下时只改可见区域；放不下才换一块画布。
  Future<void> _placeOnCanvas(Rect visible) async {
    final frame = _frame!;
    final scale = _nativeScale;
    final canvas = await _getCanvasBounds();
    final current = (_hidden * scale).deflateRect(canvas);
    final isMove = visible.size == current.size;
    final fits =
        isMove ||
        (canvas.left <= visible.left &&
            canvas.top <= visible.top &&
            canvas.right >= visible.right &&
            canvas.bottom >= visible.bottom);
    if (!fits) await _setNativeCloaked(true);
    try {
      if (!isMove) {
        _hidden = fits
            ? EdgeInsets.fromLTRB(
                    visible.left - canvas.left,
                    visible.top - canvas.top,
                    canvas.right - visible.right,
                    canvas.bottom - visible.bottom,
                  ) /
                  scale
            : _canvasMargin;
      }
      await _applySizeLimits(frame);
      // 大小不变时整块平移，画布内的画面不受影响。
      if (isMove || !fits) {
        await _setNativeBounds(visible);
      } else {
        // 扩大的部分先放开（此时还是透明的），缩小的部分画好后再收起，
        // 途中不会裁掉已经画出的内容。
        await _setNativeRegion(
          current.expandToInclude(visible).shift(-canvas.topLeft),
        );
      }
      _emit(frame);
      await _showRegion();
    } finally {
      if (!fits) await _setNativeCloaked(false);
    }
  }

  /// 等界面按新布局画好后，把窗口的可见区域设为内容部分。
  Future<void> _showRegion() async {
    await _waitForRender();
    final canvas = await _getCanvasBounds();
    await _setNativeRegion(
      (_hidden * _nativeScale).deflateRect(Offset.zero & canvas.size),
    );
  }

  /// 去掉窗口边框和背景，只留下界面自己绘制的内容。
  Future<void> _applyMiniWindowStyle() async {
    await _manager.setMaximizable(false);
    if (_isMacOS) {
      await _manager.setTitleBarStyle(
        TitleBarStyle.hidden,
        windowButtonVisibility: false,
      );
      await _setNativeMiniWindowMode(true);
      return;
    }
    await _setNativeMiniWindowMode(true);
    await _manager.setAsFrameless();
    await _manager.setHasShadow(false);
    await _manager.setBackgroundColor(const Color(0x00000000));
  }

  Future<void> _restoreMainWindowStyle() async {
    // macOS 必须先恢复标题栏，插件设置标题栏样式时要访问其中的按钮。
    await _setNativeMiniWindowMode(false);
    if (!_isMacOS) {
      await _setNativeRegion(null);
      await _manager.setBackgroundColor(const Color(0xFF000000));
    }
    await _manager.setTitleBarStyle(TitleBarStyle.normal);
    await _manager.setMaximizable(true);
  }

  /// 圆球固定大小，控制条只能改宽度，其余布局可自由缩放。
  Future<void> _applySizeLimits(MiniWindowFrame frame) async {
    final layout = frame.layout;
    // 扩展部分也要计入，否则展开时缩放会把内容压没。
    final minimum = (frame.insets + frame.chrome + _hidden).inflateSize(
      layout.minimumSize,
    );
    await _manager.setMinimumSize(minimum);
    await _manager.setMaximumSize(switch (layout) {
      MiniWindowLayout.compact || MiniWindowLayout.video => _unlimitedSize,
      MiniWindowLayout.controls => Size(_unlimitedSize.width, minimum.height),
      MiniWindowLayout.orb => minimum,
    });
  }

  /// 从窗口范围中去掉浮窗和扩展部分，得到内容范围。
  ///
  /// 窗口为放进屏幕而挪动过、此后没有被用户移动时，返回挪动前的位置。
  Rect _contentIn(Rect window) {
    final frame = _frame;
    if (frame == null) return window;
    final content = ((frame.insets + frame.chrome) * _nativeScale).deflateRect(
      window,
    );
    return window == _shiftedWindow ? content.shift(-_shift) : content;
  }

  /// 窗口与上次程序设置的范围不同，说明用户移动或缩放过：以用户放置的位置为准。
  ///
  /// 展开时内容与屏幕边缘之间隔着控制条或浮窗，所以贴着顶边或底边放下时，记录偏移
  /// 让内容收起后仍然贴边。
  void _adoptUserMove(Rect window, ScreenWorkArea area) {
    final frame = _frame;
    if (frame == null || window == _shiftedWindow) return;
    final extras = (frame.insets + frame.chrome) * _nativeScale;
    final visible = fitInside(window, area.bounds);
    _keepsTop = visible.top <= area.bounds.top;
    _shift = Offset(
      0,
      visible.bottom >= area.bounds.bottom
          ? -extras.bottom
          : _keepsTop
          ? extras.top
          : 0,
    );
    _shiftedWindow = window;
    // 圆球展开的控制条可能被拖到屏幕另一侧，收起方向随之改变。
    if (frame.layout == MiniWindowLayout.controls) {
      _keepsRight = area.isOnRightHalf(visible);
    }
  }

  /// 目标窗口比当前窗口偏移 [offset]、小 [slack] 时，让内容落在目标位置的对齐值。
  static double _anchorAlignment(double offset, double slack) =>
      slack.abs() < 1 ? -1 : 2 * offset / slack - 1;

  Future<void> _exit() async {
    final snapshot = _snapshot;
    if (snapshot == null) return;
    final onFrameChanged = _onFrameChanged;
    if (_onBoundsChanged != null) {
      await _reportBounds();
      _onBoundsChanged = null;
      _onFrameChanged = null;
      _boundsReportTimer?.cancel();
      _manager.removeListener(this);
    }
    if (_isMacOS && await _manager.isFullScreen()) await _exitFullScreen();
    await _manager.setMaximumSize(_unlimitedSize);
    if (!_isMacOS) await _setNativeCloaked(true);
    final frame = _frame;
    if (frame != null && onFrameChanged != null) {
      final window = await _getNativeBounds();
      _hidden = EdgeInsets.zero;
      // 用户可能缩放过小窗，动画从当前尺寸开始。
      onFrameChanged(
        MiniWindowFrame(
          layout: frame.layout,
          contentSize: _contentIn(window).size / _nativeScale,
          insets: frame.insets,
          chrome: frame.chrome,
          panel: frame.panel,
          anchor: frame.anchor,
          isSettled: false,
        ),
      );
      if (_isMacOS) await _animateNativeBounds(window, snapshot.bounds);
    }
    _hidden = EdgeInsets.zero;
    await _manager.setAlwaysOnTop(snapshot.isAlwaysOnTop);
    await _restoreMainWindowStyle();
    await _setNativeBounds(snapshot.bounds);
    await _manager.setMinimumSize(appWindowMinimumSize);
    if (snapshot.isMaximized) await _manager.maximize();
    if (snapshot.isFullScreen) await _manager.setFullScreen(true);
    if (!_isMacOS) {
      await _waitForRender();
      await _setNativeCloaked(false);
    }
    _snapshot = null;
    _onFrameChanged = null;
    _frame = null;
    _shiftedWindow = null;
    _keepsTop = false;
    AppLogger.log(_logTag, '已还原主窗口 bounds=${snapshot.bounds}');
  }

  /// 应用启动时确保使用主窗口：无论上次如何结束，用户都能从主界面开始操作。
  ///
  /// 例如小窗打开时热重启，Dart 状态会重置而原生窗口仍是小窗。窗口正常时不做改动。
  Future<void> ensureMainWindow() async {
    try {
      final bounds = await _getNativeBounds();
      // 主窗口从不置顶，也不会低于最小高度。
      final isMainWindow =
          bounds.height >= appWindowMinimumSize.height * _nativeScale &&
          !await _manager.isAlwaysOnTop();
      if (isMainWindow) return;
      await _manager.setAlwaysOnTop(false);
      await _manager.setMaximumSize(_unlimitedSize);
      await _restoreMainWindowStyle();
      // 进入小窗前的窗口范围已经丢失，使用默认尺寸并居中。
      final area = findNearestWorkArea(await _readWorkAreas(), bounds);
      final size = _defaultMainWindowSize * _nativeScale;
      await _setNativeBounds(
        area == null
            ? bounds.topLeft & size
            : fitInside(
                Rect.fromCenter(
                  center: area.bounds.center,
                  width: size.width,
                  height: size.height,
                ),
                area.bounds,
              ),
      );
      await _manager.setMinimumSize(appWindowMinimumSize);
      AppLogger.log(_logTag, '启动时窗口仍是小窗，已恢复主窗口 previous=$bounds');
    } on PlatformException catch (error, stackTrace) {
      // 仍要继续启动，否则用户连界面都看不到。
      AppLogger.log(_logTag, '启动时恢复主窗口失败 error=$error\n$stackTrace');
    }
  }

  @override
  void onWindowMoved() => _scheduleBoundsReport();

  @override
  void onWindowResized() => _scheduleBoundsReport();

  @override
  void onWindowLeaveFullScreen() {
    final completer = _leaveFullScreen;
    if (completer != null && !completer.isCompleted) completer.complete();
  }

  /// 记录主窗口状态；全屏和最大化时先退回普通窗口，记录的是普通窗口的范围。
  Future<_MainWindowSnapshot> _captureMainWindow() async {
    // Windows 的全屏只由视频全屏按钮进入，那时没有小窗入口；macOS 可用绿色按钮全屏。
    final isFullScreen = _isMacOS && await _manager.isFullScreen();
    if (isFullScreen) await _exitFullScreen();
    // macOS 的缩放状态由窗口范围决定，恢复范围即可，不需要单独处理。
    final isMaximized = !_isMacOS && await _manager.isMaximized();
    if (isMaximized) await _unmaximize();
    return _MainWindowSnapshot(
      bounds: await _getNativeBounds(),
      isMaximized: isMaximized,
      isFullScreen: isFullScreen,
      isAlwaysOnTop: await _manager.isAlwaysOnTop(),
    );
  }

  /// 等系统全屏退出动画真正结束，动画期间修改窗口范围会被系统覆盖。
  Future<void> _exitFullScreen() async {
    final completer = _leaveFullScreen = Completer<void>();
    _manager.addListener(this);
    try {
      await _manager.setFullScreen(false);
      await completer.future.timeout(_transitionTimeout);
    } finally {
      _leaveFullScreen = null;
      if (_onBoundsChanged == null) _manager.removeListener(this);
    }
  }

  /// Windows 的还原是异步消息，需要等状态真正改变后再读取窗口范围。
  Future<void> _unmaximize() async {
    await _manager.unmaximize();
    final deadline = Stopwatch()..start();
    while (await _manager.isMaximized()) {
      if (deadline.elapsed > _transitionTimeout) {
        throw TimeoutException('退出最大化超时', _transitionTimeout);
      }
      await Future<void>.delayed(_pollInterval);
    }
  }

  /// 插件做不到的小窗行为：两个平台都从应用切换列表中移除；macOS 另有无边框透明
  /// 窗口、不参与窗口状态恢复、未激活时也响应悬停。
  Future<void> _setNativeMiniWindowMode(bool isEnabled) => _nativeChannel
      .invokeMethod<void>('setMiniWindowMode', {'enabled': isEnabled});

  Future<List<ScreenWorkArea>> _readWorkAreas() async {
    final displays = await _screens.getAllDisplays();
    final areas = <ScreenWorkArea>[];
    for (final display in displays) {
      final position = display.visiblePosition;
      final size = display.visibleSize;
      if (position == null || size == null) continue;
      final scale = _isMacOS ? 1.0 : (display.scaleFactor ?? 1).toDouble();
      areas.add(
        ScreenWorkArea(bounds: position * scale & size * scale, scale: scale),
      );
    }
    return areas;
  }

  double get _nativeScale => _isMacOS ? 1 : _manager.getDevicePixelRatio();

  /// 可见内容在屏幕上的范围；macOS 和主窗口即整个窗口。
  Future<Rect> _getNativeBounds() async =>
      (_hidden * _nativeScale).deflateRect(await _getCanvasBounds());

  Future<Rect> _getCanvasBounds() async {
    final scale = _nativeScale;
    final bounds = await _manager.getBounds();
    final native = bounds.topLeft * scale & bounds.size * scale;
    if (_isMacOS) return native;
    // Windows 物理像素必为整数，消除逻辑坐标往返换算的误差。
    return Rect.fromLTWH(
      native.left.roundToDouble(),
      native.top.roundToDouble(),
      native.width.roundToDouble(),
      native.height.roundToDouble(),
    );
  }

  /// 让可见内容位于 [bounds]，画布四周的留白保持不变。
  Future<void> _setNativeBounds(Rect bounds) async {
    final canvas = (_hidden * _nativeScale).inflateRect(bounds);
    await _applyNativeBounds(canvas);
    if (_isMacOS) return;
    // 移到缩放比不同的屏幕时，系统会按新缩放比改写窗口尺寸，需要再设置一次。
    if (await _getCanvasBounds() != canvas) await _applyNativeBounds(canvas);
  }

  /// 平滑地把窗口从 [from] 调整到 [to]；系统要求减少动态效果时直接到位。
  Future<void> _animateNativeBounds(Rect from, Rect to) async {
    final reducesMotion =
        PlatformDispatcher.instance.accessibilityFeatures.disableAnimations;
    final duration = reducesMotion ? Duration.zero : _transitionDuration;
    final stopwatch = Stopwatch()..start();
    while (stopwatch.elapsed < duration) {
      final progress = Curves.easeInOutCubic.transform(
        stopwatch.elapsedMicroseconds / duration.inMicroseconds,
      );
      final step = Rect.lerp(from, to, progress)!;
      await _applyNativeBounds(
        Rect.fromLTRB(
          step.left.roundToDouble(),
          step.top.roundToDouble(),
          step.right.roundToDouble(),
          step.bottom.roundToDouble(),
        ),
      );
      await Future<void>.delayed(_transitionStepInterval);
    }
    await _setNativeBounds(to);
  }

  Future<void> _applyNativeBounds(Rect bounds) {
    final scale = _nativeScale;
    // 插件换算物理像素时向零截断，多给不足一像素的余量避免每次少 1 像素。
    double toLogical(double value) =>
        _isMacOS ? value : (value + value.sign * 0.25) / scale;
    return _manager.setBounds(
      Rect.fromLTWH(
        toLogical(bounds.left),
        toLogical(bounds.top),
        toLogical(bounds.width),
        toLogical(bounds.height),
      ),
    );
  }

  /// macOS 拖动过程中会连续通知，停稳后再处理一次。
  void _scheduleBoundsReport() {
    if (_onBoundsChanged == null) return;
    _boundsReportTimer?.cancel();
    _boundsReportTimer = Timer(
      _boundsReportDelay,
      () => unawaited(
        _enqueue(_settleBounds).catchError((Object error) {
          AppLogger.log(_logTag, '处理小窗移动失败 error=$error');
        }),
      ),
    );
  }

  /// 用户移动或缩放结束后，把越出屏幕的小窗收回可用区域，再回报位置。
  Future<void> _settleBounds() async {
    if (_onBoundsChanged == null) return;
    if (_isMacOS) {
      if (await _manager.isFullScreen()) return;
      // 按住鼠标停顿时拖动还没结束，此时移动窗口会与拖动冲突。
      if (await _isMouseButtonDown()) return _scheduleBoundsReport();
    }
    final window = await _getNativeBounds();
    final area = findNearestWorkArea(
      await _readWorkAreas(),
      _contentIn(window),
    );
    if (area != null) {
      final visible = fitInside(window, area.bounds);
      if (visible != window) await _setNativeBounds(visible);
      // 用户缩放后可见区域已取消，需要重新设置。
      if (!_isMacOS) await _showRegion();
      _adoptUserMove(await _getNativeBounds(), area);
    }
    await _reportBounds();
  }

  /// 隐藏时窗口照常绘制，只是不呈现到屏幕上。
  Future<void> _setNativeCloaked(bool isCloaked) =>
      _nativeChannel.invokeMethod<void>('setCloaked', {'cloaked': isCloaked});

  /// 窗口只显示并响应 [region]（相对窗口左上角的物理像素）；null 表示整个窗口。
  Future<void> _setNativeRegion(Rect? region) =>
      _nativeChannel.invokeMethod<void>('setWindowRegion', {
        if (region != null) ...{
          'left': region.left.round(),
          'top': region.top.round(),
          'right': region.right.round(),
          'bottom': region.bottom.round(),
        },
      });

  Future<bool> _isMouseButtonDown() async =>
      await _nativeChannel.invokeMethod<bool>('isMouseButtonDown') ?? false;

  Future<void> _reportBounds() async {
    // 用户可能从系统菜单让小窗进入全屏，全屏范围不是小窗位置。
    if (_isMacOS && await _manager.isFullScreen()) return;
    final frame = _frame;
    if (frame == null) return;
    var content = _contentIn(await _getNativeBounds());
    final size = content.size / _nativeScale;
    if (frame.layout == MiniWindowLayout.controls) {
      // 控制条只是圆球的临时展开，记录收起后的位置。
      content = resizeFromCorner(
        content,
        MiniWindowLayout.orb.defaultSize * _nativeScale,
        keepsRight: _keepsRight,
        keepsBottom: !_keepsTop,
      );
    }
    _onBoundsChanged?.call(frame.layout, content, size);
  }
}
