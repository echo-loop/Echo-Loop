#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include "app_links/app_links_plugin_c_api.h"
#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr const wchar_t kWindowTitle[] = L"Echo Loop";

// 单实例互斥量名称；Local 前缀限定在当前登录会话内，不影响其他 Windows 用户。
constexpr const wchar_t kSingleInstanceMutexName[] =
    L"Local\\top.echo-loop.single-instance";

// 把本次启动携带的链接（登录、支付回跳）转交给已运行的实例，并激活其主窗口。
//
// 首帧渲染前窗口尚未显示，此时只转交链接、不激活：先启动的实例会自行显示窗口，
// 提前显示只会看到空白窗口。
void ForwardToExistingWindow() {
  HWND window = ::FindWindowW(Win32Window::kWindowClassName, kWindowTitle);
  if (window == nullptr) {
    return;
  }
  // 启动参数不是链接时，插件不会发送任何内容。
  SendAppLink(window);
  if (!::IsWindowVisible(window)) {
    return;
  }
  if (::IsIconic(window)) {
    ::ShowWindow(window, SW_RESTORE);
  }
  ::SetForegroundWindow(window);
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // 只允许运行一个实例，避免多个进程同时读写同一份本地数据。
  // 句柄不主动释放，进程退出时由系统回收。
  HANDLE instance_mutex =
      ::CreateMutexW(nullptr, FALSE, kSingleInstanceMutexName);
  if (instance_mutex != nullptr && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    ForwardToExistingWindow();
    return EXIT_SUCCESS;
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  std::vector<std::string> command_line_arguments =
      GetCommandLineArguments();

  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(project);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(kWindowTitle, origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
