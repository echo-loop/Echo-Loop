import Carbon
import FlutterMacOS

/// 听写输入框聚焦时切到英文键盘布局，失焦后恢复原来的输入法。
final class MacosInputSourceHandler: NSObject {
  private let channel: FlutterMethodChannel

  /// 切换前的输入法；nil 表示当前没有由本类发起的切换。
  private var previousSource: TISInputSource?
  /// 本类切换到的键盘布局标识，用于判断用户之后是否自行切换过。
  private var activatedSourceID: String?

  init(binaryMessenger: FlutterBinaryMessenger) {
    channel = FlutterMethodChannel(
      name: "top.echo-loop/input_source",
      binaryMessenger: binaryMessenger
    )
    super.init()
    channel.setMethodCallHandler { [weak self] call, result in
      switch call.method {
      case "activateEnglish":
        result(self?.activateEnglish() ?? false)
      case "restore":
        result(self?.restore() ?? false)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// 返回是否发生切换；当前已是英文键盘布局时不切换。
  private func activateEnglish() -> Bool {
    guard
      let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
      let english = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
      let englishID = Self.identifier(of: english),
      Self.identifier(of: current) != englishID,
      TISSelectInputSource(english) == noErr
    else {
      return false
    }
    previousSource = current
    activatedSourceID = englishID
    return true
  }

  private func restore() -> Bool {
    guard let previous = previousSource else { return false }
    let expectedID = activatedSourceID
    previousSource = nil
    activatedSourceID = nil
    guard
      let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
      Self.identifier(of: current) == expectedID
    else {
      return false
    }
    return TISSelectInputSource(previous) == noErr
  }

  private static func identifier(of source: TISInputSource) -> String? {
    guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else {
      return nil
    }
    return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
  }
}
