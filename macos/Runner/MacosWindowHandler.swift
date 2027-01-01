import Cocoa
import FlutterMacOS

/// macOS 窗口控制桥接。
///
/// 提供系统全屏切换，供视频随心听画面进入真正的 macOS 全屏空间；
/// 以及迷你小窗专用的窗口行为开关。
final class MacosWindowHandler: NSObject {
  private let channel: FlutterMethodChannel
  private weak var window: NSWindow?
  private var mainCollectionBehavior: NSWindow.CollectionBehavior?
  private var dragTimer: Timer?
  private var observers: [NSObjectProtocol] = []
  private var pendingTarget: Bool?
  private var pendingResult: FlutterResult?
  private var pendingTimeout: DispatchWorkItem?

  init(binaryMessenger: FlutterBinaryMessenger, window: NSWindow) {
    self.window = window
    channel = FlutterMethodChannel(
      name: "top.echo-loop/window",
      binaryMessenger: binaryMessenger
    )
    super.init()
    channel.setMethodCallHandler(handle)
    observeFullscreenChanges(window)
  }

  deinit {
    pendingTimeout?.cancel()
    for observer in observers {
      NotificationCenter.default.removeObserver(observer)
    }
  }

  private func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "setFullscreen":
      guard
        let args = call.arguments as? [String: Any],
        let fullscreen = args["fullscreen"] as? Bool
      else {
        result(FlutterError(code: "bad_args", message: "missing fullscreen", details: nil))
        return
      }
      setFullscreen(fullscreen, result: result)
    case "setMiniWindowMode":
      guard
        let args = call.arguments as? [String: Any],
        let enabled = args["enabled"] as? Bool
      else {
        result(FlutterError(code: "bad_args", message: "missing enabled", details: nil))
        return
      }
      setMiniWindowMode(enabled)
      result(nil)
    case "startWindowDrag":
      startWindowDrag()
      result(nil)
    case "isMouseButtonDown":
      result(NSEvent.pressedMouseButtons != 0)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func setMiniWindowMode(_ enabled: Bool) {
    guard let window else { return }
    // 避免在小窗中退出后，下次以小窗尺寸打开主界面。
    window.isRestorable = !enabled
    // 带标题栏的窗口总会画出矩形边框，圆球和设置浮窗需要完全由界面绘制外形。
    if enabled {
      window.styleMask.remove(.titled)
    } else {
      window.styleMask.insert(.titled)
    }
    window.hasShadow = !enabled
    window.isOpaque = !enabled
    window.backgroundColor = enabled ? .clear : .windowBackgroundColor
    guard let controller = window.contentViewController as? FlutterViewController else { return }
    controller.backgroundColor = enabled ? .clear : .black
    // 小窗通常在其他应用后台使用，未激活时也要能靠悬停显示控制按钮。
    controller.mouseTrackingMode = enabled ? .always : .inKeyWindow
    setHiddenFromAppSwitcher(enabled)
    setVisibleOnAllSpaces(enabled)
    // 修改窗口样式会丢失键盘焦点。
    window.makeFirstResponder(controller.view)
  }

  /// 小窗置顶常驻，不需要靠 Cmd+Tab 切回，因此从切换列表中移除。
  ///
  /// macOS 不能只隐藏切换列表项，Dock 图标和应用菜单栏会一起隐藏。
  private func setHiddenFromAppSwitcher(_ hidden: Bool) {
    // 切换策略可能让应用失去激活状态，原本在前台时需要重新激活。
    let wasActive = NSApp.isActive
    NSApp.setActivationPolicy(hidden ? .accessory : .regular)
    if wasActive {
      NSApp.activate(ignoringOtherApps: true)
    }
  }

  /// 小窗不在切换列表中，切换桌面后必须仍然可见。
  private func setVisibleOnAllSpaces(_ visible: Bool) {
    guard let window else { return }
    if visible {
      mainCollectionBehavior = window.collectionBehavior
      // 其他应用全屏时按预期不显示小窗。
      window.collectionBehavior = .canJoinAllSpaces
      // 重新排到前面，让系统按新的策略放置窗口。
      window.orderFrontRegardless()
    } else if let behavior = mainCollectionBehavior {
      window.collectionBehavior = behavior
      mainCollectionBehavior = nil
    }
  }

