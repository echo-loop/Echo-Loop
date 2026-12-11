import '../../analytics/analytics_service.dart';
import 'usage_event.dart';

/// 根据用户的统计授权上报使用事件。
class UsageTracker {
  UsageTracker({required AnalyticsService analytics}) : _analytics = analytics;

  final AnalyticsService _analytics;

  Future<void> record(
    UsageEvent event, {
    Map<String, Object>? analyticsParams,
  }) => _analytics.track(event.analyticsName, analyticsParams);
}
