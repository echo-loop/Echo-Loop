import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/analytics/analytics_channel.dart';
import 'package:echo_loop/analytics/analytics_service.dart';
import 'package:echo_loop/analytics/consent_manager.dart';
import 'package:echo_loop/analytics/models/event_names.dart';
import 'package:echo_loop/features/usage/usage_event.dart';
import 'package:echo_loop/features/usage/usage_tracker.dart';

class _RecordingChannel implements AnalyticsChannel {
  final List<({String name, Map<String, Object>? params})> events = [];

  @override
  Future<void> initialize() async {}

  @override
  Future<void> logEvent(String name, Map<String, Object>? parameters) async {
    events.add((name: name, params: parameters));
  }

  @override
  Future<void> setUserId(String? id) async {}

  @override
  Future<void> setUserProperty(String name, String? value) async {}

  @override
  Future<void> setUserProperties(Map<String, String?> properties) async {}

  @override
  Future<void> registerSuperProperties(Map<String, Object> properties) async {}

  @override
  Future<void> unregisterSuperProperty(String name) async {}
}

void main() {
  group('UsageTracker', () {
    late SharedPreferences prefs;
    late _RecordingChannel channel;
    late ConsentManager consent;
    late UsageTracker tracker;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      channel = _RecordingChannel();
      consent = ConsentManager(prefs);
      tracker = UsageTracker(
        analytics: AnalyticsService(channel: channel, consent: consent),
      );
    });

    test('record 上报已授权的使用事件', () async {
      await tracker.record(
        UsageEvent.translationTapped,
        analyticsParams: {EventParams.audioId: 'audio-1'},
      );

      expect(channel.events, hasLength(1));
      expect(channel.events.single.name, Events.translationRequested);
      expect(channel.events.single.params?[EventParams.audioId], 'audio-1');
    });

    test('撤回统计授权后不再上报', () async {
      await consent.revokeConsent();

      await tracker.record(UsageEvent.analysisTapped);

      expect(channel.events, isEmpty);
    });
  });
}