  /// 按住左键期间让窗口跟随指针。
  ///
  /// 不用系统拖动（`performDrag`）：它会触发屏幕边缘的窗口吸附和排列，小窗会被铺满
  /// 或挪走。
  private func startWindowDrag() {
    // 调用经由 Dart 到达时可能已经松开鼠标。
    guard let window, NSEvent.pressedMouseButtons & 1 != 0 else { return }
    let mouse = NSEvent.mouseLocation
    let offset = NSPoint(x: window.frame.minX - mouse.x, y: window.frame.minY - mouse.y)
    dragTimer?.invalidate()
    let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self, weak window] timer in
      guard let window, NSEvent.pressedMouseButtons & 1 != 0 else {
        timer.invalidate()
        self?.reportMouseExitAfterDrag()
        return
      }
      let mouse = NSEvent.mouseLocation
      let origin = NSPoint(x: mouse.x + offset.x, y: mouse.y + offset.y)
      if origin != window.frame.origin {
        window.setFrameOrigin(origin)
      }
    }
    // 按住鼠标时主循环处于事件跟踪模式。
    RunLoop.main.add(timer, forMode: .common)
    dragTimer = timer
  }

  /// 拖动后补发一次“指针移出”。
  ///
  /// 窗口在指针下移动过（跟随拖动、松手后收回屏幕内）时，系统对指针在内在外的记录
  /// 会和界面不一致，之后移开鼠标收不到移出事件，控制条一直不收起。
  private func reportMouseExitAfterDrag() {
    let timer = Timer(timeInterval: 0.2, repeats: true) { [weak window] timer in
      // 指针停在屏幕最上沿或最右沿时坐标正好落在窗口边界上，仍算在窗口内。
      guard let window,
        !window.frame.insetBy(dx: -1, dy: -1).contains(NSEvent.mouseLocation)
      else {
        if window == nil { timer.invalidate() }
        return
      }
      timer.invalidate()
      guard
        let event = NSEvent.enterExitEvent(
          with: .mouseExited,
          location: window.mouseLocationOutsideOfEventStream,
          modifierFlags: [],
          timestamp: ProcessInfo.processInfo.systemUptime,
          windowNumber: window.windowNumber,
          context: nil,
          eventNumber: 0,
          trackingNumber: 0,
          userData: nil
        )
      else { return }
      window.contentViewController?.mouseExited(with: event)
    }
    RunLoop.main.add(timer, forMode: .common)
    dragTimer = timer
  }

  private func setFullscreen(_ fullscreen: Bool, result: @escaping FlutterResult) {
    guard let window else {
      result(false)
      return
    }
    DispatchQueue.main.async { [weak self] in
      guard let self else {
        result(false)
        return
      }
      let isFullscreen = window.styleMask.contains(.fullScreen)
      guard isFullscreen != fullscreen else {
        result(true)
        return
      }
      guard self.pendingResult == nil else {
        result(false)
        return
      }
      self.pendingTarget = fullscreen
      self.pendingResult = result
      let timeout = DispatchWorkItem { [weak self] in
        self?.completePendingRequest(success: false)
      }
      self.pendingTimeout = timeout
      DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: timeout)
      window.toggleFullScreen(nil)
    }
  }

  private func observeFullscreenChanges(_ window: NSWindow) {
    let center = NotificationCenter.default
    observers.append(
      center.addObserver(
        forName: NSWindow.didEnterFullScreenNotification,
        object: window,
        queue: .main
      ) { [weak self] _ in
        self?.publishFullscreenChange(true)
      }
    )
    observers.append(
      center.addObserver(
        forName: NSWindow.didExitFullScreenNotification,
        object: window,
        queue: .main
      ) { [weak self] _ in
        self?.publishFullscreenChange(false)
      }
    )
  }

  private func publishFullscreenChange(_ fullscreen: Bool) {
    channel.invokeMethod("fullscreenChanged", arguments: fullscreen)
    let target = pendingTarget
    completePendingRequest(success: target == fullscreen)
  }

  private func completePendingRequest(success: Bool) {
    pendingTimeout?.cancel()
    pendingTimeout = nil
    pendingTarget = nil
    let result = pendingResult
    pendingResult = nil
    result?(success)
  }
}
