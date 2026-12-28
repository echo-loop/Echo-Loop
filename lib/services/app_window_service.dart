import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:window_manager/window_manager.dart';

import 'app_logger.dart';

/// 提供应用窗口的跨桌面平台激活能力。
abstract interface class AppWindowActivator {
  /// 初始化桌面窗口控制插件，并设置窗口最小尺寸。
  Future<void> initialize();

  /// 恢复、显示并聚焦应用主窗口。
  Future<void> activate();
}

/// 使用 [window_manager] 激活桌面应用窗口。
class WindowManagerAppWindowActivator implements AppWindowActivator {
  /// 窗口最小尺寸（逻辑像素），避免内容过窄导致布局混乱。
  /// 由 window_manager 统一设置：它会按 devicePixelRatio 换算物理像素；
  /// Windows 原生层的 WM_GETMINMAXINFO 会被该插件截获，原生设置不会生效。
  static const Size _minimumWindowSize = Size(400, 600);

  bool _initialized = false;

  bool get _isDesktop {
    if (kIsWeb) return false;
    return switch (defaultTargetPlatform) {
      TargetPlatform.linux ||
      TargetPlatform.macOS ||
      TargetPlatform.windows => true,
      TargetPlatform.android ||
      TargetPlatform.fuchsia ||
      TargetPlatform.iOS => false,
    };
  }

  @override
  Future<void> initialize() async {
    if (!_isDesktop || _initialized) return;
    try {
      await windowManager.ensureInitialized();
      _initialized = true;
      await windowManager.setMinimumSize(_minimumWindowSize);
    } catch (error, stackTrace) {
      AppLogger.log(
        'AppWindow',
        'Window manager initialization failed: error=$error '
            'stack=$stackTrace',
      );
    }
  }

  @override
  Future<void> activate() async {
    if (!_isDesktop) return;
    await initialize();
    if (!_initialized) return;

    await windowManager.restore();
    await windowManager.show();
    await windowManager.focus();
  }
}
