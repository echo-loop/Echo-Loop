import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_sync/domain/initial_sync_plan.dart';
import 'package:echo_loop/features/user_sync/domain/user_sync_settings.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_settings_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('UserSyncSettings', () {
    test('默认关闭，开启后同步订阅的合集与学习时长', () {
      const settings = UserSyncSettings();
      expect(settings.isEnabled, isFalse);
      expect(settings.categories, {
        UserSyncCategory.collections,
        UserSyncCategory.studyTime,
      });
    });

    test('订阅的合集包含社区共享合集、播客与网盘目录', () {
      expect(UserSyncCategory.collections.entityTypes, {
        'collection_subscription',
        'podcast_subscription',
        'cloud_drive_subscription',
      });
    });

    test('编码后可还原，未知类别忽略，格式错误抛出', () {
      final settings = const UserSyncSettings().copyWith(
        isEnabled: true,
        categories: {UserSyncCategory.favorites, UserSyncCategory.studyTime},
      );
      expect(UserSyncSettings.decode(settings.encode()), settings);
      expect(
        UserSyncSettings.decode(
          '{"enabled":false,"categories":["collections","future_category"]}',
        ).categories,
        {UserSyncCategory.collections},
      );
      expect(
        () => UserSyncSettings.decode('{"enabled":"yes","categories":[]}'),
        throwsFormatException,
      );
    });

    test('各类别的同步实体互不重叠', () {
      final all = <String>[
        for (final category in UserSyncCategory.values) ...category.entityTypes,
      ];
      expect(all.toSet(), hasLength(all.length));
    });
  });

  test('从计划中移除停止同步的实体，保留策略与其它实体', () {
    const plan = InitialSyncPlan(
      strategy: InitialSyncStrategy.cloud,
      entityTypes: {'collection_subscription', 'podcast_subscription'},
    );
    final excluded = plan.excludeEntities({'collection_subscription'});
    expect(excluded.strategy, InitialSyncStrategy.cloud);
    expect(excluded.entityTypes, {'podcast_subscription'});
    expect(
      InitialSyncPlan.decode(excluded.encode()).entityTypes,
      excluded.entityTypes,
    );
  });

  group('UserSyncSettingsNotifier', () {
    Future<ProviderContainer> containerWith(Map<String, Object> values) async {
      SharedPreferences.setMockInitialValues(values);
      final preferences = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(preferences)],
      );
      addTearDown(container.dispose);
      return container;
    }

    test('修改持久化，重建后读回', () async {
      final container = await containerWith({});
      final notifier = container.read(userSyncSettingsProvider.notifier);
      await notifier.setEnabled(true);
      await notifier.setCategory(UserSyncCategory.collections, false);
      final preferences = container.read(sharedPreferencesProvider);
      final stored = UserSyncSettings.decode(
        preferences.getString(userSyncSettingsPreferenceKey)!,
      );
      expect(stored.isEnabled, isTrue);
      expect(stored.categories, isNot(contains(UserSyncCategory.collections)));
      container.invalidate(userSyncSettingsProvider);
      expect(container.read(userSyncSettingsProvider), stored);
    });

    test('持久化内容损坏时回到默认设置', () async {
      final container = await containerWith({
        userSyncSettingsPreferenceKey: 'not-json',
      });
      expect(
        container.read(userSyncSettingsProvider),
        const UserSyncSettings(),
      );
    });
  });
}
