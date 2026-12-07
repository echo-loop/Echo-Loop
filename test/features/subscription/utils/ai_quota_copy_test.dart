/// AI 额度提示文案映射测试。
library;

import 'package:echo_loop/features/subscription/models/premium_feature.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/utils/ai_quota_copy.dart';
import 'package:echo_loop/l10n/app_localizations_en.dart';
import 'package:echo_loop/l10n/app_localizations_zh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('每个 AI 功能都生成对应的中文额度用尽标题', () {
    final l10n = AppLocalizationsZh();
    final expected = <PremiumFeature, String>{
      PremiumFeature.aiTranslation: '本月 AI 翻译免费额度已用完',
      PremiumFeature.aiAnalysis: '本月 AI 句子解析免费额度已用完',
      PremiumFeature.aiSenseGroup: '本月 AI 句子意群拆分免费额度已用完',
      PremiumFeature.aiWordAnalysis: '本月 AI 词汇解析免费额度已用完',
      PremiumFeature.aiTranscription: '本月 AI 转录免费额度已用完',
      PremiumFeature.aiChat: '本月 AI 助手免费额度已用完',
      PremiumFeature.aiRetellReview: '本月 AI 复述评估免费额度已用完',
    };

    for (final entry in expected.entries) {
      expect(aiQuotaExceededTitleFor(l10n, entry.key), entry.value);
    }
  });

  test('英文标题与无功能标识的兼容兜底', () {
    final l10n = AppLocalizationsEn();

    expect(
      aiQuotaExceededTitleFor(l10n, PremiumFeature.aiTranscription),
      "This month's free AI subtitle transcription quota is used up",
    );
    expect(
      aiQuotaExceededTitleFor(l10n, null),
      "This month's free AI quota is used up",
    );
  });

  test('付费套餐用使用频率过高说明限制，并给出恢复时间', () {
    final zh = AppLocalizationsZh();
    final en = AppLocalizationsEn();

    expect(
      aiQuotaPaidTitleFor(zh, PremiumFeature.aiListenRepeat),
      '本周期 云端识别使用过于频繁',
    );
    expect(
      zh.aiQuotaPaidResetMessage('1月1日周五'),
      '当前套餐的 AI 服务使用已超出本周期限制，将于 1月1日周五 恢复。',
    );
    expect(
      aiQuotaPaidTitleFor(en, PremiumFeature.aiListenRepeat),
      'High usage of Cloud recognition this period',
    );
    expect(
      en.aiQuotaPaidResetMessage('Friday, January 1'),
      "Your plan's AI usage has exceeded this period's limit. It resets on Friday, January 1.",
    );
  });

  test('升级文案不承诺无限 AI 用量', () {
    final zh = AppLocalizationsZh();
    final en = AppLocalizationsEn();

    expect(zh.aiQuotaExceededMessage, '升级会员即可继续使用此 AI 功能。');
    expect(
      en.aiQuotaExceededMessage,
      'Upgrade to continue using this AI feature.',
    );
    expect(zh.premiumTagline, 'AI 辅助学习，提升效率。');
    expect(en.premiumTagline, 'AI tools to support your learning');
  });

  test('免费版禁用态按功能生成中英文标题与说明', () {
    final zh = AppLocalizationsZh();
    final en = AppLocalizationsEn();

    expect(
      aiQuotaTitleFor(
        zh,
        PremiumFeature.aiTranslation,
        AiQuotaRejectionReason.unsupportedForFreePlan,
      ),
      '免费版暂不支持 AI 翻译',
    );
    expect(
      aiQuotaMessageFor(zh, AiQuotaRejectionReason.unsupportedForFreePlan),
      '升级会员，解锁该功能和更多 AI 功能。',
    );
    expect(
      aiQuotaTitleFor(
        en,
        PremiumFeature.aiChat,
        AiQuotaRejectionReason.unsupportedForFreePlan,
      ),
      "The free plan doesn't support AI assistant",
    );
    expect(
      aiQuotaTitleFor(zh, null, AiQuotaRejectionReason.unsupportedForFreePlan),
      '免费版暂不支持此 AI 功能',
    );
  });

  test('功能关闭态不使用免费版额度或升级文案', () {
    final zh = AppLocalizationsZh();
    final en = AppLocalizationsEn();

    expect(
      aiQuotaTitleFor(zh, null, AiQuotaRejectionReason.featureDisabled),
      '该 AI 功能当前已关闭',
    );
    expect(
      aiQuotaMessageFor(zh, AiQuotaRejectionReason.featureDisabled),
      '此功能暂不可用。',
    );
    expect(
      aiQuotaTitleFor(en, null, AiQuotaRejectionReason.featureDisabled),
      'This AI feature is currently disabled',
    );
  });
}
