import '../features/community_collections/models/community_collection_models.dart';

/// 合集来源。
///
/// 决定 UI（社区 badge、菜单裁剪）与业务流程（enroll / remove / sync）。
/// 字段值对齐 Drift `collections.source` 列的字符串。
enum CollectionSource {
  /// 用户在本地自建的合集
  local,

  /// 从后端加入的社区合集（需要 sync、按需下载媒体、移除时彻底清空）
  community,

  /// 用户订阅的 Podcast RSS 合集（本机私有，不同步后端）
  podcast,
  cloudDrive;

  /// 反序列化辅助；未知字符串回退到 [local] 避免炸。
  static CollectionSource fromString(String? raw) {
    return switch (raw) {
      'community' => CollectionSource.community,
      'official' => CollectionSource.community,
      'cloudDrive' => CollectionSource.cloudDrive,
      'podcast' => CollectionSource.podcast,
      _ => CollectionSource.local,
    };
  }

  String get storageValue => switch (this) {
    CollectionSource.local => 'local',
    CollectionSource.community => 'community',
    CollectionSource.cloudDrive => 'cloudDrive',
    CollectionSource.podcast => 'podcast',
  };
}

/// 合集内文件的排序来源。只有自建合集支持手动排序，其它来源恒为 [automatic]。
enum CollectionItemOrderMode {
  /// 使用全局排序方式，从未手动排过序
  automatic,

  /// 正在使用手动顺序
  manual,

  /// 有手动顺序，但当前改用全局排序方式；再次选择手动排序时恢复
  manualInactive;

  /// 未知值回退到 [automatic]，此时仍可正常展示列表。
  static CollectionItemOrderMode fromString(String raw) =>
      values.asNameMap()[raw] ?? automatic;
}

/// 用完整的目录身份区分不同服务商或账号下的同名目录。
typedef CloudFolder = ({String provider, String accountId, String path});

/// 合集数据模型
///
/// audioItemIds 已移至 Drift junction 表（`collection_audio_items`）。
///
/// 社区合集字段（source=community 时有效）：
/// - [remoteId]：后端 collection.id（UUID）
/// - [coverUrl] / [description]：后端 detail 返回的元信息
/// - [coverUrlChina]：后端提供的中国 CDN 封面镜像地址
/// - [deprecatedAt]：后端下架后的本地标记时间
/// - [communityContentPending]：订阅后资料尚未补全，资料状态由同步层决定
///
/// 本地与网盘合集字段：
/// - [localCoverPath]：用户自定义封面，相对应用数据目录的路径
///
/// 网盘订阅使用 [cloudFolder]，与播客共用最后刷新时间与错误字段。
/// Podcast 合集字段（source=podcast 时有效）：
/// - [podcastInputUrl]：用户输入的原始 URL（Apple Podcasts 或 RSS 直链）
/// - [podcastFeedUrl]：解析后的 RSS Feed URL
/// - [podcastMetaJson]：Feed 元信息 JSON（title/author/imageUrl/description）
/// - [podcastLastRefreshedAt]：最后一次刷新时间
/// - [podcastLastRefreshError]：最后一次刷新错误
class Collection {
  final String id;
  final String name;
  final DateTime createdDate;
  final DateTime updatedAt;
  final bool isPinned;

  /// 合集来源；默认 [CollectionSource.local] 兼容老数据
  final CollectionSource source;

  /// 社区合集在后端的 UUID；source=local/podcast 时为 null
  final String? remoteId;

  /// 合集封面图；社区合集从后端获取；podcast 合集从 feed imageUrl 获取
  final String? coverUrl;

  /// 社区合集封面图的中国 CDN 镜像地址。
  final String? coverUrlChina;

  /// 合集描述；社区合集从后端获取；podcast 合集从 feed description 获取
  final String? description;

  /// 社区合集发布者昵称；旧数据中可能为空。
  final String? authorNickname;

  /// 社区合集发布日期；历史本地副本可能为空。
  final DateTime? publishedAt;

  /// 社区合集关键词汇量与难度区间。
  /// 只读映射：由同步层写入数据库，`_upsertCollection` 不回写这两个字段。
  final int? vocabularyCount;
  final DifficultyRange? difficultyRange;

