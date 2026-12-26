import 'favorite_sync_model.dart';
import 'sync_json.dart';
import 'sync_snapshot_order.dart';

const audioProgressType = 'audio_progress';
const audioPositionType = 'audio_playback_position';
const audioCompletionType = 'audio_stage_completion';

const _optionalTimes = {
  'firstLearnCompletedAt',
  'lastStageCompletedAt',
  'currentStageStartedAt',
  'newLearningBreakpointSavedAt',
  'freePlayBreakpointSavedAt',
  'manualUnlockAt',
};
const _optionalCounts = {
  'blindListenSentenceIndex',
  'intensiveListenSentenceIndex',
  'intensiveListenDifficultCount',
  'intensiveListenPassCount',
  'shadowingPassCount',
  'shadowingSentenceIndex',
  'difficultPracticeSentenceIndex',
  'retellSentenceIndex',
  'retellPassCount',
  'freePlayBlindListenSentenceIndex',
  'freePlayIntensiveListenSentenceIndex',
  'freePlayShadowingSentenceIndex',
  'freePlayDifficultPracticeSentenceIndex',
  'freePlayRetellSentenceIndex',
};
const audioPayloadFields = {
  audioProgressType: {
    'currentStage',
    'currentSubStage',
    'difficulty',
    'totalStudyDurationMs',
    'blindListenPassCount',
    'skippedSubStages',
    'planVersionsJson',
    'isPaused',
    'updatedAt',
    ..._optionalTimes,
    ..._optionalCounts,
  },
  audioPositionType: {'positionMs', 'playlistMode', 'savedAt'},
  audioCompletionType: {'stage', 'subStage', 'durationMs', 'completedAt'},
};
final _stageKey = RegExp(r'^[A-Za-z][A-Za-z0-9_]{0,63}$');

/// 显式列出可传输字段，避免本机新增私有列时自动进入同步载荷。
void validateAudioPayload(String type, Map<String, Object?> payload) {
  final fields = audioPayloadFields[type]!;
  final identity = FavoriteAudioIdentity.decode(payload);
  if (identity == null) throw const FormatException('媒体缺少同步身份');
  if (payload.length != fields.length + identity.toFields().length) {
    throw const FormatException('媒体进度字段数量无效');
  }
  for (final key in fields) {
    requireSyncField(payload, key);
    final value = payload[key];
    if (value == null &&
        (_optionalTimes.contains(key) || _optionalCounts.contains(key))) {
      continue;
    }
    if (key.endsWith('At')) {
      parseSyncTimestamp(value);
      continue;
    }
    switch (key) {
      case 'currentStage' || 'currentSubStage' || 'stage' || 'subStage':
        if (value is! String || !_stageKey.hasMatch(value)) {
          throw const FormatException('无效的学习阶段');
        }
      case 'isPaused':
        syncBoolean(value);
      case 'skippedSubStages' || 'planVersionsJson':
        if (value is! String || value.length > 4096) {
          throw const FormatException('学习计划字段无效');
        }
      default:
        final number = syncInteger(value);
        if ((key == 'difficulty' && number > 4) ||
            (key == 'playlistMode' && number > 1)) {
          throw const FormatException('媒体进度枚举值无效');
        }
    }
  }
}
