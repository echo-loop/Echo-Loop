import 'dart:convert';

import 'favorite_sync_model.dart';
import 'sync_json.dart';
import 'sync_snapshot_order.dart';

/// 收藏复习进度的同步实体（契约 §4.1、§4.2）。纯 Dart，不依赖 Drift 或 Flutter。
const favoriteReviewEntityType = 'favorite_review';
const favoriteReviewEventEntityType = 'favorite_review_event';

/// 收藏复习的两个实体总是一起纳入首次计划与补录。
const favoriteReviewEntityTypes = [
  favoriteReviewEntityType,
  favoriteReviewEventEntityType,
];

bool isFavoriteReviewEntityType(String entityType) =>
    entityType == favoriteReviewEntityType ||
    entityType == favoriteReviewEventEntityType;

/// 收藏在服务端不存在时快照被拒绝的原因码（按 rejected 处理，不重试）。
const favoriteNotFoundCode = 'FAVORITE_NOT_FOUND';

/// 与服务端一致：调度模型状态 JSON 的上限（16 KiB，按 UTF-8 字节计）。
const favoriteReviewModelStateMaxBytes = 16 * 1024;

/// 与服务端一致：作答耗时上限（24 小时）。
const favoriteReviewMaxResponseTimeMs = 24 * 60 * 60 * 1000;

const _maxIdentifierLength = 128;
const _phases = {'newItem', 'learning', 'review', 'relearning'};
const _ratings = {'again', 'hard', 'good', 'easy'};

/// 复习对应的收藏类别；协议名与收藏实体一一对应。
enum FavoriteReviewKind {
  sentence('sentence', favoriteSentenceEntityType),
  word('word', favoriteWordEntityType),
  senseGroup('sense_group', favoriteSenseGroupEntityType);

  const FavoriteReviewKind(this.wireName, this.favoriteEntityType);

  final String wireName;

  /// 对应的收藏实体类型，自然键即 `favoriteKey`。
  final String favoriteEntityType;

  static FavoriteReviewKind decode(Object? value) {
    for (final kind in values) {
      if (kind.wireName == value) return kind;
    }
    throw const FormatException('未知收藏复习类别');
  }

  static FavoriteReviewKind ofFavoriteEntityType(String entityType) {
    for (final kind in values) {
      if (kind.favoriteEntityType == entityType) return kind;
    }
    throw const FormatException('未知收藏实体类型');
  }
}

/// 一条收藏的复习身份：类别加收藏自然键（句子为记忆主体 UUID，词与意群为文字）。
final class FavoriteReviewSubject {
  FavoriteReviewSubject(this.kind, String favoriteKey)
    : favoriteKey = _favoriteKey(kind, favoriteKey);

  final FavoriteReviewKind kind;
  final String favoriteKey;

  /// `<favoriteKind>/<favoriteKey>`。
  String get naturalKey => '${kind.wireName}/$favoriteKey';

  Map<String, Object?> toFields() => {
    'favoriteKind': kind.wireName,
    'favoriteKey': favoriteKey,
  };

  static FavoriteReviewSubject decode(Map<String, Object?> data) =>
      FavoriteReviewSubject(
        FavoriteReviewKind.decode(data['favoriteKind']),
        syncString(data['favoriteKey']),
      );

  @override
  bool operator ==(Object other) =>
      other is FavoriteReviewSubject &&
      other.kind == kind &&
      other.favoriteKey == favoriteKey;

  @override
  int get hashCode => Object.hash(kind, favoriteKey);
}

