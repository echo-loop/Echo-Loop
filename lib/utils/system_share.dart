/// 系统分享面板的平台可用性。
library;

import 'package:flutter/foundation.dart';

/// 当前平台能否用系统分享面板发送文件。
///
/// Windows 的分享面板由系统进程承载，会在没有任何返回的情况下崩溃，用户点击后毫无反应，
/// 因此 Windows 只提供“另存为”。
bool get isSystemFileShareSupported =>
    kIsWeb || defaultTargetPlatform != TargetPlatform.windows;
