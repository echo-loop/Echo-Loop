import '../../cloud_drive/cloud_drive_sync_key.dart';
import 'sync_json.dart';

/// 收藏内容的同步实体：收藏句、收藏词、收藏意群。
///
/// 与服务端的载荷约定一致（扁平标量字段，规则见服务端计划 §2.3）。本文件是纯 Dart，
/// 不依赖 Drift 或 Flutter；本机行与载荷之间的映射在数据层完成。
const favoriteSentenceEntityType = 'favorite_sentence';
const favoriteWordEntityType = 'favorite_word';
const favoriteSenseGroupEntityType = 'favorite_sense_group';

const favoriteFieldLabelMaxLength = 256;
const favoriteEpisodeGuidMaxLength = 512;
const favoriteCloudFileNameMaxLength = 512;

/// 本版本能够解码的音频来源。拉取时向服务端声明，服务端据此决定能否下发对应记录；
/// 新增来源时在此追加，已有基线会在下次会话重新拉取（见 InitialSyncPlan.audioSources）。
const syncedAudioSources = {'community', 'podcast', 'cloud_drive'};

/// 与服务端一致：句子文字（句子本身或来源句）的长度上限。
const favoriteSentenceTextMaxLength = 2000;

/// 与服务端一致：单条媒体的最长时长（7 天），超出视为无效区间。
const favoriteMaxMediaMilliseconds = 7 * 24 * 60 * 60 * 1000;

/// 音频的远端身份。只有稳定身份的音频（社区文件、播客单集、网盘合集文件）才可同步。
///
/// 用 sealed 类型表达各种来源：社区音频只有远端 UUID，播客单集必须同时有同步键和 guid，
/// 网盘文件由目录键和文件 ID 定位。字段不会混用，调用方用模式匹配即可穷尽处理。
sealed class FavoriteAudioIdentity {
  const FavoriteAudioIdentity();

  Map<String, Object?> toFields();

  /// 解码并校验身份字段；来源与字段不匹配即失败，不静默降级。无音频来源时返回 null。
  static FavoriteAudioIdentity? decode(Map<String, Object?> data) {
    final source = data['audioSource'];
    if (source != 'cloud_drive' && data.keys.any(_isCloudField)) {
      throw const FormatException('非网盘来源不应带网盘字段');
    }
    if (source == null) {
      if (data['remoteAudioId'] != null ||
          data['podcastKey'] != null ||
          data['episodeGuid'] != null) {
        throw const FormatException('无音频来源时不应带音频身份');
      }
      return null;
    }
    if (source == 'community') {
      if (data['podcastKey'] != null || data['episodeGuid'] != null) {
        throw const FormatException('社区音频身份字段无效');
      }
      return CommunityAudioIdentity(syncString(data['remoteAudioId']));
    }
    if (source == 'podcast') {
      if (data['remoteAudioId'] != null) {
        throw const FormatException('播客音频身份字段无效');
      }
      return PodcastAudioIdentity(
        podcastKey: syncString(data['podcastKey']),
        episodeGuid: syncString(data['episodeGuid']),
      );
    }
    if (source == 'cloud_drive') {
      if (data['remoteAudioId'] != null ||
          data['podcastKey'] != null ||
          data['episodeGuid'] != null) {
        throw const FormatException('网盘音频身份字段无效');
      }
      return CloudDriveAudioIdentity(
        folderKey: syncString(data['cloudFolderKey']),
        fileId: syncString(data['cloudFileId']),
        fileName: syncNullableString(data, 'cloudFileName'),
      );
    }
    throw const FormatException('未知音频来源');
  }

  static bool _isCloudField(String key) =>
      key == 'cloudFolderKey' || key == 'cloudFileId' || key == 'cloudFileName';
}

/// 社区音频：远端文件 UUID。
final class CommunityAudioIdentity extends FavoriteAudioIdentity {
  CommunityAudioIdentity(String remoteAudioId)
    : remoteAudioId = _uuid(remoteAudioId);

  final String remoteAudioId;

  @override
  Map<String, Object?> toFields() => {
    'audioSource': 'community',
    'remoteAudioId': remoteAudioId,
    'podcastKey': null,
    'episodeGuid': null,
  };

