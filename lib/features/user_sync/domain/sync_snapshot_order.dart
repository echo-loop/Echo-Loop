import 'dart:convert';

/// 快照实体（LWW）的排序键，三个阶段的快照实体共用（契约 §2.1）。
///
/// 依次比较主排序键（数值，越大越新）、实体定义的次排序键（字符串，缺失视为最小）、
/// 规范化 JSON 次序键（字典序）。规范化 JSON 由内容唯一确定，所有端比较结果一致，
/// 因此任意两份内容不同的快照都能分出先后，不依赖到达顺序。
final class SyncSnapshotOrder implements Comparable<SyncSnapshotOrder> {
  SyncSnapshotOrder({
    required this.primary,
    this.secondary,
    required Map<String, Object?> payload,
  }) : canonical = canonicalSyncJson(payload);

  final int primary;
  final String? secondary;

  /// 快照内容的规范化 JSON（不含服务端版本等信封字段）。
  final String canonical;

  @override
  int compareTo(SyncSnapshotOrder other) {
    final byPrimary = primary.compareTo(other.primary);
    if (byPrimary != 0) return byPrimary;
    final bySecondary = _compareNullable(secondary, other.secondary);
    if (bySecondary != 0) return bySecondary;
    return canonical.compareTo(other.canonical);
  }

  bool isNewerThan(SyncSnapshotOrder other) => compareTo(other) > 0;

  /// 内容相同（规范化后一致），对应服务端的 noop。
  bool hasSameContent(SyncSnapshotOrder other) => canonical == other.canonical;

  static int _compareNullable(String? a, String? b) {
    if (a == b) return 0;
    if (a == null) return -1;
    if (b == null) return 1;
    return a.compareTo(b);
  }
}

/// 扁平对象的规范化 JSON：键按 UTF-16 码元升序排列、无空白，与服务端
/// `JSON.stringify`（键已排序）结果一致。值只允许字符串、整数、布尔与 null。
String canonicalSyncJson(Map<String, Object?> payload) {
  final keys = payload.keys.toList()..sort();
  return jsonEncode({for (final key in keys) key: _scalar(payload[key])});
}

Object? _scalar(Object? value) => switch (value) {
  null || String() || bool() || int() => value,
  _ => throw const FormatException('快照数据只允许扁平标量字段'),
};

/// 协议时间点：ISO-8601 UTC，精确到毫秒（契约 §2.2）。
String syncTimestamp(DateTime value) => DateTime.fromMillisecondsSinceEpoch(
  value.millisecondsSinceEpoch,
  isUtc: true,
).toIso8601String();

final _timestampPattern = RegExp(
  r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$',
);

/// 解析协议时间点；格式不符（非 UTC、非毫秒精度）时失败。
DateTime parseSyncTimestamp(Object? value) {
  if (value is! String || !_timestampPattern.hasMatch(value)) {
    throw const FormatException('同步时间格式无效');
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null || syncTimestamp(parsed) != value) {
    throw const FormatException('同步时间格式无效');
  }
  return parsed;
}
