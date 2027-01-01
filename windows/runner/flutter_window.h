#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // 注册插件做不到的窗口行为。
  void RegisterWindowChannel();

  // 小窗置顶常驻，不需要靠 Alt+Tab 切回，开启时从切换列表和任务栏中移除。
  void SetMiniWindowMode(bool enabled);

  // 隐藏窗口但照常绘制，用于遮住切换大小途中的旧画面。
  void SetCloaked(bool cloaked);

  // 限定窗口显示并响应的区域；参数不含范围时恢复为整个窗口。
  void SetVisibleRegion(const flutter::EncodableMap& args);

  // 小窗缩放时按鼠标位移计算窗口范围。小窗的透明画布可能超出屏幕顶边，系统默认
  // 会在缩放时把它挪回屏幕内，可见内容随之跳走。
  void ConstrainMiniWindowSizing(WPARAM edge, RECT* rect);

  bool is_mini_window_ = false;
  // 缩放开始时的窗口范围与鼠标位置。
  RECT sizing_origin_ = {};
  POINT sizing_cursor_ = {};
  // 缩放中（含松手后系统的收尾调整）固定窗口位置。
  bool is_sizing_ = false;
  RECT sizing_rect_ = {};

  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