  @override
  bool operator ==(Object other) =>
      other is CommunityAudioIdentity && other.remoteAudioId == remoteAudioId;

  @override
  int get hashCode => Object.hash('community', remoteAudioId);
}

/// 播客单集：同步键加单集 guid。
final class PodcastAudioIdentity extends FavoriteAudioIdentity {
  PodcastAudioIdentity({
    required String podcastKey,
    required String episodeGuid,
  }) : podcastKey = syncNaturalKey(podcastKey, 'podcast_subscription'),
       episodeGuid = _episodeGuid(episodeGuid);

  final String podcastKey;
  final String episodeGuid;

  static String _episodeGuid(String value) {
    if (value.isEmpty || value.length > favoriteEpisodeGuidMaxLength) {
      throw const FormatException('播客单集 guid 超出同步范围');
    }
    return value;
  }

  @override
  Map<String, Object?> toFields() => {
    'audioSource': 'podcast',
    'remoteAudioId': null,
    'podcastKey': podcastKey,
    'episodeGuid': episodeGuid,
  };

  @override
  bool operator ==(Object other) =>
      other is PodcastAudioIdentity &&
      other.podcastKey == podcastKey &&
      other.episodeGuid == episodeGuid;

  @override
  int get hashCode => Object.hash('podcast', podcastKey, episodeGuid);
}

/// 网盘合集中的文件：目录键（与网盘订阅相同）加文件 ID。
///
/// [fileName] 只供其它设备在列出目录前显示，文件改名后各设备可能不同，不参与相等判断。
final class CloudDriveAudioIdentity extends FavoriteAudioIdentity {
  CloudDriveAudioIdentity({
    required String folderKey,
    required String fileId,
    String? fileName,
  }) : folderKey = _folderKey(folderKey),
       fileId = _fileId(fileId),
       fileName =
           fileName == null ||
               fileName.isEmpty ||
               fileName.length > favoriteCloudFileNameMaxLength
           ? null
           : fileName;

  static final _fileIdPattern = RegExp(
    r'^[A-Za-z0-9_-]{1,128}\.[A-Za-z0-9]{1,16}$',
  );

  final String folderKey;
  final String fileId;
  final String? fileName;

  static String _folderKey(String value) {
    if (CloudDriveSyncKey.parse(value) == null) {
      throw const FormatException('网盘目录键无效');
    }
    return value;
  }

  static String _fileId(String value) {
    if (!_fileIdPattern.hasMatch(value)) {
      throw const FormatException('网盘文件标识无效');
    }
    return value;
  }

  /// 网盘字段只出现在网盘来源的载荷中，社区与播客的载荷不变。
  @override
  Map<String, Object?> toFields() => {
    'audioSource': 'cloud_drive',
    'remoteAudioId': null,
    'podcastKey': null,
    'episodeGuid': null,
    'cloudFolderKey': folderKey,
    'cloudFileId': fileId,
    'cloudFileName': fileName,
  };

  @override
  bool operator ==(Object other) =>
      other is CloudDriveAudioIdentity &&
      other.folderKey == folderKey &&
      other.fileId == fileId;

  @override
  int get hashCode => Object.hash('cloud_drive', folderKey, fileId);
}

/// 来源上下文（区间，毫秒）。
class FavoriteSourceContext {
  const FavoriteSourceContext({required this.startMs, required this.endMs});

  final int? startMs;
  final int? endMs;

  Map<String, Object?> toFields() => {'startMs': startMs, 'endMs': endMs};
}

/// 收藏句的同步载荷。键为本机生成的记忆主体 ID（UUID），不随字幕换算变化。
class FavoriteSentenceData {
  FavoriteSentenceData({
    required String memorySubjectId,
    required this.audio,
    required int startMs,
    required int endMs,
    String? sentenceText,
  }) : memorySubjectId = _uuid(memorySubjectId),
       startMs = _milliseconds(startMs),
       endMs = _milliseconds(endMs),
       sentenceText = _validatedSentenceText(sentenceText, audio) {
    if (this.endMs <= this.startMs) {
      throw const FormatException('收藏句区间结束必须大于开始');
    }
  }

