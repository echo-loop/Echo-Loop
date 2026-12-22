import 'package:echo_loop/features/manual_order/collection_list_preferences.dart';
import 'package:echo_loop/features/manual_order/collection_order_key.dart';
import 'package:echo_loop/features/manual_order/manual_order.dart';
import 'package:echo_loop/features/user_preferences/data/local_user_preferences_store.dart';
import 'package:echo_loop/features/user_preferences/domain/user_preferences_document.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('mergeManualOrder', () {
    test('未参与排序的条目留在原位', () {
      expect(
        mergeManualOrder(
          previous: ['a', 'hidden', 'b', 'c'],
          reordered: ['c', 'a', 'b'],
        ),
        ['c', 'hidden', 'a', 'b'],
      );
    });

    test('新条目保持在新顺序中的相对位置', () {
      expect(
        mergeManualOrder(previous: ['a', 'b'], reordered: ['new', 'b', 'a']),
        ['new', 'b', 'a'],
      );
    });

    test('没有历史顺序时直接采用新顺序', () {
      expect(mergeManualOrder(previous: [], reordered: ['b', 'a']), ['b', 'a']);
    });
  });

  group('CollectionOrderKey', () {
    Collection podcast(String id) => Collection(
      id: id,
      name: 'P',
      createdDate: DateTime(2026),
      source: CollectionSource.podcast,
      podcastInputUrl: 'https://example.com/feed.xml',
    );

    test('同一订阅在不同设备上的标识一致，自建合集只在本机有效', () {
      final key = CollectionOrderKey.of(podcast('device-a'));
      expect(key, CollectionOrderKey.of(podcast('device-b')));
      expect(CollectionOrderKey.isSynced(key), isTrue);

      final local = CollectionOrderKey.of(
        Collection(id: 'c1', name: 'L', createdDate: DateTime(2026)),
      );
      expect(local, 'local:c1');
      expect(CollectionOrderKey.isSynced(local), isFalse);
    });
  });

  group('合集排序随偏好同步', () {
    Future<SharedPreferences> preferences(Map<String, Object> values) {
      SharedPreferences.setMockInitialValues(values);
      return SharedPreferences.getInstance();
    }

    Map<String, Object?> lists(SharedPreferences prefs) =>
        LocalUserPreferencesStore(prefs).capture().preferences['lists']!
            as Map<String, Object?>;

    UserPreferencesDocument document(Map<String, Object?> lists) =>
        UserPreferencesDocument({'lists': lists});

    test('只上传订阅类合集的顺序', () async {
      final prefs = await preferences({});
      final stored = CollectionListPreferences(prefs);
      await stored.saveSortType('manual');
      await stored.saveManualOrder(['local:1', 'sub:a', 'local:2', 'sub:b']);

      expect(lists(prefs)['collectionSortType'], 'manual');
      expect(lists(prefs)['collectionOrder'], ['sub:a', 'sub:b']);
    });

    test('旧版本留下的排序方式不上传，云端没有时也不清除', () async {
      final prefs = await preferences({'collection_sort_type': 'nameAsc'});

      expect(lists(prefs).containsKey('collectionSortType'), isFalse);
      expect(lists(prefs).containsKey('collectionOrder'), isFalse);

      await LocalUserPreferencesStore(prefs).apply(document({}));
      expect(CollectionListPreferences(prefs).sortType, 'nameAsc');
    });

    test('应用云端顺序后自建合集留在原位，再次读取与云端一致', () async {
      final prefs = await preferences({
        'collection_manual_order': ['local:1', 'sub:a', 'local:2', 'sub:b'],
      });
      const remote = ['sub:b', 'sub:c', 'sub:a'];

      await LocalUserPreferencesStore(prefs).apply(
        document({'collectionSortType': 'manual', 'collectionOrder': remote}),
      );

      expect(CollectionListPreferences(prefs).manualOrder, [
        'local:1',
        'sub:b',
        'local:2',
        'sub:c',
        'sub:a',
      ]);
      expect(lists(prefs)['collectionOrder'], remote);
      expect(lists(prefs)['collectionSortType'], 'manual');
    });

    test('切换到没有排序数据的账号时清除订阅顺序，保留自建合集顺序', () async {
      final prefs = await preferences({
        'collection_sort_type': 'manual',
        'collection_sort_type_syncable': true,
        'collection_manual_order': ['local:1', 'sub:a'],
      });

      await LocalUserPreferencesStore(prefs)
          .apply(UserPreferencesDocument.empty);

      expect(CollectionListPreferences(prefs).sortType, isNull);
      expect(CollectionListPreferences(prefs).manualOrder, ['local:1']);
    });
  });
}
