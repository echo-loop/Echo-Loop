import 'dart:io';

import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/english_level/data/english_level_store.dart';
import 'package:echo_loop/features/english_level/domain/english_level.dart';
import 'package:echo_loop/features/english_level/providers/english_level_provider.dart';
import 'package:echo_loop/features/local_account/application/local_data_reset.dart';
import 'package:echo_loop/features/onboarding_survey/providers/onboarding_survey_provider.dart'
    show sharedPreferencesProvider;
import 'package:echo_loop/features/user_sync/application/user_sync_service.dart';
import 'package:echo_loop/features/user_sync/providers/user_sync_providers.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/media_engine/media_engine_provider.dart';
import 'package:echo_loop/services/bundled_example_installer.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_providers.dart';
import '../../helpers/shared/fake_media_player_backend.dart';

class _SyncService extends Mock implements UserSyncService {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('收藏查询流已暂停时仍能清空真实数据库，并重新安装内置示例', () async {
    final root = await Directory.systemTemp.createTemp('local-data-reset-');
    appDataDirectoryOverride = root;
    SharedPreferences.setMockInitialValues({
      BundledExampleInstaller.installedPreferenceKey: true,
    });
    final preferences = await SharedPreferences.getInstance();
    final sync = _SyncService();
    when(sync.suspendForDatabaseReplacement).thenAnswer((_) async {});
    final oldDatabase = AppDatabase(openConnectionWithName('echo_loop.db'));
    initAppDatabase(oldDatabase);
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        sharedPreferencesProvider.overrideWithValue(preferences),
        userSyncServiceProvider.overrideWithValue(sync),
        mediaBackendFactoryProvider.overrideWithValue(
          FakeMediaPlayerBackend.new,
        ),
      ]),
    );
    addTearDown(() async {
      container.dispose();
      await closeCurrentDatabase();
      appDataDirectoryOverride = null;
      await root.delete(recursive: true);
    });
    await oldDatabase
        .into(oldDatabase.audioItems)
        .insert(
          AudioItemsCompanion.insert(
            id: 'old-account-item',
            name: '旧账号素材',
            addedDate: DateTime(2026),
            updatedAt: DateTime(2026),
          ),
        );
    container.read(englishLevelProvider.notifier).setManually(EnglishLevel.b1);
    final userFile = File(p.join(root.path, 'audios', 'old.m4a'));
    await userFile.create(recursive: true);
    final subscription = container.listen(bookmarkListProvider, (_, _) {});
    await container.read(bookmarkListProvider.future);
    subscription.pause();

    await resetLocalData(container).timeout(const Duration(seconds: 20));

    verify(sync.suspendForDatabaseReplacement).called(1);
    expect(await userFile.exists(), isFalse);
    expect(container.read(englishLevelProvider), isNull);
    expect(EnglishLevelStore(preferences).read(), isNull);
    expect(container.read(appDatabaseProvider), isNot(same(oldDatabase)));
    final ids = container
        .read(audioLibraryProvider)
        .audioItems
        .map((item) => item.id);
    expect(ids, isNotEmpty);
    expect(ids, isNot(contains('old-account-item')));
  });
}