  final String memorySubjectId;
  final FavoriteAudioIdentity audio;
  final int startMs;
  final int endMs;
  final String? sentenceText;

  String get naturalKey => memorySubjectId;

  Map<String, Object?> toData() => {
    'memorySubjectId': memorySubjectId,
    ...audio.toFields(),
    'startMs': startMs,
    'endMs': endMs,
    'sentenceText': sentenceText,
  };

  static FavoriteSentenceData decode(Map<String, Object?> data) {
    final audio = FavoriteAudioIdentity.decode(data);
    if (audio == null) throw const FormatException('收藏句缺少音频来源');
    return FavoriteSentenceData(
      memorySubjectId: syncString(data['memorySubjectId']),
      audio: audio,
      startMs: syncInteger(data['startMs']),
      endMs: syncInteger(data['endMs']),
      sentenceText: _nullableText(data['sentenceText']),
    );
  }
}

/// 收藏词的同步载荷。键为词本身（与本机唯一键一致）。必须有可同步的音频来源，区间可空。
class FavoriteWordData {
  FavoriteWordData({
    required String word,
    required this.audio,
    required this.context,
    String? displayText,
    String? sentenceText,
  }) : word = _label(word),
       displayText = displayText == null ? null : _label(displayText),
       sentenceText = _validatedSentenceText(sentenceText, audio) {
    _validateContext(context);
  }

  final String word;

  /// 用户编辑后的显示文本；从未编辑过时为空。
  final String? displayText;
  final FavoriteAudioIdentity audio;
  final FavoriteSourceContext context;
  final String? sentenceText;

  String get naturalKey => word;

  Map<String, Object?> toData() => {
    'word': word,
    // 未编辑过时不带该字段，云端保留其它设备已编辑的文本。
    'displayText': ?displayText,
    ...audio.toFields(),
    ...context.toFields(),
    'sentenceText': sentenceText,
  };

  static FavoriteWordData decode(Map<String, Object?> data) => FavoriteWordData(
    word: syncString(data['word'], maxLength: favoriteFieldLabelMaxLength),
    displayText: data['displayText'] == null
        ? null
        : syncString(
            data['displayText'],
            maxLength: favoriteFieldLabelMaxLength,
          ),
    audio: _requireAudio(data),
    context: _contextFrom(data),
    sentenceText: _nullableText(data['sentenceText']),
  );
}

/// 收藏意群的同步载荷。键为短语文本，展示文字与意群区间可空。必须有可同步的音频来源。
class FavoriteSenseGroupData {
  FavoriteSenseGroupData({
    required String phraseText,
    required String displayText,
    required this.audio,
    required this.context,
    required int? groupStartMs,
    required int? groupEndMs,
    String? sentenceText,
  }) : phraseText = _label(phraseText),
       displayText = _label(displayText),
       groupStartMs = groupStartMs == null ? null : _milliseconds(groupStartMs),
       groupEndMs = groupEndMs == null ? null : _milliseconds(groupEndMs),
       sentenceText = _validatedSentenceText(sentenceText, audio) {
    _validateContext(context);
    if ((this.groupStartMs == null) != (this.groupEndMs == null) ||
        (this.groupStartMs != null &&
            this.groupEndMs != null &&
            this.groupEndMs! <= this.groupStartMs!)) {
      throw const FormatException('意群区间无效');
    }
  }

  final String phraseText;
  final String displayText;
  final FavoriteAudioIdentity audio;
  final FavoriteSourceContext context;
  final int? groupStartMs;
  final int? groupEndMs;
  final String? sentenceText;

  String get naturalKey => phraseText;

  Map<String, Object?> toData() => {
    'phraseText': phraseText,
    'displayText': displayText,
    ...audio.toFields(),
    ...context.toFields(),
    'groupStartMs': groupStartMs,
    'groupEndMs': groupEndMs,
    'sentenceText': sentenceText,
  };

