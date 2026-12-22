// 手动排序交互：资源库合集列表与自建合集内的文件列表。
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/screens/collection_detail_screen.dart';
import 'package:echo_loop/screens/library_screen.dart';
import 'package:echo_loop/widgets/audio_list_view.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

final _handles = find.byKey(const ValueKey('reorder_drag_handle'));

/// 不写库的合集列表，只验证页面交互。
class _InMemoryCollectionList extends TestCollectionList {
  _InMemoryCollectionList(super.initialState);

  @override
  Future<void> activateManualItemOrder(
    String collectionId,
    List<String> displayedItemIds,
  ) => reorderItems(collectionId, displayedItemIds);

  @override
  Future<void> reorderItems(
    String collectionId,
    List<String> reorderedIds,
  ) async {
    state = state.copyWith(
      rawCollections: [
        for (final c in state.rawCollections)
          c.copyWith(itemOrderMode: CollectionItemOrderMode.manual),
      ],
      audioIdsMap: {collectionId: reorderedIds},
    );
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Collection collection(String id, int day, {bool pinned = false}) =>
      Collection(
        id: id,
        name: id,
        createdDate: DateTime(2026, 1, day),
        isPinned: pinned,
      );

  Future<void> chooseManualOrder(WidgetTester tester, Finder button) async {
    await tester.tap(button);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Manual Order'));
    await tester.pumpAndSettle();
  }

  Future<void> dragHandle(WidgetTester tester, int index, double dy) async {
    final gesture = await tester.startGesture(
      tester.getCenter(_handles.at(index)),
    );
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, dy / 10));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  /// 在条目标题处按住 [hold] 后拖动；[jitter] 模拟按住期间的轻微移动。
  Future<void> dragItem(
    WidgetTester tester,
    Finder item,
    double dy, {
    required PointerDeviceKind kind,
    required Duration hold,
    Offset jitter = Offset.zero,
  }) async {
    final gesture = await tester.startGesture(
      tester.getCenter(item),
      kind: kind,
    );
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.moveBy(jitter);
    await tester.pump(hold);
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(Offset(0, dy / 10));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await gesture.up();
    await tester.pumpAndSettle();
  }

  // 触屏需长按，避免与滚动冲突；鼠标不靠拖动滚动，按住后停顿或直接拖动都可以。
  const itemDrags = [
    (
      name: '触屏长按',
      kind: PointerDeviceKind.touch,
      hold: Duration(milliseconds: 500),
      jitter: Offset(3, 3),
    ),
    (
      name: '鼠标长按',
      kind: PointerDeviceKind.mouse,
      hold: Duration(milliseconds: 600),
      jitter: Offset(3, 3),
    ),
    (
      name: '鼠标直接拖动',
      kind: PointerDeviceKind.mouse,
      hold: Duration.zero,
      jitter: Offset.zero,
    ),
  ];

