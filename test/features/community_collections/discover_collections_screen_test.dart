import 'package:flutter/material.dart';
import 'package:echo_loop/features/community_collections/data/community_sync_service.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_category.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_models.dart';
import 'package:echo_loop/features/community_collections/models/community_collection_paging.dart';
import 'package:echo_loop/features/community_collections/providers/community_collection_categories_provider.dart';
import 'package:echo_loop/features/community_collections/providers/discover_community_collections_provider.dart';
import 'package:echo_loop/features/community_collections/screens/discover_collections_screen.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../../helpers/test_app.dart';
import '../../helpers/mock_providers.dart';

void main() {
  testWidgets('中文发现页标题显示发现资源', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        const DiscoverCommunityCollectionsScreen(),
        locale: const Locale('zh'),
        overrides: dedupeOverrides([
          _categoriesOverride(),
          discoverCommunityCollectionsProvider.overrideWith2(
            (_) => _TestDiscoverCommunityCollections(
              PublicCollectionCatalogEntry(
                id: 'collection-1',
                name: '共享合集',
                description: null,
                coverUrl: null,
                fileCount: 1,
                publishedAt: DateTime(2026, 1, 1),
              ),
            ),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('发现资源'), findsOneWidget);
  });

  testWidgets('已加入的社区合集显示圆形对勾和已添加角标', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        const DiscoverCommunityCollectionsScreen(),
        locale: const Locale('zh'),
        overrides: dedupeOverrides([
          _categoriesOverride(),
          discoverCommunityCollectionsProvider.overrideWith2(
            (_) => _TestDiscoverCommunityCollections(
              PublicCollectionCatalogEntry(
                id: 'collection-1',
                name: '共享合集',
                description: null,
                coverUrl: null,
                fileCount: 1,
                publishedAt: DateTime(2026, 1, 1),
              ),
            ),
          ),
          collectionListProvider.overrideWith(
            () => TestCollectionList(
              CollectionState(
                rawCollections: [
                  Collection(
                    id: 'local-collection-1',
                    name: '共享合集',
                    createdDate: DateTime(2026, 1, 1),
                    source: CollectionSource.community,
                    remoteId: 'collection-1',
                  ),
                ],
              ),
            ),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.check_circle_outline_rounded), findsOneWidget);
    expect(find.text('已添加'), findsOneWidget);
    expect(find.text('去学习'), findsNothing);
  });

  testWidgets('没有合集数据时 Apple Podcasts 入口仍然可见', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        const DiscoverCommunityCollectionsScreen(),
        overrides: dedupeOverrides([
          _categoriesOverride(),
          discoverCommunityCollectionsProvider.overrideWith2(
            (_) => _TestDiscoverCommunityCollections(null),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Discover Resources'), findsOneWidget);
    expect(find.text('Apple Podcasts'), findsOneWidget);
    expect(find.text('Community Collection'), findsNothing);
  });

  testWidgets('选择类别后只显示该类别的合集，可切回全部', (tester) async {
    final refreshCounts = <String?, int>{};
    await tester.pumpWidget(
      createTestApp(
        const DiscoverCommunityCollectionsScreen(),
        locale: const Locale('zh'),
        overrides: dedupeOverrides([
          _categoriesOverride(_TestCategories(_dailyLifeCategories)),
          discoverCommunityCollectionsProvider.overrideWith2(
            (_) => _CategorizedCollections(refreshCounts),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('全部 3'), findsOneWidget);
    expect(find.text('全部合集'), findsOneWidget);

    await tester.tap(find.text('日常生活 2'));
    await tester.pumpAndSettle();
    expect(find.text('生活合集'), findsOneWidget);
    expect(find.text('全部合集'), findsNothing);
    expect(find.text('Apple 播客'), findsNothing);
    expect(refreshCounts, isEmpty, reason: '首次打开由 Provider 自行加载');

    await tester.tap(find.text('全部 3'));
    await tester.pumpAndSettle();
    expect(find.text('全部合集'), findsOneWidget);
    expect(find.text('Apple 播客'), findsOneWidget);
    expect(refreshCounts, {null: 1});
  });

  testWidgets('选中的类别不再存在时回到全部', (tester) async {
    final categories = _TestCategories(_dailyLifeCategories);
    await tester.pumpWidget(
      createTestApp(
        const DiscoverCommunityCollectionsScreen(),
        locale: const Locale('zh'),
        overrides: dedupeOverrides([
          _categoriesOverride(categories),
          discoverCommunityCollectionsProvider.overrideWith2(
            (_) => _CategorizedCollections({}),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('日常生活 2'));
    await tester.pumpAndSettle();
    expect(find.text('生活合集'), findsOneWidget);

    categories.emit(_noCategories);
    await tester.pumpAndSettle();
    expect(find.text('全部合集'), findsOneWidget);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('类别加载失败时隐藏筛选栏，合集照常显示', (tester) async {
    await tester.pumpWidget(
      createTestApp(
        const DiscoverCommunityCollectionsScreen(),
        overrides: dedupeOverrides([
          _categoriesOverride(_TestCategories(null)),
          discoverCommunityCollectionsProvider.overrideWith2(
            (_) => _CategorizedCollections({}),
          ),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(ChoiceChip), findsNothing);
    expect(find.text('全部合集'), findsOneWidget);
  });

  testWidgets('发现页下拉只强制刷新社区合集目录', (tester) async {
    final catalogProvider = _TestDiscoverCommunityCollections(
      PublicCollectionCatalogEntry(
        id: 'collection-1',
        name: 'Community Collection',
        description: null,
        coverUrl: null,
        fileCount: 1,
        publishedAt: DateTime(2026, 1, 1),
      ),
      extraEntries: List.generate(
        12,
        (index) => PublicCollectionCatalogEntry(
          id: 'collection-$index',
          name: 'Community Collection $index',
          description: null,
          coverUrl: null,
          fileCount: 1,
          publishedAt: DateTime(2026, 1, 1),
        ),
      ),
    );
    final syncService = _MockCommunitySyncService();
    when(() => syncService.syncAll(force: true)).thenAnswer(
      (_) async => const CommunitySyncCompleted(
        collectionsScanned: 0,
        collectionsDeprecated: 0,
        collectionsUndeprecated: 0,
        filesAdded: 0,
        filesRemoved: 0,
      ),
    );
    await tester.pumpWidget(
      createTestApp(
        const DiscoverCommunityCollectionsScreen(),
        overrides: dedupeOverrides([
          _categoriesOverride(),
          discoverCommunityCollectionsProvider.overrideWith2(
            (_) => catalogProvider,
          ),
          communitySyncServiceProvider.overrideWithValue(syncService),
        ]),
      ),
    );
    await tester.pumpAndSettle();
    final callsBeforePull = catalogProvider.refreshCalls;

    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();

    expect(catalogProvider.refreshCalls, callsBeforePull + 1);
    expect(catalogProvider.refreshForces.last, isTrue);
    verifyNever(() => syncService.syncAll(force: any(named: 'force')));
  });
}

/// 默认没有类别，筛选栏不显示。
Override _categoriesOverride([_TestCategories? notifier]) =>
    communityCollectionCategoriesProvider.overrideWith(
      () => notifier ?? _TestCategories(_noCategories),
    );

const _noCategories = CommunityCollectionCategoryList(
  totalCollectionCount: 0,
  items: [],
);

const _dailyLifeCategories = CommunityCollectionCategoryList(
  totalCollectionCount: 3,
  items: [
    CommunityCollectionCategory(
      id: 'daily_life',
      names: {'en': 'Daily Life', 'zh-CN': '日常生活'},
      collectionCount: 2,
    ),
  ],
);

class _TestCategories extends CommunityCollectionCategories {
  final CommunityCollectionCategoryList? categories;
  int refreshCalls = 0;

  /// [categories] 为 null 时模拟加载失败。
  _TestCategories(this.categories);

  @override
  Future<CommunityCollectionCategoryList> build() async =>
      categories ?? (throw Exception('categories unavailable'));

  @override
  Future<void> refresh() async => refreshCalls++;

  void emit(CommunityCollectionCategoryList next) => state = AsyncData(next);
}

/// 按类别返回不同合集，并记录各类别的刷新次数。
class _CategorizedCollections extends DiscoverCommunityCollections {
  final Map<String?, int> refreshCounts;
  String? _categoryId;

  _CategorizedCollections(this.refreshCounts);

  @override
  Future<CommunityCollectionPagedState<PublicCollectionCatalogEntry>> build([
    String? categoryId,
  ]) async {
    _categoryId = categoryId;
    return CommunityCollectionPagedState.fromFirstPage(
      CommunityCollectionCatalogPage(
        cursor: null,
        items: [
          PublicCollectionCatalogEntry(
            id: 'collection-$categoryId',
            name: categoryId == null ? '全部合集' : '生活合集',
            description: null,
            coverUrl: null,
            fileCount: 1,
            publishedAt: DateTime(2026, 1, 1),
          ),
        ],
        nextCursor: null,
      ),
    );
  }

  @override
  Future<void> refresh({bool force = false}) async {
    refreshCounts.update(_categoryId, (n) => n + 1, ifAbsent: () => 1);
  }
}

class _TestDiscoverCommunityCollections extends DiscoverCommunityCollections {
  final PublicCollectionCatalogEntry? catalogEntry;
  final List<PublicCollectionCatalogEntry> extraEntries;
  int refreshCalls = 0;
  final List<bool> refreshForces = [];

  _TestDiscoverCommunityCollections(
    this.catalogEntry, {
    this.extraEntries = const [],
  });

  @override
  Future<CommunityCollectionPagedState<PublicCollectionCatalogEntry>>
  build([String? categoryId]) async {
    return CommunityCollectionPagedState.fromFirstPage(
      CommunityCollectionCatalogPage(
        cursor: null,
        items: [if (catalogEntry case final entry?) entry, ...extraEntries],
        nextCursor: null,
      ),
    );
  }

  @override
  Future<void> refresh({bool force = false}) async {
    refreshCalls++;
    refreshForces.add(force);
  }
}

class _MockCommunitySyncService extends Mock implements CommunitySyncService {}
