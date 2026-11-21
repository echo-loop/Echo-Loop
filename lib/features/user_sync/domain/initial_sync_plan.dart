import 'dart:convert';

import 'sync_json.dart';

enum InitialSyncStrategy { cloud, merge, local }

/// 首次选择及其操作编号持久化；恢复时不重新弹窗或覆盖选择后的新操作。
class InitialSyncPlan {
  InitialSyncPlan({
    required this.strategy,
    required Set<String> target,
    required Set<int> mutationIds,
    Set<String>? retriedKeys,
  }) : target = Set.unmodifiable(target),
       mutationIds = Set.unmodifiable(mutationIds),
       retriedKeys = Set.unmodifiable(retriedKeys ?? {});

  final InitialSyncStrategy strategy;
  final Set<String> target;
  final Set<int> mutationIds;
  final Set<String> retriedKeys;

  String encode() => jsonEncode({
    'strategy': strategy.name,
    'target': target.toList(),
    'mutationIds': mutationIds.toList(),
    'retriedKeys': retriedKeys.toList(),
  });

  factory InitialSyncPlan.decode(String value) {
    final json = syncObject(jsonDecode(value));
    return InitialSyncPlan(
      strategy: switch (json['strategy']) {
        'cloud' => InitialSyncStrategy.cloud,
        'merge' => InitialSyncStrategy.merge,
        'local' => InitialSyncStrategy.local,
        _ => throw const FormatException('未知首次同步策略'),
      },
      target: syncList(json['target']).map(syncString).toSet(),
      mutationIds: syncList(json['mutationIds'])
          .map((id) => syncInteger(id, minimum: 1))
          .toSet(),
      retriedKeys: syncList(json['retriedKeys']).map(syncString).toSet(),
    );
  }
}
