import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/cloud_drive/cloud_source.dart';
import 'package:echo_loop/features/cloud_drive/cloud_subscriptions.dart';
import 'package:echo_loop/models/collection.dart' show CloudFolder;
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/mock_providers.dart' show usageOverride;

class _Folder extends Fake implements CloudSource {
  @override
  Future<List<CloudMedia>> list(CloudFolder folder) async => [
    (
      uri: Uri.parse('cloud://baidu/1/2.mp3'),
      subtitle: Uri.parse('cloud://baidu/1/3.srt'),
      name: '第一课.mp3',
      modified: DateTime(2026, 5),
    ),
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('刷新目录沿用同步写入的占位条目并补全资料，内存列表落后时也不重复创建', () async {
    SharedPreferences.setMockInitialValues({});
    final database = db.AppDatabase(
      NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(database),
        usageOverride(),
        cloudSourcesProvider.overrideWithValue({'baidu': _Folder()}),
      ],
    );
    addTearDown(() async {
      container.dispose();
      await database.close();
    });
    final now = DateTime(2026);
    await database.collectionDao.upsert(
      db.CollectionsCompanion.insert(
        id: 'drive',
        name: 'BBC',
        createdDate: now,
        updatedAt: now,
        source: const Value('cloudDrive'),
        cloudProvider: const Value('baidu'),
        cloudAccountId: const Value('1'),
        cloudFolderPath: const Value('/BBC'),
      ),
    );
    await container.read(audioLibraryProvider.notifier).loadLibrary();
    await container.read(collectionListProvider.notifier).loadCollections();
    // 同步在列表加载之后写入占位条目，名称未知时为文件 ID。
    await database.audioItemDao.upsert(
      db.AudioItemsCompanion.insert(
        id: 'placeholder',
        name: '2.mp3',
        addedDate: now,
        updatedAt: now,
        podcastEpisodeGuid: const Value('cloud://baidu/1/2.mp3'),
        podcastEnclosureUrl: const Value('cloud://baidu/1/2.mp3'),
      ),
    );
    await database.collectionDao.addAudio('drive', 'placeholder');

    await container.read(cloudSubscriptionsProvider).refresh('drive');

    final item = await database.select(database.audioItems).getSingle();
    expect(item.id, 'placeholder');
    expect(item.name, '第一课.mp3');
    expect(item.originalDate, DateTime(2026, 5));
    expect(item.podcastTranscriptUrl, 'cloud://baidu/1/3.srt');
    expect(await database.collectionDao.getAudioIds('drive'), ['placeholder']);
  });
}
