import 'package:echo_loop/models/favorite_review_settings.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('旧每日目标字段被忽略', () {
    final settings = FavoriteReviewSettings.fromJson({'dailyReviewGoal': 20});

    expect(settings.toJson().containsKey('dailyReviewGoal'), isFalse);
  });

  test('复习设置能序列化和恢复', () {
    const settings = FavoriteReviewSettings(order: FavoriteReviewOrder.dueAt);

    expect(
      FavoriteReviewSettings.fromJson(settings.toJson()).toJson(),
      settings.toJson(),
    );
  });

  test('正反面自动播放默认开启，兼容旧词汇背面偏好', () {
    final defaults = FavoriteReviewSettings.fromJson(const {});
    expect(defaults.autoPlayFront, isTrue);
    expect(defaults.autoPlayBack, isTrue);

    final migrated = FavoriteReviewSettings.fromJson(const {
      'autoPlayVocabularySourceSentence': false,
    });
    expect(migrated.autoPlayFront, isTrue);
    expect(migrated.autoPlayBack, isFalse);
    expect(defaults.autoShowAiLookup, isFalse);
  });

  test('两个自动播放设置都能序列化和恢复', () {
    const settings = FavoriteReviewSettings(
      autoPlayFront: false,
      autoPlayBack: false,
    );

    expect(
      FavoriteReviewSettings.fromJson(settings.toJson()).toJson(),
      settings.toJson(),
    );
  });

  test('自动显示 AI 查词设置能序列化和恢复', () {
    const settings = FavoriteReviewSettings(autoShowAiLookup: true);

    expect(
      FavoriteReviewSettings.fromJson(settings.toJson()).autoShowAiLookup,
      isTrue,
    );
  });

  test('正面显示词汇默认关闭且能序列化和恢复', () {
    expect(
      FavoriteReviewSettings.fromJson(const {}).showVocabularyOnFront,
      isFalse,
    );
    const settings = FavoriteReviewSettings(showVocabularyOnFront: true);

    expect(
      FavoriteReviewSettings.fromJson(settings.toJson()).showVocabularyOnFront,
      isTrue,
    );
  });

  test('提前学习默认 20 分钟、到期插队默认开启，旧数据缺字段时取默认', () {
    final defaults = FavoriteReviewSettings.fromJson(const {'order': 'dueAt'});
    expect(defaults.learnAheadMinutes, 20);
    expect(defaults.shouldPrioritizeDueRetries, isTrue);
  });

  test('提前学习时长与插队开关能序列化和恢复', () {
    const settings = FavoriteReviewSettings(
      learnAheadMinutes: 2,
      shouldPrioritizeDueRetries: false,
    );

    final restored = FavoriteReviewSettings.fromJson(settings.toJson());

    expect(restored.learnAheadMinutes, 2);
    expect(restored.shouldPrioritizeDueRetries, isFalse);
  });

  test('非法提前学习时长回退默认值', () {
    for (final raw in <Object?>[-1, 24 * 60 + 1, '5', 5.5]) {
      expect(
        FavoriteReviewSettings.fromJson({'learnAheadMinutes': raw})
            .learnAheadMinutes,
        20,
        reason: 'raw=$raw',
      );
    }
    expect(
      FavoriteReviewSettings.fromJson(const {'learnAheadMinutes': 0})
          .learnAheadMinutes,
      0,
    );
  });

  test('正面显示单词释义默认关闭且能序列化和恢复', () {
    expect(
      FavoriteReviewSettings.fromJson(const {}).showWordDefinitionOnFront,
      isFalse,
    );
    expect(
      FavoriteReviewSettings.fromJson(const {
        'showWordDefinitionOnFront': 'yes',
      }).showWordDefinitionOnFront,
      isFalse,
    );
    const settings = FavoriteReviewSettings(showWordDefinitionOnFront: true);

    expect(
      FavoriteReviewSettings.fromJson(settings.toJson())
          .showWordDefinitionOnFront,
      isTrue,
    );
  });

  test('复习模式默认手动、停顿 3 秒，旧数据缺字段时保持手动', () {
    final defaults = FavoriteReviewSettings.fromJson(const {'order': 'dueAt'});
    expect(defaults.advanceMode, FavoriteReviewAdvanceMode.manual);
    expect(defaults.isAutoAdvance, isFalse);
    expect(defaults.autoAdvanceDelaySeconds, 3);
  });

  test('自动模式与等待时长能序列化和恢复，用于多设备同步', () {
    const settings = FavoriteReviewSettings(
      advanceMode: FavoriteReviewAdvanceMode.auto,
      autoAdvanceDelaySeconds: 5,
    );

    final json = settings.toJson();
    expect(json['advanceMode'], 'auto');
    expect(json['autoAdvanceDelaySeconds'], 5);
    final restored = FavoriteReviewSettings.fromJson(json);
    expect(restored.isAutoAdvance, isTrue);
    expect(restored.autoAdvanceDelay, const Duration(seconds: 5));
  });

  test('首次询问仅在手动且未弹出过时触发，状态可序列化', () {
    expect(const FavoriteReviewSettings().shouldPromptAutoAdvance, isTrue);
    expect(
      const FavoriteReviewSettings(
        advanceMode: FavoriteReviewAdvanceMode.auto,
      ).shouldPromptAutoAdvance,
      isFalse,
    );
    const chosen = FavoriteReviewSettings(hasShownAutoAdvancePrompt: true);
    expect(chosen.shouldPromptAutoAdvance, isFalse);
    expect(
      FavoriteReviewSettings.fromJson(chosen.toJson()).hasShownAutoAdvancePrompt,
      isTrue,
    );
    expect(
      FavoriteReviewSettings.fromJson(const {'hasShownAutoAdvancePrompt': 'yes'})
          .hasShownAutoAdvancePrompt,
      isFalse,
    );
  });

  test('非法复习模式和等待时长回退默认值', () {
    final settings = FavoriteReviewSettings.fromJson(const {
      'advanceMode': 'turbo',
    });
    expect(settings.advanceMode, FavoriteReviewAdvanceMode.manual);
    for (final raw in <Object?>[0, -1, 61, '3', 2.5]) {
      expect(
        FavoriteReviewSettings.fromJson({'autoAdvanceDelaySeconds': raw})
            .autoAdvanceDelaySeconds,
        3,
        reason: 'raw=$raw',
      );
    }
  });

  test('学习页显示条件默认 1 个，可往返序列化且非法值回退默认', () {
    expect(const FavoriteReviewSettings().studyPageMinDueCount, 1);
    final json = const FavoriteReviewSettings(
      studyPageMinDueCount: 20,
    ).toJson();
    expect(FavoriteReviewSettings.fromJson(json).studyPageMinDueCount, 20);
    for (final raw in <Object?>[null, 0, -1, 501, '5']) {
      expect(
        FavoriteReviewSettings.fromJson({
          'studyPageMinDueCount': raw,
        }).studyPageMinDueCount,
        1,
      );
    }
  });
}
