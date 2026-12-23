/// 收藏复习共用的调度设置。
library;

import 'package:collection/collection.dart';

/// 所有收藏类型共用的复习排序规则。
enum FavoriteReviewOrder { smart, dueAt, random }

/// 收藏复习的推进方式：手动逐张操作，或播放结束后倒计时自动翻面 / 选择「听懂了」。
enum FavoriteReviewAdvanceMode { manual, auto }

/// 仅包含调度语义的设置；句子 AI 展示偏好保持在句子专属设置中。
class FavoriteReviewSettings {
  const FavoriteReviewSettings({
    this.showNextReviewTime = false,
    this.autoPlayFront = true,
    this.autoPlayBack = true,
    this.autoShowAiLookup = false,
    this.showVocabularyOnFront = false,
    this.showWordDefinitionOnFront = false,
    this.order = FavoriteReviewOrder.smart,
    this.learnAheadMinutes = defaultLearnAheadMinutes,
    this.shouldPrioritizeDueRetries = true,
    this.advanceMode = FavoriteReviewAdvanceMode.manual,
    this.autoAdvanceDelaySeconds = defaultAutoAdvanceDelaySeconds,
    this.studyPageMinDueCount = defaultStudyPageMinDueCount,
    this.hasShownAutoAdvancePrompt = false,
  });

  /// 与 Anki「提前学习上限」默认值一致。
  static const int defaultLearnAheadMinutes = 20;

  /// 云端或旧数据中的非法值回退默认，避免异常大的窗口让会话永不结束。
  static const int maxLearnAheadMinutes = 24 * 60;

  /// 自动模式下播放结束后的默认停顿秒数。
  static const int defaultAutoAdvanceDelaySeconds = 3;

  /// 等待时长的可选档位（秒）。
  static const autoAdvanceDelaySecondsOptions = <int>[1, 2, 3, 5, 8, 10, 15];

  /// 云端或旧数据中的非法等待时长回退默认，避免 0 秒连跳或长时间卡住。
  static const int maxAutoAdvanceDelaySeconds = 60;

  /// 默认只要有到期收藏就在学习页显示复习入口。
  static const int defaultStudyPageMinDueCount = 1;

  /// 学习页显示收藏复习入口所需到期数量的可选档位。
  static const studyPageMinDueCountOptions = <int>[1, 5, 10, 20, 30, 50];

  /// 云端或旧数据中超出范围的数量回退默认，避免入口永远不出现。
  static const int maxStudyPageMinDueCount = 500;

  final bool showNextReviewTime;

  /// 进入或切换到正面时是否自动播放当前卡片的音频。
  final bool autoPlayFront;

  /// 翻到背面时是否自动播放当前卡片对应的音频。
  final bool autoPlayBack;

  /// 收藏词汇翻面时是否自动展示 AI 查词结果。
  final bool autoShowAiLookup;

  /// 收藏词汇复习正面是否显示当前词汇。
  final bool showVocabularyOnFront;

  /// 收藏单词复习正面是否显示 AI 释义（仅单词生效，词组不受影响）。
  final bool showWordDefinitionOnFront;

  final FavoriteReviewOrder order;

  /// 普通卡用尽后，「听不懂」卡在多少分钟内到期即提前展示；0 表示不提前。
  final int learnAheadMinutes;

  /// 「听不懂」卡到期后是否插队到剩余普通卡之前（开发者选项）。
  final bool shouldPrioritizeDueRetries;

  /// 手动模式与改动前流程完全一致；自动模式才会倒计时自动翻面和评分。
  final FavoriteReviewAdvanceMode advanceMode;

  /// 自动模式下播放结束到自动操作之间的停顿秒数。
  final int autoAdvanceDelaySeconds;

  /// 收藏句子、收藏词汇各自到期达到此数量时，学习页才显示对应的复习入口。
  /// 词汇数量包含单词、词组和意群。
  final int studyPageMinDueCount;

  /// 是否已弹出过自动推进询问；无论用户如何回答，只询问一次。
  final bool hasShownAutoAdvancePrompt;

  bool get isAutoAdvance => advanceMode == FavoriteReviewAdvanceMode.auto;

  /// 进入收藏复习时是否询问开启自动推进：仅手动模式且从未弹出过询问时询问。
  bool get shouldPromptAutoAdvance => !isAutoAdvance && !hasShownAutoAdvancePrompt;

  Duration get autoAdvanceDelay => Duration(seconds: autoAdvanceDelaySeconds);

