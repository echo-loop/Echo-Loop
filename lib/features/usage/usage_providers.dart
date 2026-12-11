import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../analytics/analytics_providers.dart';
import 'usage_tracker.dart';

final usageTrackerProvider = Provider<UsageTracker>((ref) {
  return UsageTracker(analytics: ref.watch(analyticsServiceProvider));
});
