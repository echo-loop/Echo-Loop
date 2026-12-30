import 'package:flutter/widgets.dart';

import '../../../theme/app_theme.dart';

/// 英语水平相关弹窗共用的尺寸：窄屏只留边距，宽屏随窗口变宽到上限。
abstract final class LevelDialogLayout {
  static const insetPadding = EdgeInsets.all(AppSpacing.m);

  /// 内容的期望宽度；窗口放不下时由弹窗按可用宽度收窄。
  static const contentWidth = 672.0;
}
