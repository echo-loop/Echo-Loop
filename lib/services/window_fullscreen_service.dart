import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';

import 'app_logger.dart';

/// 桌面窗口全屏桥接。
///
/// 只在系统实际完成进入或退出全屏后发布状态，避免页面先进入伪全屏。
abstract class WindowFullscreenController {
  Stream<bool> get changes;
  Future<bool> setFullscreen(bool fullscreen);
  Future<void> dispose();
}

/// 按平台创建窗口全屏桥接：macOS 走原生通道，Windows / Linux 走 window_manager。
WindowFullscreenController createWindowFullscreenController() {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux)) {
    return WindowManagerFullscreenController();
  }
  return WindowFullscreenService();
}

/// Windows / Linux 窗口全屏桥接。
///
/// 这两个平台的窗口全屏只由 App 发起，系统不提供 Esc 退出，因此全屏期间由本类监听 Esc。
class WindowManagerFullscreenController implements WindowFullscreenController {
  WindowManagerFullscreenController({WindowManager? manager})
    : _manager = manager ?? windowManager;

  final WindowManager _manager;
  final _changes = StreamController<bool>.broadcast(sync: true);
  bool _isFullscreen = false;

  @override
  Stream<bool> get changes => _changes.stream;

  @override
  Future<bool> setFullscreen(bool fullscreen) async {
    if (_isFullscreen == fullscreen) return true;
    // 先记录目标再等待系统：进入尚未完成时页面退出，也必须能发出退出请求。
    _isFullscreen = fullscreen;
    try {
      await _manager.ensureInitialized();
      await _manager.setFullScreen(fullscreen);
    } on PlatformException catch (error) {
      _isFullscreen = !fullscreen;
      AppLogger.log('WindowFullscreen', '切换失败 target=$fullscreen error=$error');
      return false;
    } on MissingPluginException catch (error) {
      _isFullscreen = !fullscreen;
      AppLogger.log('WindowFullscreen', '切换失败 target=$fullscreen error=$error');
      return false;
    }
    AppLogger.log('WindowFullscreen', '切换完成 fullscreen=$fullscreen');
    if (fullscreen) {
      HardwareKeyboard.instance.addHandler(_exitOnEscape);
    } else {
      HardwareKeyboard.instance.removeHandler(_exitOnEscape);
    }
    if (!_changes.isClosed) _changes.add(fullscreen);
    return true;
  }

  bool _exitOnEscape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    unawaited(setFullscreen(false));
    return true;
  }

  @override
  Future<void> dispose() async {
    HardwareKeyboard.instance.removeHandler(_exitOnEscape);
    await _changes.close();
  }
}

/// macOS 窗口全屏桥接。
class WindowFullscreenService implements WindowFullscreenController {
  WindowFullscreenService({MethodChannel channel = _defaultChannel})
    : _channel = channel {
    _channel.setMethodCallHandler(_handlePlatformCall);
  }

  static const _defaultChannel = MethodChannel('top.echo-loop/window');

  final MethodChannel _channel;
  final _changes = StreamController<bool>.broadcast(sync: true);

  @override
  Stream<bool> get changes => _changes.stream;

  @override
  Future<bool> setFullscreen(bool fullscreen) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return false;
    try {
      final ok = await _channel.invokeMethod<bool>('setFullscreen', {
        'fullscreen': fullscreen,
      });
      return ok ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  Future<dynamic> _handlePlatformCall(MethodCall call) async {
    if (call.method != 'fullscreenChanged') return null;
    final fullscreen = call.arguments;
    if (fullscreen is bool && !_changes.isClosed) {
      _changes.add(fullscreen);
    }
    return null;
  }

  @override
  Future<void> dispose() async {
    await _changes.close();
  }
}
