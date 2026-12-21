import 'package:echo_loop/models/push_action.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('仅识别支持的点击行为', () {
    expect(PushAction.parse('open_paywall'), PushAction.openPaywall);
    expect(PushAction.parse('check_update'), PushAction.checkUpdate);
  });

  test('默认、缺失、未知或格式错误的指令只打开应用', () {
    for (final value in <Object?>[
      'open_app',
      null,
      '',
      'future_action',
      '/paywall',
      1,
      {'action': 'open_paywall'},
    ]) {
      expect(PushAction.parse(value), PushAction.openApp, reason: '$value');
    }
  });
}
