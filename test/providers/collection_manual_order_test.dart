import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart' as db;
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/features/manual_order/collection_order_key.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Collection collection(String id, {int day = 1, bool pinned = false}) =>
      Collection(
        id: id,
        name: id,
        createdDate: DateTime(2026, 1, day),
        isPinned: pinned,
      );

  group('合集列表手动顺序', () {
    test('新合集排在最前，置顶合集始终在前', () {
      final state = CollectionState(
        rawCollections: [
          collection('a'),
          collection('b'),
          collection('pinned', pinned: true),
          collection('new', day: 9),
        ],
        sortType: CollectionSortType.manual,
        manualOrder: const ['local:b', 'local:a', 'local:pinned'],
      );

      expect(state.collections.map((c) => c.id), ['pinned', 'new', 'b', 'a']);
    });
  });

  group('持久化', () {
    late db.AppDatabase database;
    late ProviderContainer container;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      database = db.AppDatabase(
        NativeDatabase.memory(setup: db.configureAppDatabaseConnection),
      );
      container = ProviderContainer(
        overrides: [appDatabaseProvider.overrideWithValue(database)],
      );
      final now = DateTime(2026);
      for (final (index, id) in ['c1', 'c2', 'c3'].indexed) {
        await database.collectionDao.upsert(
          db.CollectionsCompanion.insert(
            id: id,
            name: id,
            createdDate: DateTime(2026, 1, index + 1),
            updatedAt: now,
          ),
        );
      }
      for (final id in ['a1', 'a2', 'a3']) {
        await database
            .into(database.audioItems)
            .insert(
              db.AudioItemsCompanion.insert(
                id: id,
                name: id,
                audioPath: Value('audios/$id.mp3'),
                addedDate: now,
                updatedAt: now,
              ),
            );
      }
      await database.collectionDao.addAudios('c1', ['a1', 'a2', 'a3']);
      await container.read(collectionListProvider.notifier).loadCollections();
    });

    tearDown(() async {
      container.dispose();
      await database.close();
    });

    CollectionList notifier() =>
        container.read(collectionListProvider.notifier);
    CollectionState state() => container.read(collectionListProvider);
    CollectionItemOrderMode mode() =>
        state().rawCollections.firstWhere((c) => c.id == 'c1').itemOrderMode;

    test('首次选择手动排序沿用当前顺序，切换后再切回可恢复', () async {
      await notifier().setSortType(CollectionSortType.manual);
      expect(state().collections.map((c) => c.id), ['c3', 'c2', 'c1']);

      final reordered = [
        for (final id in ['c2', 'c1', 'c3'])
          state().rawCollections.firstWhere((c) => c.id == id),
      ];
      await notifier().reorderCollections(reordered);
      await notifier().setSortType(CollectionSortType.nameAsc);
      expect(state().collections.map((c) => c.id), ['c1', 'c2', 'c3']);

      await notifier().setSortType(CollectionSortType.manual);
      expect(state().collections.map((c) => c.id), ['c2', 'c1', 'c3']);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList('collection_manual_order'),
        reordered.map(CollectionOrderKey.of),
      );
    });

    test('文件顺序写库后重新加载保持不变，且不影响合集更新时间', () async {
      final updatedAt = state().rawCollections.first.updatedAt;
      await notifier().activateManualItemOrder('c1', ['a3', 'a2', 'a1']);
      await notifier().reorderItems('c1', ['a2', 'a3', 'a1']);
      await notifier().loadCollections();

      expect(state().getAudioIds('c1'), ['a2', 'a3', 'a1']);
      expect(mode(), CollectionItemOrderMode.manual);
      expect(state().rawCollections.first.updatedAt, updatedAt);
    });

    test('停用后保留顺序，再次启用不被当前显示顺序覆盖', () async {
      await notifier().activateManualItemOrder('c1', ['a2', 'a3', 'a1']);
      await notifier().deactivateManualItemOrder('c1');
      expect(mode(), CollectionItemOrderMode.manualInactive);

      await notifier().activateManualItemOrder('c1', ['a1', 'a2', 'a3']);
      expect(state().getAudioIds('c1'), ['a2', 'a3', 'a1']);
    });

    test('加载期间拖拽不会被旧数据覆盖', () async {
      final loading = notifier().loadCollections();
      await notifier().reorderItems('c1', ['a3', 'a1', 'a2']);
      await loading;

      expect(state().getAudioIds('c1'), ['a3', 'a1', 'a2']);
      expect(mode(), CollectionItemOrderMode.manual);
    });

    test('重复加入已有文件保持位置，新文件追加到末尾', () async {
      await notifier().reorderItems('c1', ['a3', 'a1', 'a2']);
      await database.collectionDao.addAudios('c1', ['a3']);
      expect(await database.collectionDao.getAudioIds('c1'), [
        'a3',
        'a1',
        'a2',
      ]);
    });

    test('写库失败时恢复数据库中的顺序并抛出', () async {
      await database.customStatement(
        'CREATE TRIGGER block_order BEFORE UPDATE ON collection_audio_items '
        "BEGIN SELECT RAISE(ABORT, 'blocked'); END",
      );

      await expectLater(
        notifier().reorderItems('c1', ['a3', 'a2', 'a1']),
        throwsA(anything),
      );
      expect(state().getAudioIds('c1'), ['a1', 'a2', 'a3']);
      expect(mode(), CollectionItemOrderMode.automatic);
    });
  });
}