  /// 社区合集被标记下架的时间；非 null 时 UI 置灰，sync 不再请求
  final DateTime? deprecatedAt;

  /// 社区订阅资料尚未补全（订阅后立即展示，封面与文件在后台补全）。
  /// 只读映射：由同步层写入数据库，本模型的 `copyWith` 或 `_upsertCollection` 不回写该字段。
  final bool communityContentPending;

  /// 合集内文件的排序来源。
  /// 只读映射：由 `CollectionDao.saveItemOrder` 写入，`_upsertCollection` 不回写该字段。
  final CollectionItemOrderMode itemOrderMode;

  /// 本地合集自定义封面（相对应用数据目录）；未设置时为 null，显示首字母占位。
  final String? localCoverPath;

  // ── Podcast 字段 ──────────────────────────────────────────────────────

  /// 用户输入的原始 URL（Apple Podcasts 链接或直接 RSS 链接）
  final String? podcastInputUrl;

  final CloudFolder? cloudFolder;

  /// 解析后的 RSS Feed URL
  final String? podcastFeedUrl;

  /// Feed 元信息 JSON（title / author / imageUrl / description 等）
  final String? podcastMetaJson;

  /// 最后一次刷新的时间；成功/失败都会更新，用于 10 分钟节流和 UI 展示
  final DateTime? podcastLastRefreshedAt;

  /// 最后一次刷新错误；成功刷新后清空
  final String? podcastLastRefreshError;

  Collection({
    required this.id,
    required this.name,
    required this.createdDate,
    DateTime? updatedAt,
    this.isPinned = false,
    this.source = CollectionSource.local,
    this.remoteId,
    this.coverUrl,
    this.coverUrlChina,
    this.description,
    this.authorNickname,
    this.publishedAt,
    this.vocabularyCount,
    this.difficultyRange,
    this.deprecatedAt,
    this.communityContentPending = false,
    this.itemOrderMode = CollectionItemOrderMode.automatic,
    this.localCoverPath,
    this.podcastInputUrl,
    this.cloudFolder,
    this.podcastFeedUrl,
    this.podcastMetaJson,
    this.podcastLastRefreshedAt,
    this.podcastLastRefreshError,
  }) : updatedAt = updatedAt ?? createdDate;

  /// 方便判断：是否为用户自建的本地合集。
  bool get isLocal => source == CollectionSource.local;

  /// 方便判断：是否为社区合集。
  bool get isCommunity => source == CollectionSource.community;

  /// 网盘和播客共享按需下载、刷新与退订行为。
  bool get isCloudDrive => source == CollectionSource.cloudDrive;
  bool get canEditCover => isLocal || isCloudDrive;
  bool get isSubscription => isPodcast || isCloudDrive;
  bool get isPodcast => source == CollectionSource.podcast;

  /// 方便判断：社区合集是否已下架
  bool get isDeprecated => deprecatedAt != null;

  /// 方便判断：播客最近一次刷新是否失败（错误文本非空）
  bool get hasPodcastRefreshError =>
      podcastLastRefreshError?.trim().isNotEmpty == true;

  /// 方便判断：播客 Feed 元信息是否已加载。订阅时只有列表里的标题与封面，
  /// 首次拉取成功后才写入元信息。
  bool get hasPodcastFeedMeta => podcastMetaJson != null;

  static const syncedPodcastPlaceholderName = 'Podcast';

  /// 社区订阅没有发现页元数据时（例如其它设备 Pull 带来的订阅）使用的占位名。
  static const syncedCommunityPlaceholderName = 'Shared collection';

  /// 名称仍是占位的云端订阅只供补全任务读取，资料齐备后再展示卡片。
  /// 用户在发现页主动加入的订阅已有名称与封面，立即展示；音频列表补全中由卡片的加载状态表达。
  bool get isAwaitingLibraryContent =>
      (isCommunity &&
          communityContentPending &&
          name == syncedCommunityPlaceholderName) ||
      (isPodcast &&
          !hasPodcastFeedMeta &&
          name == syncedPodcastPlaceholderName);

