// LibraryScreen 测试（原 CollectionScreen）
//
// 测试资源库页面的合集视图渲染和交互。
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/screens/library_screen.dart';
import 'package:echo_loop/widgets/common/svg_action_icon.dart';
import 'package:echo_loop/providers/settings_provider.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/providers/listening_practice/listening_practice_provider.dart';
import 'package:echo_loop/providers/audio_engine/audio_engine_provider.dart';
import 'package:echo_loop/features/user_region/user_region_providers.dart';
import 'package:echo_loop/features/community_collections/providers/community_content_failure_provider.dart';
import 'package:echo_loop/services/app_logger.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

/// 按 SVG 资源名查找图标（图标已从 Material 切换为 SvgActionIcon）。
Finder svgIcon(String assetName) => find.byWidgetPredicate(
  (widget) => widget is SvgActionIcon && widget.assetName == assetName,
);

/// 固定资料加载失败的社区合集，避免测试依赖真实同步。
class _FixedCommunityContentFailures extends CommunityContentFailures {
  _FixedCommunityContentFailures(this._ids);

  final Set<String> _ids;

  @override
  Set<String> build() => _ids;
}

void main() {
  group('LibraryScreen（合集视图）', () {
    group('渲染', () {
      testWidgets('空状态显示提示文案', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        expect(
          find.byIcon(Icons.collections_bookmark_outlined),
          findsOneWidget,
        );
        expect(find.text('No collections yet'), findsOneWidget);
      });

      testWidgets('显示我的资源库标题并隐藏旧视图选择组件', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        expect(find.text('My Library'), findsOneWidget);
        expect(find.text('Collections'), findsNothing);
        expect(find.text('Audio'), findsNothing);
      });

      testWidgets('显示创建按钮', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        // AppBar 中的 + 按钮和空状态 CTA 中都有 add 图标
        expect(svgIcon('assets/icon/plus.svg'), findsNWidgets(2));
      });

      testWidgets('显示排序按钮', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        expect(svgIcon('assets/icon/sort.svg'), findsOneWidget);
      });

      testWidgets('列表视图模式下合集列表正确显示', (tester) async {
        final now = DateTime.now();
        final updatedAt = now.subtract(const Duration(minutes: 1));
        final latestResourceDate = now.subtract(const Duration(minutes: 5));
        final c1 = createTestCollection(
          id: '1',
          name: 'English Lessons',
          isPinned: true,
          updatedAt: updatedAt,
        );
        final c2 = createTestCollection(
          id: '2',
          name: 'Podcasts',
          isPinned: false,
          updatedAt: updatedAt,
        );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(
                () => TestAudioLibrary(
                  AudioLibraryState(
                    audioItems: [
                      createTestAudioItem(
                        id: 'a1',
                        addedDate: latestResourceDate,
                      ),
                      createTestAudioItem(
                        id: 'a2',
                        addedDate: now.subtract(const Duration(minutes: 10)),
                      ),
                      createTestAudioItem(
                        id: 'a3',
                        addedDate: latestResourceDate,
                      ),
                    ],
                  ),
                ),
              ),
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(
                    rawCollections: [c1, c2],
                    audioIdsMap: {
                      '1': ['a1', 'a2'],
                      '2': ['a3'],
                    },
                  ),
                ),
              ),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        // 合集名称
        expect(find.text('English Lessons'), findsOneWidget);
        expect(find.text('Podcasts'), findsOneWidget);
        // 素材数量（列表模式下 audioCount 与日期组合显示）
        expect(find.textContaining('2 items'), findsOneWidget);
        expect(find.textContaining('1 items'), findsOneWidget);
        expect(find.textContaining('Updated 5 minutes ago'), findsNWidgets(2));
        expect(find.textContaining('Updated a minute ago'), findsNothing);
        expect(find.textContaining('Added'), findsNothing);
      });

      testWidgets('三种合集按最新资源时间显示并记录去重诊断日志', (tester) async {
        AppLogger.instance.clear();
        final now = DateTime.now();
        final updatedAt = now.subtract(const Duration(minutes: 1));
        final localDate = now.subtract(const Duration(hours: 6));
        final communityDate = now.subtract(const Duration(hours: 3));
        final podcastDate = now.subtract(const Duration(hours: 2));
        final local = createTestCollection(
          id: 'local',
          name: 'Local',
          updatedAt: updatedAt,
        );
        final community = createTestCollection(
          id: 'community',
          name: 'Community',
          updatedAt: updatedAt,
        ).copyWith(source: CollectionSource.community);
        final podcast = createTestCollection(
          id: 'podcast',
          name: 'Podcast Lessons',
          updatedAt: updatedAt,
        ).copyWith(source: CollectionSource.podcast);
        final audioLibrary = TestAudioLibrary(
          AudioLibraryState(
            audioItems: [
              createTestAudioItem(id: 'local-item', addedDate: localDate),
              createTestAudioItem(
                id: 'community-item',
                addedDate: now,
              ).copyWith(originalDate: communityDate),
              createTestAudioItem(
                id: 'podcast-item',
                addedDate: now,
              ).copyWith(originalDate: podcastDate),
            ],
          ),
        );
        final collectionList = TestCollectionList(
          CollectionState(
            rawCollections: [local, community, podcast],
            audioIdsMap: {
              'local': ['local-item'],
              'community': ['community-item'],
              'podcast': ['podcast-item'],
            },
          ),
        );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => audioLibrary),
              collectionListProvider.overrideWith(() => collectionList),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Updated 6 hours ago'), findsOneWidget);
        expect(find.textContaining('Updated 3 hours ago'), findsOneWidget);
        expect(find.textContaining('Updated 2 hours ago'), findsOneWidget);
        expect(find.textContaining('Updated a minute ago'), findsNothing);

        List<LogEntry> resourceTimeLogs() => AppLogger.instance.entries
            .where((entry) => entry.tag == '合集资源时间')
            .toList();

        final initialLogs = resourceTimeLogs();
        expect(initialLogs, hasLength(3));
        final podcastLog = initialLogs.singleWhere(
          (entry) => entry.message.contains('collectionId=podcast'),
        );
        expect(podcastLog.message, contains('dateBasis=发布日期'));
        expect(
          podcastLog.message,
          contains('latestResourceAt=${podcastDate.toIso8601String()}'),
        );
        expect(
          podcastLog.message,
          contains('collectionUpdatedAt=${updatedAt.toIso8601String()}'),
        );
        expect(
          podcastLog.message,
          contains('displayText="Updated 2 hours ago"'),
        );

        await audioLibrary.addAudioItem(
          createTestAudioItem(id: 'not-a-member', addedDate: now),
        );
        await tester.pumpAndSettle();
        expect(resourceTimeLogs(), hasLength(3));

        final newestPodcastDate = now.subtract(const Duration(hours: 1));
        await audioLibrary.addAudioItem(
          createTestAudioItem(
            id: 'new-podcast-item',
            addedDate: now,
          ).copyWith(originalDate: newestPodcastDate),
        );
        await collectionList.addAudioToCollection(
          'podcast',
          'new-podcast-item',
        );
        await tester.pumpAndSettle();

        expect(
          find.textContaining('Updated about an hour ago'),
          findsOneWidget,
        );
        expect(resourceTimeLogs(), hasLength(4));
        expect(
          resourceTimeLogs().last.message,
          contains('latestResourceAt=${newestPodcastDate.toIso8601String()}'),
        );
      });

      testWidgets('空合集只显示素材数量，不显示更新时间', (tester) async {
        final empty = createTestCollection(id: 'empty', name: 'Empty');

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(
                    rawCollections: [empty],
                    audioIdsMap: const {'empty': []},
                  ),
                ),
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('0 items'), findsOneWidget);
        expect(find.textContaining('Updated'), findsNothing);
      });

      testWidgets('中国地区本地合集列表使用已保存的中国封面 URL', (tester) async {
        final community =
            createTestCollection(
              id: 'community-cn',
              name: 'Community Lessons',
            ).copyWith(
              source: CollectionSource.community,
              coverUrl: 'https://global.example/cover.jpg',
              coverUrlChina: 'https://china.example/cover.jpg',
            );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              isChinaUserProvider.overrideWithValue(true),
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(rawCollections: [community]),
                ),
              ),
            ]),
          ),
        );

        final cover = tester.widget<CachedNetworkImage>(
          find.byType(CachedNetworkImage),
        );
        expect(cover.imageUrl, 'https://china.example/cover.jpg');
      });

      testWidgets('每个来源的用户合集都显示对应角标', (tester) async {
        final local = createTestCollection(id: 'local', name: 'Local Lessons');
        final community = createTestCollection(
          id: 'community',
          name: 'Community Lessons',
        ).copyWith(source: CollectionSource.community);
        final podcast = createTestCollection(
          id: 'podcast',
          name: 'Podcast Lessons',
        ).copyWith(source: CollectionSource.podcast);

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(rawCollections: [local, community, podcast]),
                ),
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Local'), findsOneWidget);
        expect(find.text('Shared'), findsOneWidget);
        expect(find.text('Podcast'), findsOneWidget);
      });

      testWidgets('来源角标位于合集 meta 信息下方', (tester) async {
        final collection = createTestCollection(
          id: 'local',
          name: 'Local Lessons',
        );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(rawCollections: [collection]),
                ),
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        final metaRect = tester.getRect(find.textContaining('0 items'));
        final badgeRect = tester.getRect(find.text('Local'));
        expect(badgeRect.top, greaterThan(metaRect.bottom));
      });

      testWidgets('中文环境显示三种来源角标', (tester) async {
        final collections = [
          createTestCollection(id: 'local', name: '本地课程'),
          createTestCollection(
            id: 'community',
            name: '社区课程',
          ).copyWith(source: CollectionSource.community),
          createTestCollection(
            id: 'podcast',
            name: '播客课程',
          ).copyWith(source: CollectionSource.podcast),
        ];

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            locale: const Locale('zh'),
            overrides: dedupeOverrides([
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(rawCollections: collections),
                ),
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('本地'), findsOneWidget);
        expect(find.text('共享'), findsOneWidget);
        expect(find.text('播客'), findsOneWidget);
      });

      testWidgets('社区合集下架时显示状态角标', (tester) async {
        final deprecated =
            createTestCollection(
              id: 'deprecated-community',
              name: 'Removed Community',
            ).copyWith(
              source: CollectionSource.community,
              deprecatedAt: DateTime(2026, 1, 2),
            );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(rawCollections: [deprecated]),
                ),
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Removed'), findsOneWidget);
        expect(find.text('Shared'), findsNothing);
      });

      testWidgets('置顶合集使用淡背景色标记', (tester) async {
        final c = createTestCollection(
          id: '1',
          name: 'Starred',
          isPinned: true,
        );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
              collectionListProvider.overrideWith(
                () => TestCollectionList(CollectionState(rawCollections: [c])),
              ),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        final card = tester.widget<Card>(find.byType(Card).first);
        expect(card.color, isNotNull);
      });

      testWidgets('加载中显示进度指示器', (tester) async {
        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
              collectionListProvider.overrideWith(
                () =>
                    TestCollectionList(const CollectionState(isLoading: true)),
              ),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pump();

        expect(find.byType(CircularProgressIndicator), findsOneWidget);
      });
    });

    group('交互', () {
      testWidgets('点击 + 创建新合集', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        // 点击 AppBar 中的创建按钮（第一个 add 图标）
        await tester.tap(svgIcon('assets/icon/plus.svg').first);
        await tester.pumpAndSettle();

        // 先进入统一底部 sheet 的类型选择页
        expect(find.byIcon(Icons.close), findsOneWidget);
        expect(
          find.byKey(const ValueKey('collection-option-local')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('collection-option-discover')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('collection-option-cloud')),
          findsOneWidget,
        );
        expect(find.text('Baidu Netdisk'), findsNothing);
        await tester.tap(find.byKey(const ValueKey('collection-option-cloud')));
        await tester.pumpAndSettle();
        expect(find.text('Baidu Netdisk'), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.text('New Local Collection'), findsOneWidget);
        final discoverTile = find.byKey(
          const ValueKey('collection-option-discover'),
        );
        expect(
          find.descendant(
            of: discoverTile,
            matching: find.text('Discover Resources'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: discoverTile,
            matching: find.text(
              'Podcasts, TOEFL, IELTS, CET-4/6, Interpreting...',
            ),
          ),
          findsOneWidget,
        );

        await tester.tap(find.byKey(const ValueKey('collection-option-local')));
        await tester.pumpAndSettle();

        expect(find.text('Collection Name'), findsOneWidget);
      });

      testWidgets('创建合集时空名称时 Add 按钮禁用', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        // 打开创建对话框（AppBar 中的 + 按钮）
        await tester.tap(svgIcon('assets/icon/plus.svg').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('collection-option-local')));
        await tester.pumpAndSettle();

        // Add 按钮应禁用（空输入）
        final addButton = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Add'),
        );
        expect(addButton.onPressed, isNull);

        // 输入内容后按钮启用
        await tester.enterText(find.byType(TextField).first, 'My Collection');
        await tester.pump();

        final enabledButton = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Add'),
        );
        expect(enabledButton.onPressed, isNotNull);
      });

      testWidgets('点击「发现资源」关闭 sheet 并进入发现页', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        await tester.tap(svgIcon('assets/icon/plus.svg').first);
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('collection-option-discover')),
        );
        await tester.pumpAndSettle();

        // sheet 关闭并跳转到发现页（stub）。
        expect(find.text('Discover Page'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('collection-option-discover')),
          findsNothing,
        );
      });

      testWidgets('点击排序按钮显示排序选项', (tester) async {
        await tester.pumpWidget(createTestScreen(const LibraryScreen()));
        await tester.pumpAndSettle();

        // 点击排序按钮
        await tester.tap(svgIcon('assets/icon/sort.svg'));
        await tester.pumpAndSettle();

        // 应显示排序选项
        expect(find.text('Name (A-Z)'), findsOneWidget);
        expect(find.text('Name (Z-A)'), findsOneWidget);
        expect(find.text('oldest First'), findsOneWidget);
        expect(find.text('Newest First'), findsOneWidget);
      });

      testWidgets('列表视图菜单内点击置顶切换', (tester) async {
        final c = createTestCollection(
          id: '1',
          name: 'Test Collection',
          isPinned: false,
        );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
              collectionListProvider.overrideWith(
                () => TestCollectionList(CollectionState(rawCollections: [c])),
              ),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(svgIcon('assets/icon/pin.svg'), findsNothing);

        await tester.tap(
          find.byKey(const Key('collection_list_menu_hit_area')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Pin to Top'), findsOneWidget);

        await tester.tap(find.text('Pin to Top'));
        await tester.pumpAndSettle();

        final card = tester.widget<Card>(find.byType(Card).first);
        expect(card.color, isNotNull);
      });

      testWidgets('删除合集时删除独占音频并保留其他合集引用的音频', (tester) async {
        final c = createTestCollection(id: '1', name: 'test');
        final otherCollection = createTestCollection(id: '2', name: 'other');
        final sharedAudio = createTestAudioItem(id: 'a1');
        final unsharedAudio = createTestAudioItem(id: 'a2');
        final collectionList = TestCollectionList(
          CollectionState(
            rawCollections: [c, otherCollection],
            audioIdsMap: {
              '1': ['a1', 'a2'],
              '2': ['a1'],
            },
          ),
        );
        final audioLib = TestAudioLibrary(
          AudioLibraryState(audioItems: [sharedAudio, unsharedAudio]),
        );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => audioLib),
              collectionListProvider.overrideWith(() => collectionList),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('collection_list_menu_hit_area')).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            "Materials in this collection and their learning records will also be deleted. Materials that are also in other collections won't be affected.",
          ),
          findsOneWidget,
        );
        expect(find.text('Also delete audio file(s)?'), findsNothing);

        // 资源库页面不再监听音频库，显式保持 provider 存活，才能断言删除后的最终状态。
        final container = ProviderScope.containerOf(
          tester.element(find.byType(LibraryScreen)),
        );
        final keepAudioLibraryAlive = container.listen(
          audioLibraryProvider,
          (_, __) {},
        );

        // 独占音频被删除；共享音频和其他合集关联保留。
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();

        expect(collectionList.state.rawCollections, [otherCollection]);
        expect(collectionList.state.audioIdsMap['2'], ['a1']);
        expect(audioLib.state.audioItems, [sharedAudio]);
        keepAudioLibraryAlive.close();
      });

      testWidgets('网盘与播客标题对齐、角标颜色不同，网盘可编辑封面', (tester) async {
        final drive =
            createTestCollection(
              id: 'drive',
              name: 'English Drive',
              isPinned: true,
            ).copyWith(
              source: CollectionSource.cloudDrive,
              cloudFolder: (
                provider: 'baidu',
                accountId: '1',
                path: '/English',
              ),
            );
        final podcast = createTestCollection(
          id: 'podcast',
          name: 'English Podcast',
        ).copyWith(source: CollectionSource.podcast);
        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(rawCollections: [drive, podcast]),
                ),
              ),
            ]),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.getTopLeft(find.text(drive.name)).dx,
          tester.getTopLeft(find.text(podcast.name)).dx,
        );
        Color? badgeColor(String label) {
          final badge = tester.widget<Container>(
            find
                .ancestor(
                  of: find.text(label),
                  matching: find.byType(Container),
                )
                .first,
          );
          return (badge.decoration as BoxDecoration).color;
        }

        expect(badgeColor('Cloud'), isNot(badgeColor('Podcast')));
        await tester.tap(
          find.byKey(const Key('collection_list_menu_hit_area')).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        expect(find.text('Edit Collection'), findsOneWidget);
        expect(find.byTooltip('Add cover'), findsOneWidget);
      });

      testWidgets('Podcast 合集菜单显示重命名和详情，不显示刷新', (tester) async {
        final c =
            createTestCollection(
              id: 'podcast-1',
              name: 'Podcast Collection',
            ).copyWith(
              source: CollectionSource.podcast,
              podcastFeedUrl: 'https://example.com/feed.xml',
            );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
              collectionListProvider.overrideWith(
                () => TestCollectionList(CollectionState(rawCollections: [c])),
              ),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const Key('collection_list_menu_hit_area')),
        );
        await tester.pumpAndSettle();

        expect(find.text('Rename'), findsOneWidget);
        expect(find.text('Details'), findsOneWidget);
        expect(find.text('Refresh Feed'), findsNothing);
        expect(find.byType(PopupMenuDivider), findsOneWidget);

        await tester.tap(find.text('Details'));
        await tester.pumpAndSettle();

        expect(find.text('RSS URL'), findsOneWidget);
        expect(find.text('https://example.com/feed.xml'), findsOneWidget);
      });

      testWidgets('Podcast 合集刷新失败时列表显示标记且菜单详情展示失败状态', (tester) async {
        final c =
            createTestCollection(
              id: 'podcast-1',
              name: '6 Minute English',
            ).copyWith(
              source: CollectionSource.podcast,
              podcastFeedUrl: 'https://example.com/feed.xml',
              podcastLastRefreshedAt: DateTime(2026, 6, 15, 11, 52),
              podcastLastRefreshError: 'Exception: rss failed',
            );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
              collectionListProvider.overrideWith(
                () => TestCollectionList(CollectionState(rawCollections: [c])),
              ),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Refresh failed'), findsOneWidget);

        await tester.tap(
          find.byKey(const Key('collection_list_menu_hit_area')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Details'));
        await tester.pumpAndSettle();

        expect(find.text('Last refreshed: 2026-06-15 11:52'), findsNothing);
        expect(find.text('Failed · 2026-06-15 11:52'), findsOneWidget);
      });

      testWidgets('资源库隐藏名称仍是占位的社区订阅，有名称的订阅立即展示', (tester) async {
        final pending =
            createTestCollection(
              id: 'community-pending',
              name: Collection.syncedCommunityPlaceholderName,
            ).copyWith(
              source: CollectionSource.community,
              remoteId: 'remote-pending',
              communityContentPending: true,
            );
        final failed =
            createTestCollection(
              id: 'community-failed',
              name: 'Failed Community',
            ).copyWith(
              source: CollectionSource.community,
              remoteId: 'remote-failed',
              communityContentPending: true,
            );

        await tester.pumpWidget(
          createTestScreen(
            const LibraryScreen(),
            overrides: dedupeOverrides([
              appSettingsProvider.overrideWith(() => TestAppSettings()),
              audioLibraryProvider.overrideWith(() => TestAudioLibrary()),
              collectionListProvider.overrideWith(
                () => TestCollectionList(
                  CollectionState(rawCollections: [pending, failed]),
                ),
              ),
              communityContentFailuresProvider.overrideWith(
                () => _FixedCommunityContentFailures({'community-failed'}),
              ),
              listeningPracticeProvider.overrideWith(
                () => TestListeningPractice(),
              ),
              audioEngineProvider.overrideWith(() => TestAudioEngine()),
            ]),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Load failed'), findsOneWidget);
        expect(
          find.text(Collection.syncedCommunityPlaceholderName),
          findsNothing,
        );
        expect(find.text('Failed Community'), findsOneWidget);
      });
    });
  });
}