  group('资源库', () {
    Future<ProviderContainer> pumpLibrary(
      WidgetTester tester,
      List<Collection> collections,
    ) async {
      await tester.pumpWidget(
        createTestScreen(
          const LibraryScreen(),
          overrides: [
            collectionListProvider.overrideWith(
              () => _InMemoryCollectionList(
                CollectionState(rawCollections: collections),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
      return ProviderScope.containerOf(
        tester.element(find.byType(LibraryScreen)),
      );
    }

    final sortButton = find.byWidgetPredicate(
      (widget) => widget is PopupMenuButton<CollectionSortType>,
    );

    testWidgets('选择手动排序后拖动手柄调整顺序，完成后恢复普通列表', (tester) async {
      final container = await pumpLibrary(tester, [
        collection('A', 3),
        collection('B', 2),
        collection('C', 1),
      ]);
      await chooseManualOrder(tester, sortButton);
      expect(_handles, findsNWidgets(3));
      expect(find.byIcon(Icons.more_horiz), findsNothing);

      await dragHandle(tester, 0, 400);
      Iterable<String> order() =>
          container.read(collectionListProvider).collections.map((c) => c.id);
      expect(order(), ['B', 'C', 'A']);

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(_handles, findsNothing);
      expect(find.byIcon(Icons.more_horiz), findsNWidgets(3));
      expect(order(), ['B', 'C', 'A']);
    });

    for (final drag in itemDrags) {
      testWidgets('${drag.name}条目可调整顺序', (tester) async {
        final container = await pumpLibrary(tester, [
          collection('item-A', 3),
          collection('item-B', 2),
          collection('item-C', 1),
        ]);
        await chooseManualOrder(tester, sortButton);
        await dragItem(
          tester,
          find.text('item-A'),
          400,
          kind: drag.kind,
          hold: drag.hold,
          jitter: drag.jitter,
        );
        expect(
          container.read(collectionListProvider).collections.map((c) => c.id),
          ['item-B', 'item-C', 'item-A'],
        );
      });
    }

    testWidgets('触屏快速滑动条目只滚动列表，不改变顺序', (tester) async {
      final container = await pumpLibrary(tester, [
        for (var i = 0; i < 40; i++) collection('item-$i', 40 - i),
      ]);
      await chooseManualOrder(tester, sortButton);
      List<String> order() => [
        for (final c in container.read(collectionListProvider).collections)
          c.id,
      ];
      final before = order();
      final top = tester.getTopLeft(find.text('item-3')).dy;
      await tester.drag(find.text('item-3'), const Offset(0, -100));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.text('item-3')).dy, lessThan(top));
      expect(order(), before);
    });

    testWidgets('普通合集拖过置顶区时停在边界', (tester) async {
      final container = await pumpLibrary(tester, [
        collection('P', 1, pinned: true),
        collection('A', 3),
        collection('B', 2),
      ]);
      await chooseManualOrder(tester, sortButton);
      await dragHandle(tester, 2, -500);

      expect(
        container.read(collectionListProvider).collections.map((c) => c.id),
        ['P', 'B', 'A'],
      );
    });

    testWidgets('拖到底部时自动滚动，进出排序模式保持滚动位置', (tester) async {
      await pumpLibrary(tester, [
        for (var i = 0; i < 40; i++) collection('item-$i', 40 - i),
      ]);
      double offset() => tester
          .state<ScrollableState>(
            find
                .ancestor(
                  of: find.textContaining('item-').first,
                  matching: find.byType(Scrollable),
                )
                .first,
          )
          .position
          .pixels;

      await tester.drag(find.text('item-3'), const Offset(0, -300));
      await tester.pumpAndSettle();
      final before = offset();
      expect(before, greaterThan(0));

      await chooseManualOrder(tester, sortButton);
      expect(offset(), before);

      final handle = _handles.hitTestable();
      final gesture = await tester.startGesture(tester.getCenter(handle.first));
      await tester.pump(const Duration(milliseconds: 50));
      final bottom = tester.getSize(find.byType(MaterialApp)).height - 5;
      await gesture.moveTo(Offset(tester.getCenter(handle.first).dx, bottom));
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(offset(), greaterThan(before));

      final afterDrag = offset();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(offset(), afterDrag);
    });
  });

  group('合集详情', () {
    final items = [
      for (final (index, id) in ['a1', 'a2', 'a3'].indexed)
        AudioItem(
          id: id,
          name: id,
          audioPath: 'audios/$id.mp3',
          addedDate: DateTime(2026, 1, 9 - index),
        ),
    ];

    Future<void> pumpDetail(
      WidgetTester tester,
      CollectionSource source,
    ) async {
      await tester.pumpWidget(
        createTestScreen(
          const CollectionDetailScreen(collectionId: 'c1'),
          overrides: [
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: items)),
            ),
            collectionListProvider.overrideWith(
              () => _InMemoryCollectionList(
                CollectionState(
                  rawCollections: [
                    Collection(
                      id: 'c1',
                      name: '合集',
                      createdDate: DateTime(2026),
                      source: source,
                      podcastMetaJson: '{}',
                    ),
                  ],
                  audioIdsMap: const {
                    'c1': ['a1', 'a2', 'a3'],
                  },
                ),
              ),
            ),
          ],
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('自建合集可拖动文件，系统返回先退出排序模式', (tester) async {
      await pumpDetail(tester, CollectionSource.local);
      await chooseManualOrder(tester, find.byType(AudioSortButton));
      await dragHandle(tester, 0, 400);

      final container = ProviderScope.containerOf(
        tester.element(find.byType(CollectionDetailScreen)),
      );
      expect(container.read(collectionListProvider).getAudioIds('c1'), [
        'a2',
        'a3',
        'a1',
      ]);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(CollectionDetailScreen), findsOneWidget);
      expect(_handles, findsNothing);
      expect(
        tester.getTopLeft(find.text('a2')).dy,
        lessThan(tester.getTopLeft(find.text('a1')).dy),
      );
    });

    for (final drag in itemDrags) {
      testWidgets('${drag.name}文件可调整顺序', (tester) async {
        await pumpDetail(tester, CollectionSource.local);
        await chooseManualOrder(tester, find.byType(AudioSortButton));
        await dragItem(
          tester,
          find.text('a1'),
          400,
          kind: drag.kind,
          hold: drag.hold,
          jitter: drag.jitter,
        );
        final container = ProviderScope.containerOf(
          tester.element(find.byType(CollectionDetailScreen)),
        );
        expect(container.read(collectionListProvider).getAudioIds('c1'), [
          'a2',
          'a3',
          'a1',
        ]);
      });
    }

    for (final source in [
      CollectionSource.community,
      CollectionSource.podcast,
      CollectionSource.cloudDrive,
    ]) {
      testWidgets('${source.name} 合集不提供手动排序', (tester) async {
        await pumpDetail(tester, source);
        await tester.tap(find.byType(AudioSortButton));
        await tester.pumpAndSettle();
        expect(find.text('Name (A-Z)'), findsOneWidget);
        expect(find.text('Manual Order'), findsNothing);
      });
    }
  });
}