  /// 用于 SP → Drift 迁移时读取旧格式的 JSON
  factory Collection.fromJson(Map<String, dynamic> json) => Collection(
    id: json['id'],
    name: json['name'],
    createdDate: DateTime.parse(json['createdDate']),
    updatedAt: json['updatedAt'] != null
        ? DateTime.parse(json['updatedAt'] as String)
        : DateTime.parse(json['createdDate']),
    isPinned: json['isPinned'] ?? json['isStarred'] ?? false,
    source: CollectionSource.fromString(json['source'] as String?),
    remoteId: json['remoteId'] as String?,
    coverUrl: json['coverUrl'] as String?,
    coverUrlChina: switch (json['coverUrlChina']) {
      final String url => url,
      _ => null,
    },
    description: json['description'] as String?,
    authorNickname: switch (json['authorNickname']) {
      final String nickname => nickname,
      _ => null,
    },
    publishedAt: switch (json['publishedAt']) {
      final String value => DateTime.tryParse(value),
      _ => null,
    },
    deprecatedAt: json['deprecatedAt'] != null
        ? DateTime.parse(json['deprecatedAt'] as String)
        : null,
    podcastInputUrl: json['podcastInputUrl'] as String?,
    podcastFeedUrl: json['podcastFeedUrl'] as String?,
    podcastMetaJson: json['podcastMetaJson'] as String?,
    podcastLastRefreshedAt: json['podcastLastRefreshedAt'] != null
        ? DateTime.parse(json['podcastLastRefreshedAt'] as String)
        : null,
    podcastLastRefreshError: json['podcastLastRefreshError'] as String?,
  );

  /// 从旧 JSON 中提取 audioItemIds（仅迁移用）
  static List<String> audioItemIdsFromJson(Map<String, dynamic> json) {
    return List<String>.from(json['audioItemIds'] ?? []);
  }

  Collection copyWith({
    String? id,
    String? name,
    DateTime? createdDate,
    DateTime? updatedAt,
    bool? isPinned,
    CollectionSource? source,
    String? remoteId,
    String? coverUrl,
    String? coverUrlChina,
    String? description,
    String? authorNickname,
    DateTime? publishedAt,
    DateTime? deprecatedAt,
    bool? communityContentPending,
    CollectionItemOrderMode? itemOrderMode,
    String? localCoverPath,
    bool clearLocalCoverPath = false,
    String? podcastInputUrl,
    CloudFolder? cloudFolder,
    String? podcastFeedUrl,
    String? podcastMetaJson,
    DateTime? podcastLastRefreshedAt,
    String? podcastLastRefreshError,
    bool clearPodcastLastRefreshError = false,
  }) {
    return Collection(
      id: id ?? this.id,
      name: name ?? this.name,
      createdDate: createdDate ?? this.createdDate,
      updatedAt: updatedAt ?? this.updatedAt,
      isPinned: isPinned ?? this.isPinned,
      source: source ?? this.source,
      remoteId: remoteId ?? this.remoteId,
      coverUrl: coverUrl ?? this.coverUrl,
      coverUrlChina: coverUrlChina ?? this.coverUrlChina,
      description: description ?? this.description,
      authorNickname: authorNickname ?? this.authorNickname,
      publishedAt: publishedAt ?? this.publishedAt,
      vocabularyCount: vocabularyCount,
      difficultyRange: difficultyRange,
      deprecatedAt: deprecatedAt ?? this.deprecatedAt,
      communityContentPending:
          communityContentPending ?? this.communityContentPending,
      itemOrderMode: itemOrderMode ?? this.itemOrderMode,
      localCoverPath: clearLocalCoverPath
          ? null
          : localCoverPath ?? this.localCoverPath,
      podcastInputUrl: podcastInputUrl ?? this.podcastInputUrl,
      cloudFolder: cloudFolder ?? this.cloudFolder,
      podcastFeedUrl: podcastFeedUrl ?? this.podcastFeedUrl,
      podcastMetaJson: podcastMetaJson ?? this.podcastMetaJson,
      podcastLastRefreshedAt:
          podcastLastRefreshedAt ?? this.podcastLastRefreshedAt,
      podcastLastRefreshError: clearPodcastLastRefreshError
          ? null
          : podcastLastRefreshError ?? this.podcastLastRefreshError,
    );
  }
}
