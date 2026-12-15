/// AI 额度提示文案映射测试。
library;

import 'package:echo_loop/features/subscription/models/premium_feature.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/utils/ai_quota_copy.dart';
import 'package:echo_loop/l10n/app_localizations_en.dart';
import 'package:echo_loop/l10n/app_localizations_zh.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('共享积分不足时，各功能使用同一提示', () {
    for (final feature in PremiumFeature.values) {
      expect(
        aiQuotaTitleFor(
          AppLocalizationsEn(),
          feature,
          AiQuotaRejectionReason.exhausted,
        ),
        'Not enough AI credits',
      );
      expect(
        aiQuotaTitleFor(
          AppLocalizationsZh(),
          feature,
          AiQuotaRejectionReason.exhausted,
        ),
        'AI 积分不足',
      );
    }
  });

  test('付费套餐显示共享积分恢复时间', () {
    expect(
      AppLocalizationsEn().aiQuotaPaidResetMessage('Friday, January 1'),
      'Your plan’s AI credits reset on Friday, January 1.',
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
    expect(zh.premiumTagline, '畅享 AI，学习无忧。');
    expect(en.premiumTagline, 'Enjoy AI. Learn worry-free.');
    expect(zh.premiumFairUseNote, '为保障公平使用，系统设有防滥用机制，正常学习不受影响。');
    expect(
      en.premiumFairUseNote,
      'Fair use limits apply to prevent abuse and ensure a reliable experience for everyone. Normal learning is unaffected.',
    );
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
