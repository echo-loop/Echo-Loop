import Cocoa
import FlutterMacOS

/// 热重启前断开 mpv 到 Dart 的回调。
///
/// 热重启只销毁 Dart isolate，mpv 线程仍在运行；播放中它会调用已销毁的 media_kit
/// 唤醒回调，导致进程中止。Dart 侧的清理要到新 isolate 启动后才执行，来不及。
final class MainFlutterViewController: FlutterViewController {
  override func onPreEngineRestart() {
    #if DEBUG
      clearMpvWakeupCallbacks()
    #endif
    super.onPreEngineRestart()
  }

  #if DEBUG
    /// media_kit 在调试模式下把存活的 mpv 句柄记录在一块固定大小的缓冲区里，缓冲区
    /// 地址写在临时文件中（见其 NativeReferenceHolder，升级 media_kit 时需复核）。
    private func clearMpvWakeupCallbacks() {
      typealias SetWakeupCallback = @convention(c) (
        OpaquePointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?
      ) -> Void
      let file = (NSTemporaryDirectory() as NSString).appendingPathComponent(
        "com.alexmercerind.media_kit.NativeReferenceHolder.\(getpid())"
      )
      // 没有文件说明还没用过 media_kit。
      guard let text = try? String(contentsOfFile: file, encoding: .utf8) else { return }
      guard
        let address = Int(text.trimmingCharacters(in: .whitespacesAndNewlines)),
        let references = UnsafePointer<Int>(bitPattern: address),
        let frameworks = Bundle.main.privateFrameworksPath,
        let library = dlopen("\(frameworks)/Mpv.framework/Mpv", RTLD_NOW),
        let symbol = dlsym(library, "mpv_set_wakeup_callback")
      else {
        NSLog("热重启前清理 mpv 回调失败")
        return
      }
      let setWakeupCallback = unsafeBitCast(symbol, to: SetWakeupCallback.self)
      let handles = (0..<512).compactMap { OpaquePointer(bitPattern: references[$0]) }
      for handle in handles {
        setWakeupCallback(handle, nil, nil)
      }
      NSLog("热重启前已清理 mpv 回调 count=%d", handles.count)
    }
  #endif
}

class MainFlutterWindow: NSWindow {
  private var textEmbeddingHandler: MacTextEmbeddingHandler?
  private var audioDecodeHandler: MacAudioDecodeHandler?
  private var notificationPermissionHandler: NotificationPermissionHandler?
  private var deviceInfoHandler: MacDeviceInfoHandler?
  private var windowHandler: MacosWindowHandler?
  private var systemProxyHandler: MacosSystemProxyHandler?
  private var inputSourceHandler: MacosInputSourceHandler?

  // 小窗没有标题栏，系统默认不让这类窗口接收键盘输入。
  override var canBecomeKey: Bool { true }
  override var canBecomeMain: Bool { true }

  override func awakeFromNib() {
    let flutterViewController = MainFlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)
    textEmbeddingHandler = MacTextEmbeddingHandler(binaryMessenger: flutterViewController.engine.binaryMessenger)
    audioDecodeHandler = MacAudioDecodeHandler(binaryMessenger: flutterViewController.engine.binaryMessenger)
    notificationPermissionHandler = NotificationPermissionHandler(binaryMessenger: flutterViewController.engine.binaryMessenger)
    deviceInfoHandler = MacDeviceInfoHandler(binaryMessenger: flutterViewController.engine.binaryMessenger)
    windowHandler = MacosWindowHandler(binaryMessenger: flutterViewController.engine.binaryMessenger, window: self)
    systemProxyHandler = MacosSystemProxyHandler(binaryMessenger: flutterViewController.engine.binaryMessenger)
    inputSourceHandler = MacosInputSourceHandler(binaryMessenger: flutterViewController.engine.binaryMessenger)

    // 设置最小窗口尺寸，避免内容过窄导致布局混乱
    self.minSize = NSSize(width: 400, height: 600)

    super.awakeFromNib()
  }
}
