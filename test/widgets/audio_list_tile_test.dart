import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/database/enums.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/models/learning_progress.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/audio_engine/audio_engine_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/providers/learning_progress_provider.dart';
import 'package:echo_loop/providers/learning_session/blind_listen_player_provider.dart';
import 'package:echo_loop/providers/learning_session/learning_session_provider.dart';
import 'package:echo_loop/providers/listening_practice/listening_practice_provider.dart';
import 'package:echo_loop/providers/settings_provider.dart';
import 'package:echo_loop/providers/tag_provider.dart';
import 'package:echo_loop/features/audio_import/audio_import_models.dart';
import 'package:echo_loop/features/audio_import/audio_import_provider.dart';
import 'package:echo_loop/features/community_collections/download/download_progress.dart';
import 'package:echo_loop/features/community_collections/download/community_download_notifier.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/widgets/audio_list_tile.dart';
import 'package:echo_loop/widgets/learning_progress_bar.dart';
import 'package:echo_loop/widgets/media_type_icon.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../helpers/svg_icon_finder.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';

/// 包装器：从 Provider 读取第一个音频项，传给 AudioListTile
/// 模拟真实场景中父组件 watch provider → 传 item 给子组件的模式
class _AudioListTileWrapper extends ConsumerWidget {
  const _AudioListTileWrapper();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(audioLibraryProvider.select((s) => s.audioItems));
    if (items.isEmpty) return const SizedBox.shrink();
    return AudioListTile(audioItem: items.first);
  }
}

class _DownloadingAudioImportController extends PodcastDownloadController {
  _DownloadingAudioImportController(this.audioItemId);

  final String audioItemId;

  @override
  Map<String, AudioImportState> build() => {
    audioItemId: const AudioImportDownloading(
      displayName: 'https://example.com/episode.mp3',
      progress: 0.42,
      receivedBytes: 42,
      totalBytes: 100,
    ),
  };
}

class _DownloadingCommunity extends CommunityDownload {
  _DownloadingCommunity(this.audioItemId);

  final String audioItemId;

  @override
  Map<String, DownloadProgress> build() => {
    audioItemId: DownloadInProgress(
      audioItemId: audioItemId,
      displayName: 'Community Audio',
      progress: 0.42,
      receivedBytes: 42,
      totalBytes: 100,
    ),
  };
}

class _RecordingSubtitleUpdateCommunity extends CommunityDownload {
  final List<String> updatedAudioIds = [];

  @override
  Map<String, DownloadProgress> build() => const {};

  @override
  Future<SubtitleUpdateResult> updateTranscript({
    required String audioItemId,
  }) async {
    updatedAudioIds.add(audioItemId);
    return SubtitleUpdateResult.updated;
  }
}

class _CountingAudioImportController extends PodcastDownloadController {
  int downloadCalls = 0;

  @override
  Map<String, AudioImportState> build() => const {};

  @override
  Future<bool> downloadPodcastEpisode(AudioItem item) async {
    downloadCalls++;
    return false;
  }
}

Session _signedInSession() {
  final user = User(
    id: 'user-1',
    appMetadata: const {'provider': 'email'},
    userMetadata: const {},
    aud: 'authenticated',
    email: 'learner@example.com',
    createdAt: '2026-06-12T00:00:00.000Z',
  );
  return Session(
    accessToken: 'token',
    tokenType: 'bearer',
    user: user,
    refreshToken: 'refresh',
  );
}

/// 按无障碍文案查找只显示图标的下载状态。
Finder _findSemantics(String label) => find.byWidgetPredicate(
  (widget) => widget is Semantics && widget.properties.label == label,
);

