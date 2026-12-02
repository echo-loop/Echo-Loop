/// 备份清单（对应 ZIP 内 manifest.json）
///
/// 记录备份的元数据，用于导入前验证和预览。
class BackupManifest {
  /// 当前应用生成的备份格式版本。v4 起只包含本地合集数据，不再兼容 v3 及更早的全库备份。
  static const currentVersion = 4;

  /// 备份格式版本。
  final int version;

  /// 创建备份时的 App 版本号
  final String appVersion;

  /// 数据库 schema 版本；恢复要求与当前应用一致。
  final int schemaVersion;

  /// 备份创建时间
  final DateTime createdAt;

  /// 平台标识（ios / macos / android）
  final String platform;

  /// 数据库文件 SHA256 校验值
  final String dbSha256;

  /// 媒体文件数量
  final int mediaFileCount;

  /// 备份总大小（字节）
  final int totalSizeBytes;

  const BackupManifest({
    required this.version,
    required this.appVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.platform,
    required this.dbSha256,
    required this.mediaFileCount,
    required this.totalSizeBytes,
  });

  /// 从 JSON Map 反序列化
  factory BackupManifest.fromJson(Map<String, Object?> json) {
    return BackupManifest(
      version: _requiredInt(json, 'version'),
      appVersion: _requiredString(json, 'appVersion'),
      schemaVersion: _requiredInt(json, 'schemaVersion'),
      createdAt: DateTime.parse(_requiredString(json, 'createdAt')),
      platform: _requiredString(json, 'platform'),
      dbSha256: _requiredString(json, 'dbSha256'),
      mediaFileCount: _requiredInt(json, 'mediaFileCount'),
      totalSizeBytes: _requiredInt(json, 'totalSizeBytes'),
    );
  }

  /// 序列化为 JSON Map
  Map<String, Object?> toJson() {
    return {
      'version': version,
      'appVersion': appVersion,
      'schemaVersion': schemaVersion,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'platform': platform,
      'dbSha256': dbSha256,
      'mediaFileCount': mediaFileCount,
      'totalSizeBytes': totalSizeBytes,
    };
  }

  /// 格式化总大小为人类可读字符串
  String get formattedSize {
    if (totalSizeBytes < 1024) return '$totalSizeBytes B';
    if (totalSizeBytes < 1024 * 1024) {
      return '${(totalSizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    if (totalSizeBytes < 1024 * 1024 * 1024) {
      return '${(totalSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(totalSizeBytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
  }
}

int _requiredInt(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is int) return value;
  throw FormatException('Invalid backup manifest field: $key');
}

String _requiredString(Map<String, Object?> json, String key) {
  final value = json[key];
  if (value is String) return value;
  throw FormatException('Invalid backup manifest field: $key');
}
