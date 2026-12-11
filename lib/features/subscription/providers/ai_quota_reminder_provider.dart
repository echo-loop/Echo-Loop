/// 积分提醒冷却时间的本地持久化。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import '../services/ai_quota_reminder_store.dart';

final aiQuotaReminderStoreProvider = Provider<AiQuotaReminderStore>((ref) {
  return AiQuotaReminderStore(ref.read(sharedPreferencesProvider));
});
