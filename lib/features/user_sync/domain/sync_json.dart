import 'dart:convert';

/// 与服务端 JavaScript 安全整数范围保持一致。
const maxSyncInteger = 9007199254740991;

Map<String, Object?> syncObject(Object? value) {
  if (value is! Map<String, Object?>) {
    throw const FormatException('同步数据必须是 JSON 对象');
  }
  return value;
}

int syncInteger(Object? value, {int minimum = 0}) {
  if (value is! int || value < minimum || value > maxSyncInteger) {
    throw const FormatException('同步整数超出协议范围');
  }
  return value;
}

int? syncNullableInteger(
  Map<String, Object?> json,
  String key, {
  int minimum = 0,
}) {
  requireSyncField(json, key);
  final value = json[key];
  return value == null ? null : syncInteger(value, minimum: minimum);
}

String syncString(Object? value, {int? maxLength}) {
  if (value is! String ||
      value.isEmpty ||
      (maxLength != null && value.length > maxLength)) {
    throw const FormatException('同步字符串字段无效');
  }
  return value;
}

const maxNaturalKeyBytes = 2048;

/// 按 UTF-8 字节限制键长（上限 [maxNaturalKeyBytes]）的实体：播客与网盘订阅、学习进度实体
/// （契约 §2.3）。收藏复习的键由收藏键加前缀组成，可能超过旧实体的 256 字符上限。
const _byteLimitedKeyEntityTypes = {
  'podcast_subscription',
  'cloud_drive_subscription',
  'favorite_review',
  'study_time_day',
  'study_time_stage_day',
};

String syncNaturalKey(Object? value, String entityType) {
  if (!_byteLimitedKeyEntityTypes.contains(entityType)) {
    return syncString(value, maxLength: 256);
  }
  final key = syncString(value);
  if (utf8.encode(key).length > maxNaturalKeyBytes) {
    throw const FormatException('同步自然键超出协议范围');
  }
  return key;
}

String? syncNullableString(Map<String, Object?> json, String key) {
  requireSyncField(json, key);
  return json[key] == null ? null : syncString(json[key]);
}

bool syncBoolean(Object? value) {
  if (value is! bool) throw const FormatException('同步布尔字段无效');
  return value;
}

List<Object?> syncList(Object? value) {
  if (value is! List<Object?>) throw const FormatException('同步数组字段无效');
  return value;
}

void requireSyncField(Map<String, Object?> json, String key) {
  if (!json.containsKey(key)) throw FormatException('同步响应缺少字段 $key');
}

String syncClientId(Object? value) {
  final id = syncString(value, maxLength: 128);
  if (!RegExp(r'^[A-Za-z0-9._:-]+$').hasMatch(id)) {
    throw const FormatException('同步 Client ID 无效');
  }
  return id;
}

/// 复制并冻结 JSON，调用方修改原 Map 时不能改变已经入队或准备发送的操作。
Map<String, Object?> freezeSyncObject(Object? value) {
  return Map<String, Object?>.unmodifiable(
    syncObject(value).map((key, item) => MapEntry(key, _freezeJson(item))),
  );
}

Object? _freezeJson(Object? value) {
  return switch (value) {
    null || String() || bool() => value,
    int() => syncIntegerSigned(value),
    double() when value.isFinite => value,
    Map<String, Object?>() => freezeSyncObject(value),
    List<Object?>() => List<Object?>.unmodifiable(value.map(_freezeJson)),
    _ => throw const FormatException('同步业务数据包含非 JSON 值'),
  };
}

int syncIntegerSigned(int value) {
  if (value < -maxSyncInteger || value > maxSyncInteger) {
    throw const FormatException('同步业务数据整数超出安全范围');
  }
  return value;
}