/// 收藏的复习调度快照（LWW）。主排序键 reviewCount，次排序键 lastReviewedAt。
final class FavoriteReviewSnapshot {
  FavoriteReviewSnapshot({
    required this.subject,
    required String phase,
    required DateTime dueAt,
    required DateTime? lastReviewedAt,
    required int reviewCount,
    required int lapseCount,
    required String profileId,
    required int profileVersion,
    required String modelId,
    required int modelStateVersion,
    required String modelStateJson,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) : phase = _member(phase, _phases, '复习阶段'),
       dueAt = syncTimestamp(dueAt),
       lastReviewedAt = lastReviewedAt == null
           ? null
           : syncTimestamp(lastReviewedAt),
       reviewCount = syncInteger(reviewCount),
       lapseCount = syncInteger(lapseCount),
       profileId = _identifier(profileId),
       profileVersion = syncInteger(profileVersion, minimum: 1),
       modelId = _identifier(modelId),
       modelStateVersion = syncInteger(modelStateVersion, minimum: 1),
       modelStateJson = _modelState(modelStateJson),
       createdAt = syncTimestamp(createdAt),
       updatedAt = syncTimestamp(updatedAt) {
    if (this.lapseCount > this.reviewCount) {
      throw const FormatException('遗忘次数不能大于复习次数');
    }
  }

  final FavoriteReviewSubject subject;
  final String phase;
  final String dueAt;
  final String? lastReviewedAt;
  final int reviewCount;
  final int lapseCount;
  final String profileId;
  final int profileVersion;
  final String modelId;
  final int modelStateVersion;
  final String modelStateJson;
  final String createdAt;
  final String updatedAt;

  String get naturalKey => subject.naturalKey;

  /// 从未复习的调度不产生云端状态（契约 §4.1）。
  bool get isUploadable => reviewCount > 0;

  SyncSnapshotOrder get order => SyncSnapshotOrder(
    primary: reviewCount,
    secondary: lastReviewedAt,
    payload: toData(),
  );

  Map<String, Object?> toData() => {
    ...subject.toFields(),
    'phase': phase,
    'dueAt': dueAt,
    'lastReviewedAt': lastReviewedAt,
    'reviewCount': reviewCount,
    'lapseCount': lapseCount,
    'profileId': profileId,
    'profileVersion': profileVersion,
    'modelId': modelId,
    'modelStateVersion': modelStateVersion,
    'modelStateJson': modelStateJson,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };

  static const _fields = {
    'favoriteKind',
    'favoriteKey',
    'phase',
    'dueAt',
    'lastReviewedAt',
    'reviewCount',
    'lapseCount',
    'profileId',
    'profileVersion',
    'modelId',
    'modelStateVersion',
    'modelStateJson',
    'createdAt',
    'updatedAt',
  };

  /// 严格解码：缺少字段或出现未知字段都失败（服务端版本由调用方先去掉）。
  static FavoriteReviewSnapshot decode(Map<String, Object?> data) {
    _requireExactFields(data, _fields);
    final lastReviewedAt = data['lastReviewedAt'];
    return FavoriteReviewSnapshot(
      subject: FavoriteReviewSubject.decode(data),
      phase: syncString(data['phase']),
      dueAt: parseSyncTimestamp(data['dueAt']),
      lastReviewedAt: lastReviewedAt == null
          ? null
          : parseSyncTimestamp(lastReviewedAt),
      reviewCount: syncInteger(data['reviewCount']),
      lapseCount: syncInteger(data['lapseCount']),
      profileId: syncString(data['profileId']),
      profileVersion: syncInteger(data['profileVersion'], minimum: 1),
      modelId: syncString(data['modelId']),
      modelStateVersion: syncInteger(data['modelStateVersion'], minimum: 1),
      modelStateJson: syncString(data['modelStateJson']),
      createdAt: parseSyncTimestamp(data['createdAt']),
      updatedAt: parseSyncTimestamp(data['updatedAt']),
    );
  }
}

/// 一次复习评分（追加）。operationId 是评分的幂等键，sequence 只表示设备内顺序。
final class FavoriteReviewEventData {
  FavoriteReviewEventData({
    required this.subject,
    required String operationId,
    required int sequence,
    required String rating,
    required this.isLapse,
    required DateTime reviewedAt,
    required int? responseTimeMs,
    required String profileId,
    required int profileVersion,
    required String modelId,
    required int modelStateVersion,
    required DateTime dueBefore,
    required DateTime dueAfter,
    required DateTime createdAt,
  }) : operationId = _identifier(operationId),
       sequence = syncInteger(sequence, minimum: 1),
       rating = _member(rating, _ratings, '评分'),
       reviewedAt = syncTimestamp(reviewedAt),
       responseTimeMs = responseTimeMs == null
           ? null
           : _responseTime(responseTimeMs),
       profileId = _identifier(profileId),
       profileVersion = syncInteger(profileVersion, minimum: 1),
       modelId = _identifier(modelId),
       modelStateVersion = syncInteger(modelStateVersion, minimum: 1),
       dueBefore = syncTimestamp(dueBefore),
       dueAfter = syncTimestamp(dueAfter),
       createdAt = syncTimestamp(createdAt) {
    if (operationId.contains('/')) {
      throw const FormatException('复习操作 ID 不能包含分隔符');
    }
  }

