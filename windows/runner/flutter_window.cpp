#include "flutter_window.h"

#include <optional>

#include "flutter/generated_plugin_registrant.h"

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  RegisterWindowChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::RegisterWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "top.echo-loop/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler([this](const auto& call, auto result) {
    if (call.method_name() != "setMiniWindowMode") {
      result->NotImplemented();
      return;
    }
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    if (args) {
      const auto enabled = args->find(flutter::EncodableValue("enabled"));
      if (enabled != args->end()) {
        if (const auto* value = std::get_if<bool>(&enabled->second)) {
          SetMiniWindowMode(*value);
          result->Success();
          return;
        }
      }
    }
    result->Error("bad_args", "missing enabled");
  });
}

void FlutterWindow::SetMiniWindowMode(bool enabled) {
  HWND window = GetHandle();
  const LONG_PTR style = ::GetWindowLongPtr(window, GWL_EXSTYLE);
  const LONG_PTR next = enabled ? (style | WS_EX_TOOLWINDOW) & ~WS_EX_APPWINDOW
                                : style & ~WS_EX_TOOLWINDOW;
  if (next == style) {
    return;
  }
  const bool was_foreground = ::GetForegroundWindow() == window;
  // 任务栏和切换列表只在窗口重新显示时读取样式。
  ::ShowWindow(window, SW_HIDE);
  ::SetWindowLongPtr(window, GWL_EXSTYLE, next);
  ::ShowWindow(window, was_foreground ? SW_SHOW : SW_SHOWNA);
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;

    // 应用只有一个主窗口，关闭即退出，因此直接结束进程，由系统统一回收资源。
    // 不逐个卸载插件：有的插件卸载后后台线程仍在运行，有的在 DLL 卸载阶段才释放图形对象，
    // 都会导致退出时崩溃。需要保存的数据应在使用过程中写入，不能依赖关闭窗口的时机。
    case WM_DESTROY:
      ::TerminateProcess(::GetCurrentProcess(), EXIT_SUCCESS);
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
