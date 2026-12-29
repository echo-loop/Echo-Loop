import 'package:echo_loop/features/community_collections/providers/community_tag_filter_provider.dart';
import 'package:echo_loop/features/community_collections/widgets/community_tag_filter_bar.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/models/media_tag.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/screens/collection_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

const _science = MediaTag(id: 'science', names: {'en': 'Science'});
const _history = MediaTag(id: 'history', names: {'en': 'History'});
const _film = MediaTag(id: 'film', names: {'en': 'Film'});
const _storageKey = '${CommunityTagFilter.storageKeyPrefix}c1';

AudioItem _item(String name, List<MediaTag> tags) => AudioItem(
  id: name,
  name: name,
  addedDate: DateTime(2026),
  remoteAudioId: 'remote-$name',
  communityTags: tags,
);

void main() {
  final tagged = [
    _item('Fossils', const [_science]),
    _item('Planets', const [_science]),
    _item('Pharaohs', const [_history]),
    _item('Acting', const [_film]),
    _item('Campus', const []),
  ];

  Future<SharedPreferences> pumpScreen(
    WidgetTester tester, {
    required List<AudioItem> items,
    List<String>? savedTagIds,
  }) async {
    SharedPreferences.setMockInitialValues({_storageKey: ?savedTagIds});
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      createTestScreen(
        const CollectionDetailScreen(collectionId: 'c1'),
        overrides: dedupeOverrides([
          sharedPreferencesProvider.overrideWithValue(preferences),
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: items)),
          ),
          collectionListProvider.overrideWith(
            () => TestCollectionList(
              CollectionState(
                rawCollections: [
                  Collection(
                    id: 'c1',
                    name: 'TPO',
                    createdDate: DateTime(2026),
                    source: CollectionSource.community,
                    remoteId: 'remote-c1',
                  ),
                ],
                audioIdsMap: {
                  'c1': [for (final item in items) item.id],
                },
              ),
            ),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    return preferences;
  }

  Finder chip(String id) => find.byKey(ValueKey('community-tag-$id'));

  testWidgets('可多选标签，显示带任一标签的素材并保存选择，点全部恢复', (tester) async {
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final preferences = await pumpScreen(tester, items: tagged);
    expect(find.text('All 5'), findsOneWidget);
    expect(find.text('Science 2'), findsOneWidget);
    expect(find.text('Campus'), findsOneWidget);

    await tester.tap(chip('science'));
    await tester.pumpAndSettle();
    expect(find.text('Fossils'), findsOneWidget);
    expect(find.text('Pharaohs'), findsNothing);

    await tester.tap(chip('history'));
    await tester.pumpAndSettle();
    expect(find.text('Fossils'), findsOneWidget);
    expect(find.text('Pharaohs'), findsOneWidget);
    expect(find.text('Acting'), findsNothing);
    expect(preferences.getStringList(_storageKey), ['science', 'history']);

    await tester.tap(chip('science'));
    await tester.pumpAndSettle();
    expect(find.text('Fossils'), findsNothing);

    await tester.tap(chip('all'));
    await tester.pumpAndSettle();
    expect(find.text('Campus'), findsOneWidget);
    expect(preferences.getStringList(_storageKey), isNull);
  });

  testWidgets('重新打开合集时恢复上次选择的标签', (tester) async {
    await pumpScreen(tester, items: tagged, savedTagIds: ['film']);
    expect(find.text('Acting'), findsOneWidget);
    expect(find.text('Fossils'), findsNothing);
  });

  testWidgets('保存的标签已不在合集中时显示全部', (tester) async {
    await pumpScreen(tester, items: tagged, savedTagIds: ['removed']);
    expect(find.text('Fossils'), findsOneWidget);
  });

  testWidgets('合集没有标签时不显示筛选栏', (tester) async {
    await pumpScreen(
      tester,
      items: [_item('Campus', const [])],
      savedTagIds: ['film'],
    );
    expect(find.byType(CommunityTagFilterBar), findsNothing);
    expect(find.text('Campus'), findsOneWidget);
  });

  testWidgets('搜索范围是整个合集，不受已选标签限制', (tester) async {
    await pumpScreen(tester, items: tagged, savedTagIds: ['film']);
    await tester.tap(find.byKey(const Key('collection_search_button')));
    await tester.pumpAndSettle();
    expect(find.byType(CommunityTagFilterBar), findsNothing);
    expect(find.text('Fossils'), findsOneWidget);
  });

  group('标签一行放不下时', () {
    final items = [
      for (var index = 0; index < 20; index++)
        _item('Lesson $index', [
          MediaTag(id: 'tag-$index', names: {'en': 'Category $index'}),
        ]),
    ];
    Finder panelChip(int index) =>
        find.byKey(ValueKey('community-tag-all-tags-tag-$index'));

    Future<void> openAndSelectTwo(WidgetTester tester) async {
      await pumpScreen(tester, items: items);
      final barHeight = tester
          .getSize(find.byType(CommunityTagFilterBar))
          .height;
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byType(CommunityTagFilterBar)).height,
        barHeight,
        reason: '弹窗不挤占列表',
      );
      await tester.tap(panelChip(8));
      await tester.pumpAndSettle();
      await tester.tap(panelChip(9));
      await tester.pumpAndSettle();
      expect(panelChip(9), findsOneWidget, reason: '选择后保持打开，可连续多选');
      expect(find.text('Lesson 8'), findsOneWidget);
      expect(find.text('Lesson 9'), findsOneWidget);
      expect(find.text('Lesson 0'), findsNothing);
    }

    testWidgets('用底部弹窗连续多选，点关闭按钮后保留选择', (tester) async {
      await openAndSelectTwo(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Filter by tag'), findsOneWidget);

      await tester.tap(find.byKey(const Key('settings-sheet-close')));
      await tester.pumpAndSettle();
      expect(panelChip(8), findsNothing);
      expect(find.text('Lesson 8'), findsOneWidget);
    });

    testWidgets('桌面端可按 Esc 关闭弹窗', (tester) async {
      await openAndSelectTwo(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(panelChip(8), findsNothing);
      expect(find.text('Lesson 8'), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    testWidgets('窄窗口下标签不截断，可滚动选择最后一个标签', (tester) async {
      tester.view.physicalSize = const Size(400, 600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pumpScreen(tester, items: items);
      await tester.tap(find.byIcon(Icons.expand_more));
      await tester.pumpAndSettle();
      final scrollArea = tester.getRect(
        find
            .ancestor(
              of: panelChip(0),
              matching: find.byType(SingleChildScrollView),
            )
            .first,
      );
      expect(scrollArea.left, 0);
      expect(scrollArea.right, 400, reason: '滚动条应贴弹窗右边缘');
      for (var index = 0; index < items.length; index++) {
        final chip = tester.getRect(panelChip(index));
        expect(chip.left, greaterThanOrEqualTo(24));
        expect(chip.right, lessThanOrEqualTo(400 - 24), reason: '不被滚动条遮挡');
      }
      await tester.ensureVisible(panelChip(19));
      await tester.pumpAndSettle();
      await tester.tap(panelChip(19));
      await tester.pumpAndSettle();
      expect(find.text('Lesson 19'), findsOneWidget);
    });
  });
}