  final FavoriteReviewSubject subject;
  final String operationId;
  final int sequence;
  final String rating;
  final bool isLapse;
  final String reviewedAt;
  final int? responseTimeMs;
  final String profileId;
  final int profileVersion;
  final String modelId;
  final int modelStateVersion;
  final String dueBefore;
  final String dueAfter;
  final String createdAt;

  /// `<favoriteKind>/<favoriteKey>/<operationId>`。
  String get naturalKey => '${subject.naturalKey}/$operationId';

  Map<String, Object?> toData() => {
    ...subject.toFields(),
    'operationId': operationId,
    'sequence': sequence,
    'rating': rating,
    'isLapse': isLapse,
    'reviewedAt': reviewedAt,
    'responseTimeMs': responseTimeMs,
    'profileId': profileId,
    'profileVersion': profileVersion,
    'modelId': modelId,
    'modelStateVersion': modelStateVersion,
    'dueBefore': dueBefore,
    'dueAfter': dueAfter,
    'createdAt': createdAt,
  };

  static const _fields = {
    'favoriteKind',
    'favoriteKey',
    'operationId',
    'sequence',
    'rating',
    'isLapse',
    'reviewedAt',
    'responseTimeMs',
    'profileId',
    'profileVersion',
    'modelId',
    'modelStateVersion',
    'dueBefore',
    'dueAfter',
    'createdAt',
  };

  static FavoriteReviewEventData decode(Map<String, Object?> data) {
    _requireExactFields(data, _fields);
    final responseTimeMs = data['responseTimeMs'];
    return FavoriteReviewEventData(
      subject: FavoriteReviewSubject.decode(data),
      operationId: syncString(data['operationId']),
      sequence: syncInteger(data['sequence'], minimum: 1),
      rating: syncString(data['rating']),
      isLapse: syncBoolean(data['isLapse']),
      reviewedAt: parseSyncTimestamp(data['reviewedAt']),
      responseTimeMs: responseTimeMs == null
          ? null
          : syncInteger(responseTimeMs),
      profileId: syncString(data['profileId']),
      profileVersion: syncInteger(data['profileVersion'], minimum: 1),
      modelId: syncString(data['modelId']),
      modelStateVersion: syncInteger(data['modelStateVersion'], minimum: 1),
      dueBefore: parseSyncTimestamp(data['dueBefore']),
      dueAfter: parseSyncTimestamp(data['dueAfter']),
      createdAt: parseSyncTimestamp(data['createdAt']),
    );
  }
}

/// 快照删除只携带收藏身份字段（服务端在删除收藏时级联生成）。
FavoriteReviewSubject decodeFavoriteReviewDelete(Map<String, Object?> data) {
  _requireExactFields(data, const {'favoriteKind', 'favoriteKey'});
  return FavoriteReviewSubject.decode(data);
}

void _requireExactFields(Map<String, Object?> data, Set<String> fields) {
  for (final field in fields) {
    requireSyncField(data, field);
  }
  if (data.keys.any((key) => !fields.contains(key))) {
    throw const FormatException('收藏复习数据包含未知字段');
  }
}

String _favoriteKey(FavoriteReviewKind kind, String value) {
  if (kind == FavoriteReviewKind.sentence) {
    // 与收藏句一致：记忆主体 UUID 统一为小写。
    return normalizeFavoriteSubjectId(value);
  }
  if (!isFavoriteLabelSyncable(value)) {
    throw const FormatException('收藏键长度无效');
  }
  return value;
}

String _identifier(String value) =>
    syncString(value, maxLength: _maxIdentifierLength);

String _member(String value, Set<String> allowed, String label) {
  if (!allowed.contains(value)) throw FormatException('未知$label');
  return value;
}

int _responseTime(int value) {
  if (value < 0 || value > favoriteReviewMaxResponseTimeMs) {
    throw const FormatException('作答耗时超出范围');
  }
  return value;
}

String _modelState(String value) {
  if (utf8.encode(value).length > favoriteReviewModelStateMaxBytes) {
    throw const FormatException('调度模型状态超出同步上限');
  }
  if (jsonDecode(value) is! Map<String, Object?>) {
    throw const FormatException('调度模型状态必须是 JSON 对象');
  }
  return value;
}
