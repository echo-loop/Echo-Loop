import 'dart:convert';

import 'favorite_review_sync_model.dart';
import 'sync_json.dart';

enum InitialSyncStrategy { cloud, merge, local }

const _legacyInitialSyncEntityTypes = {'collection_subscription'};

/// 首次选择和补录都必须先创建收藏，复习快照才能引用它。
List<String> initialSyncOrder(Iterable<String> entityTypes) {
  final ordered = entityTypes.toList()..sort();
  if (ordered.remove(favoriteReviewEntityType)) {
    ordered.add(favoriteReviewEntityType);
  }
  return ordered;
}

/// 按同一实体的本机与云端键计算首次同步目标。
Set<String> initialSubscriptionTarget(
  InitialSyncStrategy strategy,
  Set<String> local,
  Set<String> cloud,
) => switch (strategy) {
  InitialSyncStrategy.cloud => cloud,
  InitialSyncStrategy.merge => {...local, ...cloud},
  InitialSyncStrategy.local => local,
};

/// 首次选择在同一事务中与初始化操作一起持久化；存在即表示选择已完成，
/// 恢复时不重新弹窗，也不会覆盖选择后的新操作。
class InitialSyncPlan {
  const InitialSyncPlan({
    required this.strategy,
    this.entityTypes = _legacyInitialSyncEntityTypes,
  });

  final InitialSyncStrategy strategy;
  final Set<String> entityTypes;

  InitialSyncPlan includeEntities(Iterable<String> entityTypes) =>
      InitialSyncPlan(
        strategy: strategy,
        entityTypes: Set.unmodifiable({...this.entityTypes, ...entityTypes}),
      );

  /// 用户关闭某类同步时移出计划；重新开启时按新增实体补录。
  InitialSyncPlan excludeEntities(Iterable<String> entityTypes) =>
      InitialSyncPlan(
        strategy: strategy,
        entityTypes: Set.unmodifiable(
          this.entityTypes.difference(entityTypes.toSet()),
        ),
      );

  String encode() {
    final entityTypes = this.entityTypes.toList()..sort();
    return jsonEncode({'strategy': strategy.name, 'entityTypes': entityTypes});
  }

  /// 旧计划未记录实体清单，按当时唯一支持的社区订阅实体读取。
  factory InitialSyncPlan.decode(String value) {
    final json = syncObject(jsonDecode(value));
    final entityTypes = switch (json['entityTypes']) {
      null => _legacyInitialSyncEntityTypes,
      List<Object?> values => {for (final value in values) syncString(value)},
      _ => throw const FormatException('首次同步计划实体清单无效'),
    };
    return InitialSyncPlan(
      strategy: switch (json['strategy']) {
        'cloud' => InitialSyncStrategy.cloud,
        'merge' => InitialSyncStrategy.merge,
        'local' => InitialSyncStrategy.local,
        _ => throw const FormatException('未知首次同步策略'),
      },
      entityTypes: Set.unmodifiable(entityTypes),
    );
  }
}
