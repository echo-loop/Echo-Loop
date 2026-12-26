import 'package:echo_loop/features/community_collections/data/community_content_failure_store.dart';
import 'package:echo_loop/features/community_collections/data/community_sync_service.dart';
import 'package:echo_loop/features/community_collections/providers/community_content_failure_provider.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:echo_loop/providers/collection_provider.dart';
import 'package:echo_loop/screens/collection_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';

import '../helpers/mock_providers.dart';
import '../helpers/test_app.dart';
import '../helpers/toast_helpers.dart';

class _MockCommunitySyncService extends Mock implements CommunitySyncService {}

void main() {
  final collection = Collection(
    id: 'community-local-1',
    name: 'Community English',
    createdDate: DateTime(2026, 6, 12),
    source: CollectionSource.community,
    remoteId: 'community-remote-1',
  );

  AudioItem audioItem() => AudioItem(
    id: 'audio-1',
    name: 'Short lesson',
    audioPath: null,
    addedDate: DateTime(2026, 6, 12),
  );

  CommunitySyncCompleted completed({
    int failedCollections = 0,
    int failedFiles = 0,
  }) => CommunitySyncCompleted(
    collectionsScanned: 1,
    collectionsDeprecated: 0,
    collectionsUndeprecated: 0,
    filesAdded: 0,
    filesRemoved: 0,
    failedCollections: failedCollections,
    failedFiles: failedFiles,
  );

  /// 订阅后资料尚未补全的同一合集。
  final pendingCollection = collection.copyWith(communityContentPending: true);

  /// [settle] 为 false 时只做单帧构建：资料加载中的转圈会持续动画，pumpAndSettle 无法结束。
  Future<_MockCommunitySyncService> pumpScreen(
    WidgetTester tester, {
    required CommunitySyncOutcome outcome,
    List<AudioItem> audioItems = const [],
    Collection? target,
    Set<String> failedIds = const {},
    bool settle = true,
  }) async {
    final syncService = _MockCommunitySyncService();
    when(
      () => syncService.syncCollection('community-local-1'),
    ).thenAnswer((_) async => outcome);
    final failures = CommunityContentFailureStore();
    addTearDown(failures.dispose);
    for (final id in failedIds) {
      failures.recordAttempt(id, failed: true);
    }

    await tester.pumpWidget(
      createTestScreen(
        const CollectionDetailScreen(collectionId: 'community-local-1'),
        overrides: dedupeOverrides([
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: audioItems)),
          ),
          collectionListProvider.overrideWith(
            () => TestCollectionList(
              CollectionState(
                rawCollections: [target ?? collection],
                audioIdsMap: {
                  'community-local-1': audioItems
                      .map((item) => item.id)
                      .toList(),
                },
              ),
            ),
          ),
          communitySyncServiceProvider.overrideWithValue(syncService),
          communityContentFailureStoreProvider.overrideWithValue(failures),
        ]),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump();
    }
    return syncService;
  }

  testWidgets('待补全的社区订阅资料未到时显示加载中，而不是暂无文件', (tester) async {
    await pumpScreen(
      tester,
      outcome: completed(),
      target: pendingCollection,
      settle: false,
    );

    expect(find.text('Loading content…'), findsOneWidget);
    expect(find.text('This collection has no audio yet'), findsNothing);
  });

  testWidgets('待补全的社区订阅加载失败时显示失败提示，且可下拉重试', (tester) async {
    final syncService = await pumpScreen(
      tester,
      outcome: completed(),
      target: pendingCollection,
      failedIds: {'community-local-1'},
      settle: false,
    );

    expect(
      find.text('Failed to load content. Pull down to retry.'),
      findsOneWidget,
    );
    expect(find.text('Loading content…'), findsNothing);

    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    verify(() => syncService.syncCollection('community-local-1')).called(1);
  });

  testWidgets('已下架的社区合集仍说明下架原因而不是加载中', (tester) async {
    await pumpScreen(
      tester,
      outcome: completed(),
      target: collection.copyWith(deprecatedAt: DateTime(2026, 6, 13)),
    );

    expect(
      find.text(
        'This collection has been removed. You can still use the local copy.',
      ),
      findsOneWidget,
    );
    expect(find.text('Loading content…'), findsNothing);
  });

  testWidgets('短社区合集列表下拉强制同步当前合集', (tester) async {
    final syncService = await pumpScreen(
      tester,
      audioItems: [audioItem()],
      outcome: completed(failedFiles: 1),
    );

    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();

    verify(() => syncService.syncCollection('community-local-1')).called(1);
    expect(appToastFinder, findsOneWidget);
    await dismissToasts(tester);
  });

  testWidgets('空社区合集也可以下拉强制同步当前合集', (tester) async {
    final syncService = await pumpScreen(
      tester,
      audioItems: const [],
      outcome: completed(),
    );

    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();

    verify(() => syncService.syncCollection('community-local-1')).called(1);
    expect(appToastFinder, findsNothing);
  });

  testWidgets('同步完全失败时显示错误反馈', (tester) async {
    final syncService = await pumpScreen(
      tester,
      audioItems: [audioItem()],
      outcome: const CommunitySyncFailed('network unavailable'),
    );

    await tester.drag(find.byType(ListView).first, const Offset(0, 500));
    await tester.pumpAndSettle();

    verify(() => syncService.syncCollection('community-local-1')).called(1);
    expect(appToastFinder, findsOneWidget);
    await dismissToasts(tester);
  });
}