  FavoriteReviewSettings copyWith({
    bool? showNextReviewTime,
    bool? autoPlayFront,
    bool? autoPlayBack,
    bool? autoShowAiLookup,
    bool? showVocabularyOnFront,
    bool? showWordDefinitionOnFront,
    FavoriteReviewOrder? order,
    int? learnAheadMinutes,
    bool? shouldPrioritizeDueRetries,
    FavoriteReviewAdvanceMode? advanceMode,
    int? autoAdvanceDelaySeconds,
    int? studyPageMinDueCount,
    bool? hasShownAutoAdvancePrompt,
  }) => FavoriteReviewSettings(
    showNextReviewTime: showNextReviewTime ?? this.showNextReviewTime,
    autoPlayFront: autoPlayFront ?? this.autoPlayFront,
    autoPlayBack: autoPlayBack ?? this.autoPlayBack,
    autoShowAiLookup: autoShowAiLookup ?? this.autoShowAiLookup,
    showVocabularyOnFront: showVocabularyOnFront ?? this.showVocabularyOnFront,
    showWordDefinitionOnFront:
        showWordDefinitionOnFront ?? this.showWordDefinitionOnFront,
    order: order ?? this.order,
    learnAheadMinutes: learnAheadMinutes ?? this.learnAheadMinutes,
    shouldPrioritizeDueRetries:
        shouldPrioritizeDueRetries ?? this.shouldPrioritizeDueRetries,
    advanceMode: advanceMode ?? this.advanceMode,
    autoAdvanceDelaySeconds:
        autoAdvanceDelaySeconds ?? this.autoAdvanceDelaySeconds,
    studyPageMinDueCount: studyPageMinDueCount ?? this.studyPageMinDueCount,
    hasShownAutoAdvancePrompt: hasShownAutoAdvancePrompt ?? this.hasShownAutoAdvancePrompt,
  );

  Map<String, dynamic> toJson() => {
    'showNextReviewTime': showNextReviewTime,
    'autoPlayFront': autoPlayFront,
    'autoPlayBack': autoPlayBack,
    'autoShowAiLookup': autoShowAiLookup,
    'showVocabularyOnFront': showVocabularyOnFront,
    'showWordDefinitionOnFront': showWordDefinitionOnFront,
    'order': order.name,
    'learnAheadMinutes': learnAheadMinutes,
    'prioritizeDueRetries': shouldPrioritizeDueRetries,
    'advanceMode': advanceMode.name,
    'autoAdvanceDelaySeconds': autoAdvanceDelaySeconds,
    'studyPageMinDueCount': studyPageMinDueCount,
    'hasShownAutoAdvancePrompt': hasShownAutoAdvancePrompt,
  };

  factory FavoriteReviewSettings.fromJson(Map<String, dynamic> json) {
    final rawOrder = json['order'];
    final rawLearnAheadMinutes = json['learnAheadMinutes'];
    final rawAdvanceMode = json['advanceMode'];
    final rawAutoAdvanceDelaySeconds = json['autoAdvanceDelaySeconds'];
    final rawStudyPageMinDueCount = json['studyPageMinDueCount'];
    return FavoriteReviewSettings(
      showNextReviewTime: json['showNextReviewTime'] is bool
          ? json['showNextReviewTime'] == true
          : false,
      // 旧版正面固定自动播放；缺少新字段时保持这一默认体验。
      autoPlayFront: json['autoPlayFront'] is bool
          ? json['autoPlayFront'] == true
          : true,
      // 词汇旧字段只控制背面播放，迁移为所有收藏复习共用的背面偏好。
      autoPlayBack: json['autoPlayBack'] is bool
          ? json['autoPlayBack'] == true
          : json['autoPlayVocabularySourceSentence'] is bool
          ? json['autoPlayVocabularySourceSentence'] == true
          : true,
      autoShowAiLookup: json['autoShowAiLookup'] is bool
          ? json['autoShowAiLookup'] == true
          : false,
      showVocabularyOnFront: json['showVocabularyOnFront'] is bool
          ? json['showVocabularyOnFront'] == true
          : false,
      showWordDefinitionOnFront: json['showWordDefinitionOnFront'] is bool
          ? json['showWordDefinitionOnFront'] == true
          : false,
      order: rawOrder is String
          ? FavoriteReviewOrder.values.firstWhereOrNull(
                  (item) => item.name == rawOrder,
                ) ??
                FavoriteReviewOrder.smart
          : FavoriteReviewOrder.smart,
      learnAheadMinutes:
          rawLearnAheadMinutes is int &&
              rawLearnAheadMinutes >= 0 &&
              rawLearnAheadMinutes <= maxLearnAheadMinutes
          ? rawLearnAheadMinutes
          : defaultLearnAheadMinutes,
      shouldPrioritizeDueRetries: json['prioritizeDueRetries'] is bool
          ? json['prioritizeDueRetries'] == true
          : true,
      // 旧版本数据没有该字段，保持手动模式。
      advanceMode: rawAdvanceMode is String
          ? FavoriteReviewAdvanceMode.values.firstWhereOrNull(
                  (item) => item.name == rawAdvanceMode,
                ) ??
                FavoriteReviewAdvanceMode.manual
          : FavoriteReviewAdvanceMode.manual,
      autoAdvanceDelaySeconds:
          rawAutoAdvanceDelaySeconds is int &&
              rawAutoAdvanceDelaySeconds >= 1 &&
              rawAutoAdvanceDelaySeconds <= maxAutoAdvanceDelaySeconds
          ? rawAutoAdvanceDelaySeconds
          : defaultAutoAdvanceDelaySeconds,
      studyPageMinDueCount:
          rawStudyPageMinDueCount is int &&
              rawStudyPageMinDueCount >= 1 &&
              rawStudyPageMinDueCount <= maxStudyPageMinDueCount
          ? rawStudyPageMinDueCount
          : defaultStudyPageMinDueCount,
      hasShownAutoAdvancePrompt: json['hasShownAutoAdvancePrompt'] is bool
          ? json['hasShownAutoAdvancePrompt'] == true
          : false,
    );
  }
}
