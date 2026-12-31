import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'app_logger.dart';

const _channel = MethodChannel('top.echo-loop/input_source');

/// 正在要求英文输入的输入区数量。
///
/// 切换输入区时，新输入区获得焦点的通知可能早于旧输入区失去焦点，按数量判断才不会误恢复。
int _englishRequestCount = 0;

/// 要求使用英文键盘布局，并记住原来的输入法；须与 [releaseEnglishInputSource] 成对调用。
///
/// 仅 macOS 有实现：移动端由键盘类型决定输入语言，见使用方的键盘配置。
Future<void> requestEnglishInputSource() async {
  _englishRequestCount++;
  if (_englishRequestCount == 1) await _invoke('activateEnglish');
}

/// 不再要求英文；没有其他输入区需要时恢复原来的输入法，期间用户自行切换过则不改动。
Future<void> releaseEnglishInputSource() async {
  _englishRequestCount--;
  if (_englishRequestCount == 0) await _invoke('restore');
}

Future<void> _invoke(String method) async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) return;
  try {
    final isSwitched = await _channel.invokeMethod<bool>(method);
    AppLogger.log('InputSource', 'event=$method switched=$isSwitched');
  } on PlatformException catch (error) {
    // 切换失败只影响便利性，用户仍可手动切换。
    AppLogger.log('InputSource', 'event=$method failed error=$error');
  } on MissingPluginException catch (error) {
    AppLogger.log('InputSource', 'event=$method failed error=$error');
  }
}
