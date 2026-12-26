import 'dart:convert';

import 'favorite_review_sync_model.dart';
import 'favorite_sync_model.dart';
import 'sync_json.dart';

enum InitialSyncStrategy { cloud, merge, local }

const _legacyInitialSyncEntityTypes = {'collection_subscription'};

/// 计划未记录音频来源时，基线由只支持这些来源的旧版本建立。
const _legacyAudioSources = {'community', 'podcast'};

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
    this.audioSources = syncedAudioSources,
    this.recordsPausedFavorites = true,
  });

  /// 首次同步已完成但未保存计划的旧版本，按当时唯一的合集实体与来源补建。
  static const legacy = InitialSyncPlan(
    strategy: InitialSyncStrategy.merge,
    audioSources: _legacyAudioSources,
    recordsPausedFavorites: false,
  );

  final InitialSyncStrategy strategy;
  final Set<String> entityTypes;

  /// 建立本机基线时向服务端声明的音频来源。
  final Set<String> audioSources;

  /// 同步暂停或退出登录期间的收藏改动是否已逐条记录为待传操作。旧版本不记录，
  /// 升级后补记一次并置为真，之后不再从本机现状推断用户是否取消过收藏。
  final bool recordsPausedFavorites;

  /// 基线是否完整包含本版本支持的来源。旧版本拉取时服务端没有完整下发新来源的记录，
  /// 而共享 Cursor 已越过它们，必须重新 Bootstrap 才能取得。
  bool get coversAudioSources => audioSources.containsAll(syncedAudioSources);

  /// 基线将以本版本支持的来源重建。
  InitialSyncPlan withCurrentAudioSources() => InitialSyncPlan(
    strategy: strategy,
    entityTypes: entityTypes,
    recordsPausedFavorites: recordsPausedFavorites,
  );

  /// 旧版本未记录的收藏改动已补记。
  InitialSyncPlan withPausedFavoritesRecorded() => InitialSyncPlan(
    strategy: strategy,
    entityTypes: entityTypes,
    audioSources: audioSources,
  );

  InitialSyncPlan includeEntities(Iterable<String> entityTypes) =>
      InitialSyncPlan(
        strategy: strategy,
        entityTypes: Set.unmodifiable({...this.entityTypes, ...entityTypes}),
        audioSources: audioSources,
        recordsPausedFavorites: recordsPausedFavorites,
      );

  /// 用户关闭某类同步时移出计划；重新开启时按新增实体补录。
  InitialSyncPlan excludeEntities(Iterable<String> entityTypes) =>
      InitialSyncPlan(
        strategy: strategy,
        entityTypes: Set.unmodifiable(
          this.entityTypes.difference(entityTypes.toSet()),
        ),
        audioSources: audioSources,
        recordsPausedFavorites: recordsPausedFavorites,
      );

  String encode() {
    final entityTypes = this.entityTypes.toList()..sort();
    final audioSources = this.audioSources.toList()..sort();
    return jsonEncode({
      'strategy': strategy.name,
      'entityTypes': entityTypes,
      'audioSources': audioSources,
      'recordsPausedFavorites': recordsPausedFavorites,
    });
  }

  /// 旧计划未记录实体清单，按当时唯一支持的社区订阅实体读取。
  factory InitialSyncPlan.decode(String value) {
    final json = syncObject(jsonDecode(value));
    Set<String> names(String field, Set<String> legacy) =>
        switch (json[field]) {
          null => legacy,
          List<Object?> values => {
            for (final value in values) syncString(value),
          },
          _ => throw FormatException('首次同步计划字段无效：$field'),
        };
    return InitialSyncPlan(
      strategy: switch (json['strategy']) {
        'cloud' => InitialSyncStrategy.cloud,
        'merge' => InitialSyncStrategy.merge,
        'local' => InitialSyncStrategy.local,
        _ => throw const FormatException('未知首次同步策略'),
      },
      entityTypes: Set.unmodifiable(
        names('entityTypes', _legacyInitialSyncEntityTypes),
      ),
      audioSources: Set.unmodifiable(
        names('audioSources', _legacyAudioSources),
      ),
      recordsPausedFavorites: switch (json['recordsPausedFavorites']) {
        null => false,
        final bool value => value,
        _ => throw const FormatException('首次同步计划字段无效：recordsPausedFavorites'),
      },
    );
  }
}
