import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_preferences/domain/user_preferences_sync_events.dart';
import 'package:echo_loop/providers/sense_group_playback_speed_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('修改后立即生效、通知同步，重启后仍保留', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    ProviderContainer newContainer() {
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      return container;
    }

    var syncNotifications = 0;
    final subscription = userPreferencesSyncEvents.changes.listen(
      (_) => syncNotifications++,
    );
    addTearDown(subscription.cancel);

    final container = newContainer();
    expect(container.read(senseGroupPlaybackSpeedProvider), 1.0);
    await container
        .read(senseGroupPlaybackSpeedProvider.notifier)
        .setSpeed(0.6);
    await Future<void>.delayed(Duration.zero);

    expect(container.read(senseGroupPlaybackSpeedProvider), 0.6);
    expect(syncNotifications, 1);
    expect(newContainer().read(senseGroupPlaybackSpeedProvider), 0.6);
  });
}
