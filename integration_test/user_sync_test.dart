/// 用户同步多设备原生集成测试：真实 Drift、真实同步服务与界面、模拟服务端，
/// 通过结构化日志核对关键事件。不访问真实数据库或后端。
library;

import 'helpers/test_main_setup.dart';
import '../test/features/user_sync/support/favorite_review_sync_scenarios.dart';
import '../test/features/user_sync/support/study_time_sync_scenarios.dart';
import '../test/features/user_sync/support/user_sync_device_scenarios.dart';

void main() {
  setupIntegrationTestBinding();
  registerCommonSetUpAll();
  userSyncDeviceScenarios();
  favoriteReviewSyncScenarios();
  studyTimeSyncScenarios();
}
