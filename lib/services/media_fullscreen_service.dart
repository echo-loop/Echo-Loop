import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'window_fullscreen_service.dart';

/// 视频页的跨平台全屏呈现协调器。
///
/// 桌面端以窗口的实际状态为准；移动端使用 Flutter 官方系统栏和方向 API。
/// 此类由页面创建和销毁，避免系统状态散落在 widget 回调中。
class MediaFullscreenService {
  MediaFullscreenService({WindowFullscreenController? windowService})
    : _windowService = windowService ?? createWindowFullscreenController() {
    _windowSubscription = _windowService.changes.listen(
      _handleWindowFullscreenChange,
    );
  }

  final WindowFullscreenController _windowService;
  final _changes = StreamController<bool>.broadcast(sync: true);
  late final StreamSubscription<bool> _windowSubscription;
  bool _isFullscreen = false;
  bool _mobileSystemUiWasChanged = false;
  bool? _requestedWindowFullscreen;

  Stream<bool> get changes => _changes.stream;

  Future<bool> enter({required bool isLandscapeVideo}) async {
    if (kIsWeb) {
      _setFullscreen(true);
      return true;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return _enterWindowFullscreen();
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        if (isLandscapeVideo) {
          await SystemChrome.setPreferredOrientations(const [
            DeviceOrientation.landscapeLeft,
            DeviceOrientation.landscapeRight,
          ]);
        }
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
        _mobileSystemUiWasChanged = true;
        _setFullscreen(true);
        return true;
      case TargetPlatform.fuchsia:
        _setFullscreen(true);
        return true;
    }
  }

  Future<void> exit() async {
    if (kIsWeb) {
      _setFullscreen(false);
      return;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        await _exitWindowFullscreen();
        return;
      case TargetPlatform.android:
      case TargetPlatform.iOS:
        if (!_mobileSystemUiWasChanged) return;
        await SystemChrome.setPreferredOrientations(const []);
        // 退出沉浸式全屏后必须恢复为普通系统栏布局。edgeToEdge 会让导航栏
        // 虽然重新显示，但仍覆盖在 Flutter 内容上，导致底部 SafeArea 没有 inset。
        await SystemChrome.setEnabledSystemUIMode(
          SystemUiMode.manual,
          overlays: SystemUiOverlay.values,
        );
        _mobileSystemUiWasChanged = false;
        _setFullscreen(false);
        return;
      case TargetPlatform.fuchsia:
        _setFullscreen(false);
        return;
    }
  }

  void _setFullscreen(bool value) {
    if (_isFullscreen == value) return;
    _isFullscreen = value;
    if (!_changes.isClosed) _changes.add(value);
  }

  /// 只有视频按钮发起的窗口全屏才展开视频画面。绿色窗口按钮触发的通知仅代表
  /// App 窗口状态，不能改变播放器布局；但视频全屏期间的 Esc 退出仍需收起画面。
  void _handleWindowFullscreenChange(bool fullscreen) {
    if (_requestedWindowFullscreen == fullscreen) {
      _requestedWindowFullscreen = null;
      _setFullscreen(fullscreen);
      return;
    }
    if (!fullscreen && _isFullscreen) _setFullscreen(false);
  }

  Future<bool> _enterWindowFullscreen() async {
    _requestedWindowFullscreen = true;
    final accepted = await _windowService.setFullscreen(true);
    if (!accepted) {
      _requestedWindowFullscreen = null;
      return false;
    }
    // 窗口已经由绿色按钮进入全屏时，原生端不会再发送 didEnter 通知。
    if (_requestedWindowFullscreen == true) {
      _requestedWindowFullscreen = null;
      _setFullscreen(true);
    }
    return true;
  }

  Future<void> _exitWindowFullscreen() async {
    _requestedWindowFullscreen = false;
    final accepted = await _windowService.setFullscreen(false);
    if (!accepted) {
      _requestedWindowFullscreen = null;
      return;
    }
    if (_requestedWindowFullscreen == false) {
      _requestedWindowFullscreen = null;
      _setFullscreen(false);
    }
  }

  Future<void> dispose() async {
    await _windowSubscription.cancel();
    await _changes.close();
    await _windowService.dispose();
  }
}
