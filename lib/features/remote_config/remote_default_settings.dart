/// 远程下发的设置默认值。
///
/// 只在用户没有主动设置过对应选项时生效；用户的选择始终优先，且默认值
/// 不写入偏好存储，也不进入偏好同步。字段缺失或类型错误时逐项回退内置默认值。
///
/// 「自动跳过复述」不在其中：它开启后会推进已有学习进度，无法靠改回默认值撤销。
library;

import 'package:flutter/foundation.dart';

/// 学习设置中可远程调整的默认值。
@immutable
class RemoteLearningDefaults {
  const RemoteLearningDefaults({
    this.autoShowAiExplanation = true,
    this.autoShowAiAnalysis = false,
    this.autoShowAiTranslation = true,
    this.autoShowAiSenseGroups = false,
    this.autoSaveOnUnclear = true,
    this.showStudyRecommendation = true,
    this.autoShowDailyShare = true,
  });

  static const builtIn = RemoteLearningDefaults();

  final bool autoShowAiExplanation;
  final bool autoShowAiAnalysis;
  final bool autoShowAiTranslation;
  final bool autoShowAiSenseGroups;
  final bool autoSaveOnUnclear;
  final bool showStudyRecommendation;
  final bool autoShowDailyShare;

  factory RemoteLearningDefaults.fromJson(Object? json) {
    if (json is! Map) return builtIn;
    return RemoteLearningDefaults(
      autoShowAiExplanation: _readBool(
        json,
        'autoShowAiExplanation',
        builtIn.autoShowAiExplanation,
      ),
      autoShowAiAnalysis: _readBool(
        json,
        'autoShowAiAnalysis',
        builtIn.autoShowAiAnalysis,
      ),
      autoShowAiTranslation: _readBool(
        json,
        'autoShowAiTranslation',
        builtIn.autoShowAiTranslation,
      ),
      autoShowAiSenseGroups: _readBool(
        json,
        'autoShowAiSenseGroups',
        builtIn.autoShowAiSenseGroups,
      ),
      autoSaveOnUnclear: _readBool(
        json,
        'autoSaveOnUnclear',
        builtIn.autoSaveOnUnclear,
      ),
      showStudyRecommendation: _readBool(
        json,
        'showStudyRecommendation',
        builtIn.showStudyRecommendation,
      ),
      autoShowDailyShare: _readBool(
        json,
        'autoShowDailyShare',
        builtIn.autoShowDailyShare,
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'autoShowAiExplanation': autoShowAiExplanation,
    'autoShowAiAnalysis': autoShowAiAnalysis,
    'autoShowAiTranslation': autoShowAiTranslation,
    'autoShowAiSenseGroups': autoShowAiSenseGroups,
    'autoSaveOnUnclear': autoSaveOnUnclear,
    'showStudyRecommendation': showStudyRecommendation,
    'autoShowDailyShare': autoShowDailyShare,
  };

  @override
  bool operator ==(Object other) =>
      other is RemoteLearningDefaults && mapEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}

/// 收藏句子复习中可远程调整的 AI 展示默认值，与学习设置相互独立。
@immutable
class RemoteSentenceReviewDefaults {
  const RemoteSentenceReviewDefaults({
    this.autoShowAiExplanation = true,
    this.autoShowAiAnalysis = false,
    this.autoShowAiTranslation = true,
    this.autoShowAiSenseGroups = false,
  });

  static const builtIn = RemoteSentenceReviewDefaults();

  final bool autoShowAiExplanation;
  final bool autoShowAiAnalysis;
  final bool autoShowAiTranslation;
  final bool autoShowAiSenseGroups;

  factory RemoteSentenceReviewDefaults.fromJson(Object? json) {
    if (json is! Map) return builtIn;
    return RemoteSentenceReviewDefaults(
      autoShowAiExplanation: _readBool(
        json,
        'autoShowAiExplanation',
        builtIn.autoShowAiExplanation,
      ),
      autoShowAiAnalysis: _readBool(
        json,
        'autoShowAiAnalysis',
        builtIn.autoShowAiAnalysis,
      ),
      autoShowAiTranslation: _readBool(
        json,
        'autoShowAiTranslation',
        builtIn.autoShowAiTranslation,
      ),
      autoShowAiSenseGroups: _readBool(
        json,
        'autoShowAiSenseGroups',
        builtIn.autoShowAiSenseGroups,
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'autoShowAiExplanation': autoShowAiExplanation,
    'autoShowAiAnalysis': autoShowAiAnalysis,
    'autoShowAiTranslation': autoShowAiTranslation,
    'autoShowAiSenseGroups': autoShowAiSenseGroups,
  };

  @override
  bool operator ==(Object other) =>
      other is RemoteSentenceReviewDefaults &&
      mapEquals(toJson(), other.toJson());

  @override
  int get hashCode => Object.hashAll(toJson().values);
}

/// 按设置域分组的远程默认值。
class RemoteDefaultSettings {
  const RemoteDefaultSettings({
    this.learning = RemoteLearningDefaults.builtIn,
    this.sentenceReview = RemoteSentenceReviewDefaults.builtIn,
  });

  static const builtIn = RemoteDefaultSettings();

  final RemoteLearningDefaults learning;
  final RemoteSentenceReviewDefaults sentenceReview;

  factory RemoteDefaultSettings.fromJson(Object? json) {
    if (json is! Map) return builtIn;
    return RemoteDefaultSettings(
      learning: RemoteLearningDefaults.fromJson(json['learning']),
      sentenceReview: RemoteSentenceReviewDefaults.fromJson(
        json['sentenceReview'],
      ),
    );
  }

  Map<String, Object?> toJson() => {
    'learning': learning.toJson(),
    'sentenceReview': sentenceReview.toJson(),
  };
}

bool _readBool(Map<Object?, Object?> json, String key, bool fallback) {
  final value = json[key];
  return value is bool ? value : fallback;
}
