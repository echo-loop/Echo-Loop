/// 听写输入框的英文键盘设置。
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';

import '../../../services/keyboard_input_source.dart';

/// 提示 Android 输入法使用英文，是否采纳由输入法决定。
const List<Locale> kEnglishHintLocales = [Locale('en')];

/// 听写输入框的键盘类型与联想开关。目标是默认英文，且不联想出答案。
///
/// - Android：关闭联想会把输入框标记为“可见密码”，部分输入法因此弹出安全键盘并禁止
///   截屏；改用邮箱键盘，输入法会默认切到英文且通常不联想。
/// - iOS：Flutter 把 visiblePassword 映射为仅限 ASCII 的键盘，内容不会被遮盖。
/// - 桌面端：键盘类型不影响输入法，由 [EnglishInputScope] 切换。
({TextInputType keyboardType, bool enableSuggestions})
get englishKeyboardConfig => switch (defaultTargetPlatform) {
  TargetPlatform.android => (
    keyboardType: TextInputType.emailAddress,
    enableSuggestions: true,
  ),
  TargetPlatform.iOS => (
    keyboardType: TextInputType.visiblePassword,
    enableSuggestions: false,
  ),
  _ => (keyboardType: TextInputType.text, enableSuggestions: false),
};

/// 其中的输入框获得焦点时切到英文输入，全部失去焦点后恢复原来的输入法。
class EnglishInputScope extends StatefulWidget {
  const EnglishInputScope({super.key, required this.child});

  final Widget child;

  @override
  State<EnglishInputScope> createState() => _EnglishInputScopeState();
}

class _EnglishInputScopeState extends State<EnglishInputScope> {
  bool _isActive = false;

  void _setActive(bool isActive) {
    if (_isActive == isActive) return;
    _isActive = isActive;
    unawaited(
      isActive ? requestEnglishInputSource() : releaseEnglishInputSource(),
    );
  }

  @override
  void dispose() {
    _setActive(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onFocusChange: _setActive,
    child: widget.child,
  );
}
