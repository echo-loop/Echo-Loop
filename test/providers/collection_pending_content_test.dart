// 合集列表加载测试：待补全的社区订阅在资料补全前不进入资源库状态，补全完成后才出现。
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_providers.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection),
    );
    container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        appDatabaseProvider.overrideWithValue(db),
      ]),
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  List<String> loadedIds() => container
      .read(collectionListProvider)
      .rawCollections
      .map((collection) => collection.id)
      .toList();

  test('待补全的社区订阅不进入资源库状态，补全完成后出现并带上真实名称', () async {
    final now = DateTime(2026, 1, 1);
    await db.collectionDao.upsert(
      CollectionsCompanion(
        id: const Value('local'),
        name: const Value('本地合集'),
        createdDate: Value(now),
        updatedAt: Value(now),
      ),
    );
    await db.collectionDao.upsert(
      CollectionsCompanion(
        id: const Value('remote-1'),
        name: const Value('共享合集（资料待补全）'),
        createdDate: Value(now),
        updatedAt: Value(now),
        source: const Value('community'),
        remoteId: const Value('remote-1'),
        communityContentPending: const Value(true),
      ),
    );
    final notifier = container.read(collectionListProvider.notifier);

    await notifier.loadCollections();
    expect(loadedIds(), ['local']);

    // 内容补全在同一事务中写入名称并清除待补全标记，之后重新加载即可见。
    await (db.update(
      db.collections,
    )..where((t) => t.id.equals('remote-1'))).write(
      const CollectionsCompanion(
        name: Value('大英四听力真题'),
        communityContentPending: Value(false),
      ),
    );
    await notifier.loadCollections();

    final remote = container
        .read(collectionListProvider)
        .rawCollections
        .singleWhere((collection) => collection.id == 'remote-1');
    expect(loadedIds(), unorderedEquals(['local', 'remote-1']));
    expect(remote.name, '大英四听力真题');
  });
}
