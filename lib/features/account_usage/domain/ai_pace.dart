import 'account_usage.dart';

/// 仅比较同一自然日、同一计费周期内的增量，避免把昨天的消耗计入今天。
bool needsPaceReminder(
  AccountUsage usage,
  DateTime now,
  Map<String, int> baseline,
) {
  if (!const {'paid', 'plus', 'premium'}.contains(usage.plan.toLowerCase())) {
    return false;
  }
  const dailyAverageMultiplier = 3;
  var fast = false;
  for (final period in usage.periods) {
    final limit = period.limit;
    final reset = period.resetAt.toUtc();
    if (limit == null || limit <= 0 || !reset.isAfter(now)) continue;
    if (period.used >= limit) return false;
    final days = switch (period.type) {
      'weekly' => 7,
      'monthly' => DateTime.utc(reset.year, reset.month, 0).day,
      _ => 0,
    };
    if (days == 0) continue;
    final key = '${period.type}:${reset.millisecondsSinceEpoch}';
    final start = baseline[key];
    if (start == null || start > period.used) {
      baseline[key] = period.used;
    } else if (period.used - start >= limit / days * dailyAverageMultiplier) {
      fast = true;
    }
  }
  return fast;
}
