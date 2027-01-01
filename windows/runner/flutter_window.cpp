#include "flutter_window.h"

#include <dwmapi.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

namespace {
constexpr UINT kSizingFinished = WM_APP + 1;
}  // namespace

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
    const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
    const auto flag = [args](const char* name) -> const bool* {
      if (!args) {
        return nullptr;
      }
      const auto entry = args->find(flutter::EncodableValue(name));
      return entry == args->end() ? nullptr
                                  : std::get_if<bool>(&entry->second);
    };
    if (call.method_name() == "setMiniWindowMode") {
      if (const bool* enabled = flag("enabled")) {
        SetMiniWindowMode(*enabled);
        result->Success();
        return;
      }
    } else if (call.method_name() == "setCloaked") {
      if (const bool* cloaked = flag("cloaked")) {
        SetCloaked(*cloaked);
        result->Success();
        return;
      }
    } else if (call.method_name() == "setWindowRegion") {
      if (args) {
        SetVisibleRegion(*args);
        result->Success();
        return;
      }
    } else {
      result->NotImplemented();
      return;
    }
    result->Error("bad_args", "invalid arguments");
  });
}

void FlutterWindow::SetCloaked(bool cloaked) {
  const BOOL value = cloaked ? TRUE : FALSE;
  ::DwmSetWindowAttribute(GetHandle(), DWMWA_CLOAK, &value, sizeof(value));
}

void FlutterWindow::SetVisibleRegion(const flutter::EncodableMap& args) {
  const auto edge = [&args](const char* name) -> const int32_t* {
    const auto entry = args.find(flutter::EncodableValue(name));
    return entry == args.end() ? nullptr
                               : std::get_if<int32_t>(&entry->second);
  };
  const int32_t* left = edge("left");
  const int32_t* top = edge("top");
  const int32_t* right = edge("right");
  const int32_t* bottom = edge("bottom");
  HRGN region = left && top && right && bottom
                    ? ::CreateRectRgn(*left, *top, *right, *bottom)
                    : nullptr;
  // 设置成功后区域归系统所有，失败时才需要自行释放。
  if (!::SetWindowRgn(GetHandle(), region, TRUE) && region) {
    ::DeleteObject(region);
  }
}

void FlutterWindow::SetMiniWindowMode(bool enabled) {
  is_mini_window_ = enabled;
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

void FlutterWindow::ConstrainMiniWindowSizing(WPARAM edge, RECT* rect) {
  POINT cursor = {};
  ::GetCursorPos(&cursor);
  const LONG dx = cursor.x - sizing_cursor_.x;
  const LONG dy = cursor.y - sizing_cursor_.y;
  MINMAXINFO limits = {};
  limits.ptMaxTrackSize = {LONG_MAX, LONG_MAX};
  ::SendMessage(GetHandle(), WM_GETMINMAXINFO, 0,
                reinterpret_cast<LPARAM>(&limits));
  const auto clamp = [](LONG value, LONG low, LONG high) {
    return value < low ? low : (value > high ? high : value);
  };
  const LONG width = sizing_origin_.right - sizing_origin_.left;
  const LONG height = sizing_origin_.bottom - sizing_origin_.top;
  *rect = sizing_origin_;
  if (edge == WMSZ_LEFT || edge == WMSZ_TOPLEFT || edge == WMSZ_BOTTOMLEFT) {
    rect->left = rect->right - clamp(width - dx, limits.ptMinTrackSize.x,
                                     limits.ptMaxTrackSize.x);
  } else if (edge == WMSZ_RIGHT || edge == WMSZ_TOPRIGHT ||
             edge == WMSZ_BOTTOMRIGHT) {
    rect->right = rect->left + clamp(width + dx, limits.ptMinTrackSize.x,
                                     limits.ptMaxTrackSize.x);
  }
  if (edge == WMSZ_TOP || edge == WMSZ_TOPLEFT || edge == WMSZ_TOPRIGHT) {
    rect->top = rect->bottom - clamp(height - dy, limits.ptMinTrackSize.y,
                                     limits.ptMaxTrackSize.y);
  } else if (edge == WMSZ_BOTTOM || edge == WMSZ_BOTTOMLEFT ||
             edge == WMSZ_BOTTOMRIGHT) {
    rect->bottom = rect->top + clamp(height + dy, limits.ptMinTrackSize.y,
                                     limits.ptMaxTrackSize.y);
  }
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
  if (message == WM_ENTERSIZEMOVE) {
    ::GetWindowRect(hwnd, &sizing_origin_);
    ::GetCursorPos(&sizing_cursor_);
  }

  // 松手后系统会把超出屏幕顶边的窗口挪回来，缩放结束前位置以缩放结果为准。
  if (message == WM_WINDOWPOSCHANGING && is_sizing_) {
    auto* position = reinterpret_cast<WINDOWPOS*>(lparam);
    if (!(position->flags & SWP_NOMOVE)) {
      position->x = sizing_rect_.left;
      position->y = sizing_rect_.top;
    }
  } else if (message == WM_EXITSIZEMOVE && is_sizing_) {
    // 排在收尾调整之后解除。
    ::PostMessage(hwnd, kSizingFinished, 0, 0);
  } else if (message == kSizingFinished) {
    is_sizing_ = false;
    return 0;
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    // window_manager 会拦下缩放消息，须在它记录缩放状态之后再改写窗口范围。
    if (message == WM_SIZING && is_mini_window_) {
      ConstrainMiniWindowSizing(wparam, reinterpret_cast<RECT*>(lparam));
      sizing_rect_ = *reinterpret_cast<RECT*>(lparam);
      is_sizing_ = true;
      return TRUE;
    }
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
