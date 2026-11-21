import 'support/user_sync_device_scenarios.dart';

/// 多设备同步场景的无界面入口，便于快速回归；数据库和同步服务在 `runAsync`
/// 中按真实时间执行。macOS 原生入口见 `integration_test/user_sync_test.dart`。
void main() {
  userSyncDeviceScenarios();
}