  static FavoriteSenseGroupData decode(Map<String, Object?> data) =>
      FavoriteSenseGroupData(
        phraseText: syncString(
          data['phraseText'],
          maxLength: favoriteFieldLabelMaxLength,
        ),
        displayText: syncString(
          data['displayText'],
          maxLength: favoriteFieldLabelMaxLength,
        ),
        audio: _requireAudio(data),
        context: _contextFrom(data),
        groupStartMs: _nullableMilliseconds(data['groupStartMs']),
        groupEndMs: _nullableMilliseconds(data['groupEndMs']),
        sentenceText: _nullableText(data['sentenceText']),
      );
}

/// 解码音频身份。收藏必须有可同步的来源，缺失时失败。
FavoriteAudioIdentity _requireAudio(Map<String, Object?> data) {
  final audio = FavoriteAudioIdentity.decode(data);
  if (audio == null) {
    throw const FormatException('收藏缺少音频来源');
  }
  return audio;
}

/// 删除变更只携带键字段，靠它定位本机行。
Map<String, Object?> favoriteDeleteData(String entityType, String naturalKey) {
  return {favoriteKeyField(entityType): naturalKey};
}

/// 是否为收藏实体（用于出站、对账与首次选择的过滤）。
bool isFavoriteEntityType(String entityType) =>
    entityType == favoriteSentenceEntityType ||
    entityType == favoriteWordEntityType ||
    entityType == favoriteSenseGroupEntityType;

/// 各实体的键字段名（也是 delete 变更里唯一的数据字段）。
String favoriteKeyField(String entityType) => switch (entityType) {
  favoriteSentenceEntityType => 'memorySubjectId',
  favoriteWordEntityType => 'word',
  favoriteSenseGroupEntityType => 'phraseText',
  _ => throw const FormatException('未知收藏实体类型'),
};

/// 本机收藏能否同步：键有效、来源可同步。无法同步的收藏保持仅本机。
bool isFavoriteLabelSyncable(String value) =>
    value.isNotEmpty && value.length <= favoriteFieldLabelMaxLength;

FavoriteSourceContext _contextFrom(Map<String, Object?> data) =>
    FavoriteSourceContext(
      startMs: _nullableMilliseconds(data['startMs']),
      endMs: _nullableMilliseconds(data['endMs']),
    );

/// 句子文字只随社区音频上传；播客与网盘的字幕属于用户自己的材料，暂不上传。空文字视为没有文字。
String? _validatedSentenceText(String? value, FavoriteAudioIdentity audio) {
  if (value == null || value.isEmpty) return null;
  if (value.length > favoriteSentenceTextMaxLength) {
    throw const FormatException('句子文字超出同步范围');
  }
  if (audio is! CommunityAudioIdentity) {
    throw const FormatException('播客与网盘文字暂不上传');
  }
  return value;
}

String? _nullableText(Object? value) =>
    value == null ? null : syncString(value);

void _validateContext(FavoriteSourceContext context) {
  if ((context.startMs == null) != (context.endMs == null)) {
    throw const FormatException('区间必须成对出现');
  }
  if (context.startMs != null &&
      context.endMs != null &&
      context.endMs! <= context.startMs!) {
    throw const FormatException('区间结束必须大于开始');
  }
}

/// 服务端以小写 UUID 作为键；大小写不同的输入统一归一化，避免同一收藏产生两个键。
final _uuidPattern = RegExp(
  r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
);

/// 收藏句记忆主体 ID 的规范形式（小写 UUID），复习实体的键与收藏句保持一致。
String normalizeFavoriteSubjectId(String value) => _uuid(value);

String _uuid(String value) {
  if (!_uuidPattern.hasMatch(value)) {
    throw const FormatException('收藏 UUID 无效');
  }
  return value.toLowerCase();
}

String _label(String value) {
  if (value.isEmpty || value.length > favoriteFieldLabelMaxLength) {
    throw const FormatException('收藏文字长度无效');
  }
  return value;
}

int _milliseconds(int value) {
  if (value < 0 || value > favoriteMaxMediaMilliseconds) {
    throw const FormatException('收藏时间超出范围');
  }
  return value;
}

int? _nullableMilliseconds(Object? value) =>
    value == null ? null : _milliseconds(syncInteger(value));
