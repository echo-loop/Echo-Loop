import 'package:flutter_test/flutter_test.dart';

/// 让锁屏封面资源读取失败，`prepareArtwork` 因此不会写文件。
///
/// 媒体引擎在后台准备封面且不等待完成；测试若把应用数据目录指向临时目录，
/// 清理目录时可能与封面写入并发，导致目录非空而删除失败。
/// 会拦截全部 asset 读取，只用于不渲染界面的测试。
void disableNowPlayingArtwork() {
  TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger
      .setMockMessageHandler('flutter/assets', (_) async => null);
}
