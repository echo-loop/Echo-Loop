enum PushAction {
  openApp,
  openPaywall,
  checkUpdate;

  // 系统已将应用带到前台。旧通知、未知指令和异常数据都保留当前页面。
  static PushAction parse(Object? value) => switch (value) {
    'open_paywall' => openPaywall,
    'check_update' => checkUpdate,
    _ => openApp,
  };
}
