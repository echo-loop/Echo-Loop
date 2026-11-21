import 'dart:convert';

import 'sync_json.dart';

enum InitialSyncStrategy { cloud, merge, local }

/// 首次选择在同一事务中与初始化操作一起持久化；存在即表示选择已完成，
/// 恢复时不重新弹窗，也不会覆盖选择后的新操作。
class InitialSyncPlan {
  const InitialSyncPlan({required this.strategy});

  final InitialSyncStrategy strategy;

  String encode() => jsonEncode({'strategy': strategy.name});

  /// 旧版本计划中的其它字段（目标集合、操作编号）已不再使用，读取时忽略。
  factory InitialSyncPlan.decode(String value) {
    final json = syncObject(jsonDecode(value));
    return InitialSyncPlan(
      strategy: switch (json['strategy']) {
        'cloud' => InitialSyncStrategy.cloud,
        'merge' => InitialSyncStrategy.merge,
        'local' => InitialSyncStrategy.local,
        _ => throw const FormatException('未知首次同步策略'),
      },
    );
  }
}
