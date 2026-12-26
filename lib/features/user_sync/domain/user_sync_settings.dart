import 'dart:convert';

import 'audio_progress_payload.dart';
import 'cloud_drive_subscription_sync_handler.dart';
import 'favorite_review_sync_model.dart';
import 'favorite_sync_model.dart';
import 'study_time_sync_model.dart';

/// 用户可单独开关的同步内容。每类对应一组同步实体，开关只影响本类实体的拉取、
/// 投影和上传，同步核心与其它类别保持不变。
enum UserSyncCategory {
  /// 订阅的合集：社区共享合集、播客与网盘目录。
  collections({
    'collection_subscription',
    'podcast_subscription',
    cloudDriveSubscriptionEntityType,
  }),

  /// 收藏的句子、单词、意群及其复习进度。复习进度依赖云端存在对应收藏，因此归入收藏。
  favorites({
    favoriteSentenceEntityType,
    favoriteWordEntityType,
    favoriteSenseGroupEntityType,
    favoriteReviewEntityType,
  }),

  /// 共享合集、播客与网盘材料的学习进度、播放断点和阶段完成记录。
  learningProgress({audioProgressType, audioPositionType, audioCompletionType}),

  /// 每日与分阶段的学习时长及学习词数。
  studyTime({studyTimeDayEntityType, studyTimeStageDayEntityType});

  const UserSyncCategory(this.entityTypes);

  final Set<String> entityTypes;
}

/// 本机的多端同步设置（设备级，不随账号同步）。
///
/// [isEnabled] 是总开关，默认关闭；[categories] 是开启后参与同步的内容，默认全部开启。
/// 总开关关闭等同暂停：不拉取、不上传。收藏与合集的修改照常入队，学习时长与复习进度
/// 重新开启后由会话对账补传。
class UserSyncSettings {
  const UserSyncSettings({
    this.isEnabled = false,
    this.categories = defaultCategories,
  });

  /// 新设备默认同步全部类别；用户仍可在设置中单独关闭任意类别。
  static const defaultCategories = {
    UserSyncCategory.collections,
    UserSyncCategory.favorites,
    UserSyncCategory.learningProgress,
    UserSyncCategory.studyTime,
  };

  final bool isEnabled;
  final Set<UserSyncCategory> categories;

  /// 当前参与同步的实体类型。
  Set<String> get activeEntityTypes => {
    for (final category in categories) ...category.entityTypes,
  };

  UserSyncSettings copyWith({
    bool? isEnabled,
    Set<UserSyncCategory>? categories,
  }) => UserSyncSettings(
    isEnabled: isEnabled ?? this.isEnabled,
    categories: Set.unmodifiable(categories ?? this.categories),
  );

  String encode() => jsonEncode({
    'enabled': isEnabled,
    'categories': [for (final category in categories) category.name]..sort(),
  });

  /// 解析持久化的设置；未知类别（例如降级后的旧客户端）忽略，格式错误抛出。
  factory UserSyncSettings.decode(String value) {
    final json = jsonDecode(value);
    if (json is! Map<String, Object?> ||
        json['enabled'] is! bool ||
        json['categories'] is! List<Object?>) {
      throw const FormatException('多端同步设置格式无效');
    }
    final names = {
      for (final category in UserSyncCategory.values) category.name: category,
    };
    return UserSyncSettings(
      isEnabled: json['enabled']! as bool,
      categories: Set.unmodifiable({
        for (final name in json['categories']! as List<Object?>)
          if (names[name] case final category?) category,
      }),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is UserSyncSettings &&
      other.isEnabled == isEnabled &&
      other.categories.length == categories.length &&
      other.categories.containsAll(categories);

  @override
  int get hashCode => Object.hash(
    isEnabled,
    Object.hashAllUnordered(categories.map((category) => category.index)),
  );
}