void main() {
  group('AudioListTile 字幕标签', () {
    Widget buildTile(
      AudioItem item, {
      String? collectionId,
      double width = 360,
    }) {
      return createTestApp(
        Center(
          child: SizedBox(
            width: width,
            child: AudioListTile(audioItem: item, collectionId: collectionId),
          ),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ]),
      );
    }

    testWidgets('有字幕时元信息行显示带描边和浅色底的 CC 字幕标签', (tester) async {
      final item = createTestAudioItem(name: 'Audio with transcript');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_metadata_row')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('audio_list_tile_badge_row')), findsNothing);
      expect(
        find.byKey(const Key('audio_list_tile_transcript_badge')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.subtitles_outlined), findsNothing);
      expect(find.text('CC'), findsNothing);
      expect(find.text('subtitles'), findsNothing);

      final badge = tester.widget<SvgPicture>(
        find.byKey(const Key('audio_list_tile_transcript_badge')),
      );
      expect(badge.bytesLoader, isA<SvgAssetLoader>());
      expect(
        (badge.bytesLoader as SvgAssetLoader).assetName,
        'assets/icon/closed-captions.svg',
      );

      final titleY = tester.getTopLeft(find.text('Audio with transcript')).dy;
      final metadataY = tester
          .getTopLeft(find.byKey(const Key('audio_list_tile_metadata_row')))
          .dy;
      // 字幕图标比元信息行高，二者在行内垂直居中对齐。
      final metadataCenterY = tester
          .getCenter(find.byKey(const Key('audio_list_tile_metadata_row')))
          .dy;
      final badgeCenterY = tester
          .getCenter(find.byKey(const Key('audio_list_tile_transcript_badge')))
          .dy;
      expect(metadataY, greaterThan(titleY));
      expect((badgeCenterY - metadataCenterY).abs(), lessThan(2));
    });

    testWidgets('无任何 badge 时只显示标题和元数据两行', (tester) async {
      final item = createTestAudioItem(
        name: 'Audio without transcript',
        transcriptPath: null,
        transcriptSource: null,
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_transcript_badge')),
        findsNothing,
      );
      expect(find.byKey(const Key('audio_list_tile_badge_row')), findsNothing);
      expect(find.byIcon(Icons.subtitles_outlined), findsNothing);
      expect(find.text('subtitles'), findsNothing);
      expect(find.byKey(const Key('community_difficulty_badge')), findsNothing);
    });

    testWidgets('合集社区材料显示 CEFR 难度，窄屏长标题仍可布局', (tester) async {
      final item = createTestAudioItem(
        name: 'A very long community lesson title that needs to fit on a narrow screen',
      ).copyWith(remoteAudioId: 'remote-1', difficulty: 'B1');

      await tester.pumpWidget(
        buildTile(item, collectionId: 'collection-1', width: 300),
      );
      await tester.pumpAndSettle();

      expect(find.text('B1'), findsOneWidget);
      expect(
        find.byKey(const Key('community_difficulty_badge')),
        findsOneWidget,
      );
      final badge = find.byKey(const Key('community_difficulty_badge'));
      final scheduleIcon = find.byIcon(Icons.schedule_outlined);
      final metadataRow = find.byKey(const Key('audio_list_tile_metadata_row'));
      expect(
        tester.getCenter(badge).dy,
        closeTo(tester.getCenter(metadataRow).dy, 1),
      );
      expect(
        tester.getTopLeft(badge).dx,
        lessThan(tester.getTopLeft(scheduleIcon).dx),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('全局列表（搜索结果、已完成列表）同样显示社区难度徽章', (tester) async {
      final item = createTestAudioItem().copyWith(
        remoteAudioId: 'remote-1',
        difficulty: 'B1',
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('community_difficulty_badge')),
        findsOneWidget,
      );
    });

    testWidgets('已解除社区关联的本地音频保留难度并显示徽章', (tester) async {
      final item = createTestAudioItem().copyWith(difficulty: 'B1');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('community_difficulty_badge')),
        findsOneWidget,
      );
    });

    testWidgets('全局搜索结果长标题同样最多显示两行', (tester) async {
      const title =
          'A very long community lesson title that should keep wrapping naturally';
      final item = createTestAudioItem(name: title);

      await tester.pumpWidget(buildTile(item, width: 300));
      await tester.pumpAndSettle();

      expect(tester.widget<Text>(find.text(title)).maxLines, 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('合集内长标题最多显示两行并省略', (tester) async {
      const title =
          'A very long collection material title that should be clamped to two lines';
      final item = createTestAudioItem(name: title);

      await tester.pumpWidget(buildTile(item, collectionId: 'collection-1'));
      await tester.pumpAndSettle();

      final titleText = tester.widget<Text>(find.text(title));
      expect(titleText.maxLines, 2);
      expect(titleText.overflow, TextOverflow.ellipsis);
      expect(tester.takeException(), isNull);
    });
  });

  group('AudioListTile 已订阅合集图标', () {
    Widget buildTileInCollection(AudioItem item, Collection collection) {
      return createTestApp(
        Center(
          child: SizedBox(
            width: 360,
            child: AudioListTile(audioItem: item, collectionId: collection.id),
          ),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
          collectionListProvider.overrideWith(
            () => TestCollectionList(
              CollectionState(
                rawCollections: [collection],
                audioIdsMap: {
                  collection.id: [item.id],
                },
              ),
            ),
          ),
        ]),
      );
    }

    Collection subscribedCollection(CollectionSource source) {
      return Collection(
        id: 'subscribed-1',
        name: 'Subscribed',
        createdDate: DateTime(2026, 1, 1),
        source: source,
      );
    }

    testWidgets('已订阅合集无封面时显示音频图标，且不显示学习进度图标', (tester) async {
      final item = createTestAudioItem(name: 'Subscribed audio');

      await tester.pumpWidget(
        buildTileInCollection(
          item,
          subscribedCollection(CollectionSource.community),
        ),
      );
      await tester.pumpAndSettle();

      final glyph = tester.widget<MediaTypeIcon>(find.byType(MediaTypeIcon));
      expect(glyph.isVideo, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets('已订阅合集无封面的视频条目显示视频图标', (tester) async {
      final item = createTestAudioItem(
        name: 'Subscribed video',
        audioPath: 'videos/clip.mp4',
      );

      await tester.pumpWidget(
        buildTileInCollection(
          item,
          subscribedCollection(CollectionSource.podcast),
        ),
      );
      await tester.pumpAndSettle();

      final glyph = tester.widget<MediaTypeIcon>(find.byType(MediaTypeIcon));
      expect(glyph.isVideo, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('已订阅合集有封面时显示封面而非默认图标', (tester) async {
      final item = createTestAudioItem(name: 'Covered audio');
      final collection = Collection(
        id: 'subscribed-1',
        name: 'Subscribed',
        createdDate: DateTime(2026, 1, 1),
        source: CollectionSource.community,
        coverUrl: 'https://example.com/cover.png',
      );

      await tester.pumpWidget(buildTileInCollection(item, collection));
      await tester.pump();

      expect(
        find.byKey(const Key('audio_list_tile_subscribed_artwork')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('已订阅素材未下载时元信息行显示未下载状态', (tester) async {
      final item = createTestAudioItem(name: 'Remote audio')
          .copyWith(audioPath: null, remoteAudioId: 'remote-1');

      await tester.pumpWidget(
        buildTileInCollection(
          item,
          subscribedCollection(CollectionSource.community),
        ),
      );
      await tester.pumpAndSettle();

      final status = find.byKey(const Key('audio_list_tile_download_status'));
      expect(
        find.descendant(of: status, matching: _findSemantics('Not downloaded')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: status, matching: find.byType(SvgPicture)),
        findsOneWidget,
      );
    });

    testWidgets('已订阅素材已下载时不显示下载状态', (tester) async {
      final item = createTestAudioItem(name: 'Downloaded audio')
          .copyWith(remoteAudioId: 'remote-1');

      await tester.pumpWidget(
        buildTileInCollection(
          item,
          subscribedCollection(CollectionSource.community),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_download_status')),
        findsNothing,
      );
    });

    testWidgets('有字幕和难度徽章且宽度不足时，下载状态仍在同一行完整显示', (tester) async {
      final item = createTestAudioItem(name: 'Remote audio').copyWith(
        audioPath: null,
        remoteAudioId: 'remote-1',
        difficulty: 'B1',
        originalDate: DateTime(2026, 12, 16),
      );

      await tester.pumpWidget(
        buildTileInCollection(
          item,
          subscribedCollection(CollectionSource.community),
        ),
      );
      await tester.pumpAndSettle();

      final metadata = find.byKey(const Key('audio_list_tile_metadata_row'));
      final status = find.byKey(const Key('audio_list_tile_download_status'));
      final metadataRect = tester.getRect(metadata);
      final statusRect = tester.getRect(status);
      final progressRect = tester.getRect(find.byType(LearningProgressBar));
      expect(
        (statusRect.center.dy - metadataRect.center.dy).abs(),
        lessThan(2),
      );
      expect(statusRect.left, greaterThanOrEqualTo(metadataRect.right));
      expect(statusRect.right, lessThanOrEqualTo(progressRect.right));
      expect(tester.takeException(), isNull);
    });

    testWidgets('已订阅素材下载中显示进度环和下载中状态', (tester) async {
      final item = createTestAudioItem(name: 'Downloading audio')
          .copyWith(audioPath: null, remoteAudioId: 'remote-1');
      final collection = subscribedCollection(CollectionSource.community);

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(
              width: 360,
              child: AudioListTile(
                audioItem: item,
                collectionId: collection.id,
              ),
            ),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            collectionListProvider.overrideWith(
              () => TestCollectionList(
                CollectionState(
                  rawCollections: [collection],
                  audioIdsMap: {
                    collection.id: [item.id],
                  },
                ),
              ),
            ),
            communityDownloadProvider.overrideWith(
              () => _DownloadingCommunity(item.id),
            ),
          ]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final status = find.byKey(const Key('audio_list_tile_download_status'));
      expect(
        find.descendant(
          of: status,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: status, matching: find.text('Downloading')),
        findsOneWidget,
      );
    });

    testWidgets('本地合集素材不显示下载状态', (tester) async {
      final item = createTestAudioItem(name: 'Local audio');

      await tester.pumpWidget(
        buildTileInCollection(
          item,
          subscribedCollection(CollectionSource.local),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_download_status')),
        findsNothing,
      );
    });

    testWidgets('用户自建合集左侧不显示进度环，改为下方进度条', (tester) async {
      final item = createTestAudioItem(name: 'Local audio');

      await tester.pumpWidget(
        buildTileInCollection(
          item,
          subscribedCollection(CollectionSource.local),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(LearningProgressBar), findsOneWidget);
    });
  });

  group('AudioListTile 导出 PDF 菜单项', () {
    Widget buildTile(AudioItem item) {
      return createTestApp(
        Center(
          child: SizedBox(width: 360, child: AudioListTile(audioItem: item)),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ]),
      );
    }

    testWidgets('有字幕时菜单包含「导出 PDF」', (tester) async {
      final item = createTestAudioItem();

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      expect(find.byType(SubmenuButton), findsNWidgets(2));
      final anchor = tester.widget<MenuAnchor>(find.byType(MenuAnchor).first);
      final popupTheme = Theme.of(tester.element(find.byType(MenuAnchor).first))
          .popupMenuTheme;
      expect(anchor.style?.backgroundColor?.resolve({}), popupTheme.color);
      expect(anchor.style?.surfaceTintColor?.resolve({}), Colors.transparent);
      expect(anchor.style?.shape?.resolve({}), popupTheme.shape);
      for (final submenu in tester.widgetList<SubmenuButton>(
        find.byType(SubmenuButton),
      )) {
        expect(submenu.menuStyle, anchor.style);
      }

      expect(find.text('Export PDF'), findsNothing);
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();

      expect(find.text('Export PDF'), findsOneWidget);
    });

    testWidgets('无字幕时菜单不含「导出 PDF」', (tester) async {
      final item = createTestAudioItem(
        transcriptPath: null,
        transcriptSource: null,
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();

      expect(find.text('Export PDF'), findsNothing);
    });
  });

  group('AudioListTile 视频条目', () {
    Widget buildTile(AudioItem item) {
      return createTestApp(
        Center(
          child: SizedBox(width: 360, child: AudioListTile(audioItem: item)),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ]),
      );
    }

    testWidgets('视频条目左侧显示视频 SVG 图标', (tester) async {
      final item = createTestAudioItem(
        name: 'Video',
        audioPath: 'videos/clip.mp4',
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(item.isVideo, isTrue);
      expect(find.byType(SvgPicture), findsWidgets);
    });

    testWidgets('视频条目菜单导出项显示「Export Video」', (tester) async {
      final item = createTestAudioItem(
        name: 'Video',
        audioPath: 'videos/clip.mp4',
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();

      expect(find.text('Export Video'), findsOneWidget);
      expect(find.text('Export Audio'), findsNothing);
    });

    testWidgets('音频条目菜单导出项显示「Export Audio」', (tester) async {
      final item = createTestAudioItem(name: 'Audio');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export'));
      await tester.pumpAndSettle();

      expect(find.text('Export Audio'), findsOneWidget);
      expect(find.text('Export Video'), findsNothing);
    });
  });

  group('AudioListTile 删除下载菜单项', () {
    Widget buildTile(AudioItem item) {
      return createTestApp(
        Center(
          child: SizedBox(width: 360, child: AudioListTile(audioItem: item)),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ]),
      );
    }

    testWidgets('社区已下载音频菜单含「删除下载」', (tester) async {
      final item = createTestAudioItem(name: 'Official Audio')
          .copyWith(remoteAudioId: 'remote-1');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Delete Audio'), findsOneWidget);
      // 社区音频不提供整条删除
      expect(find.text('Delete'), findsNothing);
    });

    testWidgets('社区未下载音频菜单不含「删除下载」', (tester) async {
      final item = createTestAudioItem(name: 'Official Audio')
          .copyWith(remoteAudioId: 'remote-1', audioPath: null);

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Delete Audio'), findsNothing);
      expect(find.text('Cancel Download'), findsNothing);
    });

    testWidgets('播客下载中菜单显示并支持取消下载', (tester) async {
      final item = createTestAudioItem(name: 'Podcast Episode').copyWith(
        audioPath: null,
        podcastEpisodeGuid: 'guid-1',
        podcastEnclosureUrl: 'https://example.com/episode.mp3',
      );

      await tester.pumpWidget(
        createTestApp(
          Center(child: AudioListTile(audioItem: item)),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            podcastDownloadControllerProvider.overrideWith(
              () => _DownloadingAudioImportController(item.id),
            ),
          ]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Cancel Download'), findsOneWidget);
      await tester.tap(find.text('Cancel Download'));
      await tester.pumpAndSettle();

      expect(find.text('Cancel Download'), findsNothing);
      expect(
        find.byKey(const Key('audio_list_tile_download_progress')),
        findsNothing,
      );
    });

    testWidgets('社区音频下载中菜单显示并支持取消下载', (tester) async {
      final item = createTestAudioItem(name: 'Official Audio')
          .copyWith(audioPath: null, remoteAudioId: 'remote-1');

      await tester.pumpWidget(
        createTestApp(
          Center(child: AudioListTile(audioItem: item)),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            communityDownloadProvider.overrideWith(
              () => _DownloadingCommunity(item.id),
            ),
          ]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pump(const Duration(milliseconds: 500));

      expect(find.text('Cancel Download'), findsOneWidget);
      await tester.tap(find.text('Cancel Download'));
      await tester.pumpAndSettle();

      expect(find.text('Cancel Download'), findsNothing);
      expect(
        find.byKey(const Key('audio_list_tile_download_progress')),
        findsNothing,
      );
    });

    testWidgets('播客已下载单集菜单含「删除下载」', (tester) async {
      final item = createTestAudioItem(name: 'Podcast Episode')
          .copyWith(podcastEpisodeGuid: 'guid-1');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Delete Audio'), findsOneWidget);
    });

    testWidgets('用户自建音频菜单不含「删除下载」（仅普通删除）', (tester) async {
      final item = createTestAudioItem(name: 'User Audio');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Delete Audio'), findsNothing);
      expect(find.text('Delete'), findsOneWidget);
    });

    testWidgets('点「删除下载」清空 audioPath', (tester) async {
      final item = createTestAudioItem(name: 'Official Audio')
          .copyWith(remoteAudioId: 'remote-1');
      final library = TestAudioLibrary(AudioLibraryState(audioItems: [item]));

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 360, child: AudioListTile(audioItem: item)),
          ),
          overrides: [audioLibraryProvider.overrideWith(() => library)],
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete Audio'));
      await tester.pumpAndSettle();

      expect(library.state.audioItems.single.audioPath, isNull);
    });
  });

  group('AudioListTile 内容异常警告', () {
    Widget buildTile(AudioItem item) {
      return createTestApp(
        Center(
          child: SizedBox(width: 360, child: AudioListTile(audioItem: item)),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ]),
      );
    }

    testWidgets('damaged 时显示损坏警告徽章', (tester) async {
      final item = createTestAudioItem(
        name: 'Damaged Audio',
        transcriptPath: null,
        transcriptSource: null,
      ).copyWith(contentStatus: AudioContentStatus.damaged);

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_content_warning_badge')),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
      expect(find.text('Audio issue'), findsOneWidget);
    });

    testWidgets('silent 时显示静音警告徽章', (tester) async {
      final item = createTestAudioItem(
        name: 'Silent Audio',
        transcriptPath: null,
        transcriptSource: null,
      ).copyWith(contentStatus: AudioContentStatus.silent);

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_content_warning_badge')),
        findsOneWidget,
      );
      expect(find.text('Possibly silent'), findsOneWidget);
    });

    testWidgets('非 ok 且 totalDuration=0 时不渲染时长行', (tester) async {
      final item = createTestAudioItem(
        name: 'Damaged Audio',
        totalDuration: 0,
        transcriptPath: null,
        transcriptSource: null,
      ).copyWith(contentStatus: AudioContentStatus.damaged);

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.schedule_outlined), findsNothing);
      expect(
        find.byKey(const Key('audio_list_tile_content_warning_badge')),
        findsOneWidget,
      );
    });

    testWidgets('社区合集条目保存 totalDuration 后在列表显示时长', (tester) async {
      final item =
          createTestAudioItem(
            name: 'Community Audio',
            totalDuration: 42,
          ).copyWith(
            remoteAudioId: 'remote-file-1',
            originalDate: DateTime(2025, 5, 30),
          );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.schedule_outlined), findsOneWidget);
      expect(find.textContaining('00:42', findRichText: true), findsOneWidget);
      expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
      expect(
        find.textContaining('2025/5/30', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('Added on:'), findsNothing);
    });

    testWidgets('社区合集条目 totalDuration=0 时不显示时长', (tester) async {
      final item = createTestAudioItem(
        name: 'Community Audio without duration',
        totalDuration: 0,
      ).copyWith(remoteAudioId: 'remote-file-2');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.schedule_outlined), findsNothing);
    });

    testWidgets('contentStatus=ok 时不显示警告徽章', (tester) async {
      final item = createTestAudioItem(
        name: 'Normal Audio',
        transcriptPath: null,
        transcriptSource: null,
      ).copyWith(contentStatus: AudioContentStatus.ok);

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_content_warning_badge')),
        findsNothing,
      );
    });

    testWidgets('contentStatus=null（未检测）时不显示警告徽章', (tester) async {
      final item = createTestAudioItem(
        name: 'Unchecked Audio',
        transcriptPath: null,
        transcriptSource: null,
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_content_warning_badge')),
        findsNothing,
      );
    });
  });

  group('AudioListTile 日期元信息', () {
    Widget buildTile(AudioItem item) {
      return createTestApp(
        Center(
          child: SizedBox(width: 360, child: AudioListTile(audioItem: item)),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ]),
      );
    }

    testWidgets('用户自建普通音频用日历图标展示添加日期', (tester) async {
      final item = createTestAudioItem(name: 'User Audio');

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
      expect(find.textContaining('Added', findRichText: true), findsNothing);
      expect(find.bySemanticsLabel(RegExp('Added:')), findsOneWidget);
      expect(find.textContaining('Released'), findsNothing);
    });

    testWidgets('时长用时钟图标展示并保留无障碍描述', (tester) async {
      final item = createTestAudioItem(name: 'User Audio', totalDuration: 120);

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.schedule_outlined), findsOneWidget);
      expect(find.textContaining('02:00', findRichText: true), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp('Duration: 02:00')), findsOneWidget);
    });

    testWidgets('podcast 单集用日历图标展示发布日期而非添加日期', (tester) async {
      final item = createTestAudioItem(name: 'Podcast Episode').copyWith(
        podcastEpisodeGuid: 'episode-guid-1',
        podcastEnclosureUrl: 'https://example.com/episode.mp3',
        originalDate: DateTime(2025, 3, 31),
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.calendar_today_outlined), findsOneWidget);
      expect(
        find.textContaining('2025/3/31', findRichText: true),
        findsOneWidget,
      );
      expect(find.textContaining('Released', findRichText: true), findsNothing);
      expect(find.textContaining('Added'), findsNothing);
      expect(
        find.bySemanticsLabel(RegExp('Released 2025/3/31')),
        findsOneWidget,
      );
    });

    testWidgets('没有发布日期时不显示日历图标', (tester) async {
      final item = createTestAudioItem(name: 'Podcast Episode').copyWith(
        podcastEpisodeGuid: 'episode-guid-1',
        podcastEnclosureUrl: 'https://example.com/episode.mp3',
        originalDate: null,
      );

      await tester.pumpWidget(buildTile(item));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.calendar_today_outlined), findsNothing);
      expect(find.textContaining('Added'), findsNothing);
    });
  });

  group('AudioListTile Podcast 单集', () {
    testWidgets('未下载单集元信息行显示下载中状态', (tester) async {
      final item =
          createTestAudioItem(
            name: 'Podcast Episode',
            transcriptPath: null,
            transcriptSource: null,
          ).copyWith(
            audioPath: null,
            podcastEpisodeGuid: 'episode-guid-1',
            podcastEnclosureUrl: 'https://example.com/episode.mp3',
            podcastEnclosureType: 'audio/mpeg',
          );

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            podcastDownloadControllerProvider.overrideWith(
              () => _DownloadingAudioImportController(item.id),
            ),
          ]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final status = find.byKey(const Key('audio_list_tile_download_status'));
      expect(
        find.descendant(
          of: status,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: status, matching: find.text('Downloading')),
        findsOneWidget,
      );
    });

    testWidgets('未下载单集点击只进入计划页，不在列表行发起下载', (tester) async {
      final controller = _CountingAudioImportController();
      final item =
          createTestAudioItem(
            name: 'Podcast Episode',
            transcriptPath: null,
            transcriptSource: null,
          ).copyWith(
            audioPath: null,
            podcastEpisodeGuid: 'episode-guid-1',
            podcastEnclosureUrl: 'https://example.com/episode.mp3',
            podcastEnclosureType: 'audio/mpeg',
          );

      await tester.pumpWidget(
        createTestScreen(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            podcastDownloadControllerProvider.overrideWith(() => controller),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Podcast Episode'));
      await tester.pumpAndSettle();

      // 下载由计划页统一确保，列表行点击不再触发下载。
      expect(controller.downloadCalls, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('未下载单集元信息行显示未下载状态，左侧不显示进度环', (tester) async {
      final item =
          createTestAudioItem(
            name: 'Podcast Episode',
            transcriptPath: null,
            transcriptSource: null,
          ).copyWith(
            audioPath: null,
            podcastEpisodeGuid: 'episode-guid-1',
            podcastEnclosureUrl: 'https://example.com/episode.mp3',
            podcastEnclosureType: 'audio/mpeg',
          );

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final status = find.byKey(const Key('audio_list_tile_download_status'));
      expect(
        find.descendant(of: status, matching: _findSemantics('Not downloaded')),
        findsOneWidget,
      );
    });

    testWidgets('单集下载中时元信息行显示下载进度环与下载中状态', (tester) async {
      final item =
          createTestAudioItem(
            name: 'Podcast Episode',
            transcriptPath: null,
            transcriptSource: null,
          ).copyWith(
            audioPath: null,
            podcastEpisodeGuid: 'episode-guid-1',
            podcastEnclosureUrl: 'https://example.com/episode.mp3',
            podcastEnclosureType: 'audio/mpeg',
          );

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            podcastDownloadControllerProvider.overrideWith(
              () => _DownloadingAudioImportController(item.id),
            ),
          ]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final status = find.byKey(const Key('audio_list_tile_download_status'));
      expect(
        find.descendant(
          of: status,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: status, matching: find.text('Downloading')),
        findsOneWidget,
      );
    });

    testWidgets('已下载单集不显示下载状态', (tester) async {
      final item =
          createTestAudioItem(
            name: 'Podcast Episode',
            transcriptPath: null,
            transcriptSource: null,
          ).copyWith(
            audioPath: 'podcast/episode.m4a',
            podcastEpisodeGuid: 'episode-guid-1',
            podcastEnclosureUrl: 'https://example.com/episode.mp3',
            podcastEnclosureType: 'audio/mpeg',
          );

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_download_status')),
        findsNothing,
      );
    });

    testWidgets('未下载社区音频元信息行显示未下载状态，左侧不显示进度环', (tester) async {
      final item = createTestAudioItem(
        name: 'Official Audio',
        transcriptPath: null,
        transcriptSource: null,
      ).copyWith(audioPath: null, remoteAudioId: 'remote-audio-1');

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      final status = find.byKey(const Key('audio_list_tile_download_status'));
      expect(
        find.descendant(of: status, matching: _findSemantics('Not downloaded')),
        findsOneWidget,
      );
    });

    testWidgets('社区音频下载中时元信息行显示下载进度环与下载中状态', (tester) async {
      final item = createTestAudioItem(
        name: 'Official Audio',
        transcriptPath: null,
        transcriptSource: null,
      ).copyWith(audioPath: null, remoteAudioId: 'remote-audio-1');

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            communityDownloadProvider.overrideWith(
              () => _DownloadingCommunity(item.id),
            ),
          ]),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));

      final status = find.byKey(const Key('audio_list_tile_download_status'));
      expect(
        find.descendant(
          of: status,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: status, matching: find.text('Downloading')),
        findsOneWidget,
      );
    });

    testWidgets('已下载社区音频不显示下载状态', (tester) async {
      final item =
          createTestAudioItem(
            name: 'Official Audio',
            transcriptPath: null,
            transcriptSource: null,
          ).copyWith(
            audioPath: 'official/audio.m4a',
            remoteAudioId: 'remote-audio-1',
          );

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_download_status')),
        findsNothing,
      );
    });

    testWidgets('菜单管理字幕 AI 转录音频过长时显示弹窗内错误提示', (tester) async {
      final item = createTestAudioItem(
        name: 'Long Audio',
        totalDuration: 31 * 60, // 超过 AI 转录 30 分钟上限
      ).copyWith(transcriptSource: TranscriptSource.local);

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
            supabaseSessionProvider.overrideWithValue(
              AsyncData<Session?>(_signedInSession()),
            ),
            // 已登录用户视为已解锁（Pro），转录机制测试不被额度闸拦截。
            subscriptionEntitlementOverride(),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subtitles'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Cloud Transcription'));
      await tester.pumpAndSettle();

      await tester.tap(
        find.widgetWithText(FilledButton, 'Start Transcription'),
      );
      await tester.pump();

      expect(find.textContaining('Audio too long'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);

      await tester.pump(const Duration(seconds: 12));
      await tester.pumpAndSettle();

      expect(find.textContaining('Audio too long'), findsNothing);
    });

    testWidgets('单集信息展示简介、网页链接和音频下载链接', (tester) async {
      final item =
          createTestAudioItem(
            name: 'Podcast Episode',
            transcriptPath: null,
            transcriptSource: null,
            totalDuration: 1830,
          ).copyWith(
            audioPath: null,
            podcastEpisodeGuid: 'episode-guid-1',
            podcastEnclosureUrl: 'https://example.com/episode.mp3',
            podcastEnclosureType: 'audio/mpeg',
            description: 'Episode summary for learners.',
            podcastImageUrl: 'https://example.com/episode.jpg',
            podcastLink: 'https://example.com/episode',
          );

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Episode Info'));
      await tester.pumpAndSettle();

      expect(find.text('Podcast Episode'), findsWidgets);
      expect(find.text('Episode summary for learners.'), findsOneWidget);
      expect(find.text('Link'), findsOneWidget);
      expect(find.text('https://example.com/episode'), findsOneWidget);
      expect(find.text('Audio URL'), findsOneWidget);
      expect(find.text('https://example.com/episode.mp3'), findsOneWidget);
      expect(find.text('GUID'), findsNothing);
      expect(find.text('episode-guid-1'), findsNothing);
      expect(find.text('Audio Type'), findsNothing);
      expect(find.text('audio/mpeg'), findsNothing);
      expect(find.byIcon(Icons.open_in_new_rounded), findsNWidgets(2));
      // 时长展示在弹窗 meta 行；audioDuration 文案带「Duration: 」前缀。
      // 列表行同样渲染该时长，故限定在底部弹窗内断言唯一。
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text('Duration: 30:30'),
        ),
        findsOneWidget,
      );
      // 单集封面区域渲染（无图时回退 podcasts 占位图标）。
      expect(find.byIcon(Icons.podcasts_rounded), findsWidgets);
    });

    testWidgets('单集信息用 http guid 兜底展示网页链接', (tester) async {
      final item =
          createTestAudioItem(
            name: 'VOA Episode',
            transcriptPath: null,
            transcriptSource: null,
          ).copyWith(
            audioPath: null,
            podcastEpisodeGuid:
                'https://learningenglish.voanews.com/a/8008768.html',
            podcastEnclosureUrl: 'https://voa-audio.voanews.eu/vle/episode.mp3',
            description: 'VOA episode summary.',
          );

      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 420, child: AudioListTile(audioItem: item)),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Episode Info'));
      await tester.pumpAndSettle();

      expect(find.text('Link'), findsOneWidget);
      expect(
        find.text('https://learningenglish.voanews.com/a/8008768.html'),
        findsOneWidget,
      );
      expect(find.text('Audio URL'), findsOneWidget);
      expect(
        find.text('https://voa-audio.voanews.eu/vle/episode.mp3'),
        findsOneWidget,
      );
    });
  });

  group('AudioListTile 置顶菜单', () {
    final baseItem = createTestAudioItem(id: 'star-1', name: 'Star Audio');

    Widget buildTile(AudioLibraryState libraryState) {
      return createTestApp(
        const _AudioListTileWrapper(),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(libraryState),
          ),
        ]),
      );
    }

    Widget buildCompactTile(AudioLibraryState libraryState) {
      return createTestApp(
        Center(
          child: SizedBox(width: 360, child: const _AudioListTileWrapper()),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(libraryState),
          ),
        ]),
      );
    }

    testWidgets('右侧仅显示一个菜单按钮', (tester) async {
      await tester.pumpWidget(
        buildTile(AudioLibraryState(audioItems: [baseItem])),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const Key('audio_list_tile_menu_hit_area')),
        findsOneWidget,
      );
      expect(svgIcon('assets/icon/pin.svg'), findsNothing);
      expect(svgIcon('assets/icon/pin.svg'), findsNothing);
    });

    testWidgets('已置顶时使用淡背景色标记', (tester) async {
      final pinnedItem = baseItem.copyWith(isPinned: true);
      await tester.pumpWidget(
        buildTile(AudioLibraryState(audioItems: [pinnedItem])),
      );
      await tester.pumpAndSettle();

      final card = tester.widget<Card>(find.byType(Card).first);
      expect(card.color, isNotNull);
    });

    testWidgets('未置顶时卡片保持默认背景', (tester) async {
      await tester.pumpWidget(
        buildTile(AudioLibraryState(audioItems: [baseItem])),
      );
      await tester.pumpAndSettle();

      final card = tester.widget<Card>(find.byType(Card).first);
      expect(card.color, isNull);
    });

    testWidgets('菜单内点击置顶触发 togglePin 并更新背景', (tester) async {
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [baseItem])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      expect(find.text('Pin to Top'), findsOneWidget);

      await tester.tap(find.text('Pin to Top'));
      await tester.pumpAndSettle();

      final card = tester.widget<Card>(find.byType(Card).first);
      expect(card.color, isNotNull);
    });

    testWidgets('菜单首项根据状态显示 pin 或 unpin', (tester) async {
      await tester.pumpWidget(
        buildTile(
          AudioLibraryState(audioItems: [baseItem.copyWith(isPinned: true)]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Unpin'), findsOneWidget);
    });

    testWidgets('菜单展开时点击外部只关闭菜单，不穿透触发下方控件', (tester) async {
      var outsideTaps = 0;
      await tester.pumpWidget(
        createTestApp(
          Column(
            children: [
              const SizedBox(width: 360, child: _AudioListTileWrapper()),
              TextButton(
                onPressed: () => outsideTaps++,
                child: const Text('Outside'),
              ),
            ],
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [baseItem])),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      expect(find.text('Pin to Top'), findsOneWidget);

      await tester.tap(find.text('Outside'), warnIfMissed: false);
      await tester.pumpAndSettle();

      expect(find.text('Pin to Top'), findsNothing);
      expect(outsideTaps, 0);
    });

    testWidgets('鼠标悬停菜单项后关闭菜单，卡片不残留 focus 高亮', (tester) async {
      // 桌面端鼠标交互走 traditional 高亮模式，focus 高亮才会被绘制。
      FocusManager.instance.highlightStrategy =
          FocusHighlightStrategy.alwaysTraditional;
      addTearDown(
        () => FocusManager.instance.highlightStrategy =
            FocusHighlightStrategy.automatic,
      );
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [baseItem])),
      );
      await tester.pumpAndSettle();

      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      addTearDown(mouse.removePointer);
      final menuButton = tester.getCenter(
        find.byKey(const Key('audio_list_tile_menu_hit_area')),
      );
      await mouse.moveTo(menuButton);
      await mouse.down(menuButton);
      await mouse.up();
      await tester.pumpAndSettle();
      // 悬停菜单项会让该项获焦（MenuItemButton.requestFocusOnHover）。
      await mouse.moveTo(tester.getCenter(find.text('Pin to Top')));
      await tester.pumpAndSettle();

      List<InkHighlight> activeCardHighlights() {
        final cardInk = Material.of(tester.element(find.text('Star Audio')));
        // debugInkFeatures 仅在 MaterialInkController 的渲染实现上可见，测试内窄范围 dynamic 访问；
        // 尚未创建过任何墨水效果时为 null。
        final features =
            ((cardInk as dynamic).debugInkFeatures as List<InkFeature>?) ??
            const <InkFeature>[];
        return features
            .whereType<InkHighlight>()
            .where((InkHighlight h) => h.active)
            .toList();
      }

      expect(activeCardHighlights(), isEmpty, reason: '菜单展开时卡片不应整卡变灰');

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await mouse.moveTo(Offset.zero);
      await tester.pumpAndSettle();

      expect(activeCardHighlights(), isEmpty, reason: '菜单关闭后卡片不应残留灰底');
    });

    testWidgets('社区音频菜单显示更新字幕，不显示管理字幕', (tester) async {
      final communityItem = baseItem.copyWith(
        remoteAudioId: 'remote-audio-1',
        transcriptPath: null,
      );
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [communityItem])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Update Subtitles'), findsOneWidget);
      expect(find.text('Subtitles'), findsNothing);
      expect(find.text('Edit subtitles'), findsNothing);
    });

    testWidgets('已下载的网盘素材菜单隐藏重命名', (tester) async {
      final item = baseItem.copyWith(
        audioPath: 'audio/cloud.mp3',
        podcastEnclosureUrl: 'cloud://baidu/1/2.mp3',
      );
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [item])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Rename'), findsNothing);
      expect(find.text('Subtitles'), findsOneWidget);
    });

    testWidgets('用户音频有字幕时仅显示统一字幕菜单', (tester) async {
      final item = baseItem.copyWith(transcriptPath: 'transcripts/user.srt');
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [item])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Rename'), findsOneWidget);
      expect(find.text('Subtitles'), findsOneWidget);
      expect(find.text('Edit subtitles'), findsNothing);
    });

    testWidgets('用户音频无字幕时不显示编辑字幕菜单', (tester) async {
      final item = baseItem.copyWith(
        transcriptPath: null,
        transcriptSource: null,
      );
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [item])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Subtitles'), findsOneWidget);
      expect(find.text('Edit subtitles'), findsNothing);
    });

    testWidgets('播客单集菜单不显示删除项，仍保留单集信息项', (tester) async {
      final episode = baseItem.copyWith(
        podcastEpisodeGuid: 'episode-guid-1',
        podcastEnclosureUrl: 'https://example.com/episode.mp3',
        transcriptPath: null,
        transcriptSource: null,
      );
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [episode])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      // 单集由 feed 统一管理，删除后刷新会重新插回，故隐藏删除项。
      expect(find.text('Delete'), findsNothing);
      // 播客专属能力（单集信息）未被误伤。
      expect(find.text('Episode Info'), findsOneWidget);
    });

    testWidgets('用户音频菜单仍显示删除项', (tester) async {
      final item = baseItem.copyWith(
        transcriptPath: null,
        transcriptSource: null,
      );
      await tester.pumpWidget(
        buildCompactTile(AudioLibraryState(audioItems: [item])),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Delete'), findsOneWidget);
      expect(find.text('Episode Info'), findsNothing);
      expect(find.byType(Divider), findsOneWidget);
    });

    testWidgets('点击社区更新字幕直接替换字幕，不弹确认框', (tester) async {
      final communityItem = baseItem.copyWith(
        remoteAudioId: 'remote-audio-1',
        transcriptPath: 'transcripts/official_x.srt',
      );
      final community = _RecordingSubtitleUpdateCommunity();
      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 360, child: const _AudioListTileWrapper()),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(
                AudioLibraryState(audioItems: [communityItem]),
              ),
            ),
            communityDownloadProvider.overrideWith(() => community),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update Subtitles'));
      await tester.pumpAndSettle();

      expect(find.text('Update subtitles?'), findsNothing);
      expect(community.updatedAudioIds, [communityItem.id]);
    });
  });

  group('AudioListTile 当前播放展示', () {
    final baseItem = createTestAudioItem(
      id: 'playing-1',
      name: 'Playing Audio',
    );

    Widget buildCollectionTile() {
      return createTestApp(
        AudioListTile(audioItem: baseItem, collectionId: 'collection-1'),
        overrides: dedupeOverrides([
          appSettingsProvider.overrideWith(
            () => TestAppSettings(const AppSettingsState()),
          ),
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [baseItem])),
          ),
          collectionListProvider.overrideWith(() => TestCollectionList()),
          tagListProvider.overrideWith(() => TestTagList()),
          listeningPracticeProvider.overrideWith(
            () => TestListeningPractice(
              ListeningPracticeState(currentAudioItem: baseItem),
            ),
          ),
          audioEngineProvider.overrideWith(() => TestAudioEngine()),
          learningProgressProvider.overrideWith(
            () => TestLearningProgressNotifier(),
          ),
          learningSessionProvider.overrideWith(() => TestLearningSession()),
          blindListenPlayerProvider.overrideWith(() => TestBlindListenPlayer()),
        ]),
      );
    }

    testWidgets('合集上下文当前播放时不显示 Last 标签', (tester) async {
      await tester.pumpWidget(buildCollectionTile());
      await tester.pumpAndSettle();

      final card = tester.widget<Card>(find.byType(Card).first);
      expect(card.color, isNull, reason: '当前播放态不应持久保留卡片背景色');
      expect(find.text('Last'), findsNothing);
      expect(find.text('上次'), findsNothing);
      expect(svgIcon('assets/icon/pin.svg'), findsNothing);
      expect(find.byType(MenuAnchor), findsOneWidget);
    });
  });

  group('AudioListTile 暂停学习菜单', () {
    final baseItem = createTestAudioItem(id: 'pause-1', name: 'Pause Audio');

    LearningProgress makeProgress({required bool isPaused}) {
      return LearningProgress(
        audioItemId: baseItem.id,
        currentStage: LearningStage.review2,
        currentSubStage: SubStageType.blindListen,
        lastStageCompletedAt: DateTime(2026, 5, 1),
        updatedAt: DateTime(2026, 5, 1),
        isPaused: isPaused,
      );
    }

    Widget buildWithProgress(LearningProgress progress) {
      return createTestApp(
        Center(
          child: SizedBox(width: 360, child: const _AudioListTileWrapper()),
        ),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [baseItem])),
          ),
          learningProgressProvider.overrideWith(
            () => TestLearningProgressNotifier(
              LearningProgressState(
                progressMap: {progress.audioItemId: progress},
              ),
            ),
          ),
        ]),
      );
    }

    testWidgets('未暂停时菜单显示 Pause，点击弹出确认弹窗', (tester) async {
      await tester.pumpWidget(buildWithProgress(makeProgress(isPaused: false)));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      expect(find.text('Pause'), findsOneWidget);
      expect(find.text('Resume Learning'), findsNothing);

      await tester.tap(find.text('Pause'));
      await tester.pumpAndSettle();

      expect(find.text('Pause Learning?'), findsOneWidget);
      expect(
        find.textContaining('Review scheduling for this audio will stop'),
        findsOneWidget,
      );
    });

    testWidgets('暂停态下菜单显示 Resume Learning，且卡片显示 Paused chip', (tester) async {
      await tester.pumpWidget(buildWithProgress(makeProgress(isPaused: true)));
      await tester.pumpAndSettle();

      // 卡片上的轮次 chip 被替换为「Paused」
      expect(find.text('Paused'), findsOneWidget);

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('More'));
      await tester.pumpAndSettle();

      expect(find.text('Resume Learning'), findsOneWidget);
      expect(find.text('Pause'), findsNothing);
    });

    testWidgets('未开始学习的音频不显示暂停菜单项', (tester) async {
      await tester.pumpWidget(
        createTestApp(
          Center(
            child: SizedBox(width: 360, child: const _AudioListTileWrapper()),
          ),
          overrides: dedupeOverrides([
            audioLibraryProvider.overrideWith(
              () => TestAudioLibrary(AudioLibraryState(audioItems: [baseItem])),
            ),
            learningProgressProvider.overrideWith(
              () => TestLearningProgressNotifier(),
            ),
          ]),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('audio_list_tile_menu_hit_area')));
      await tester.pumpAndSettle();

      expect(find.text('Pause'), findsNothing);
      expect(find.text('Resume Learning'), findsNothing);
    });
  });
}
