import 'package:echo_loop/models/collection.dart';
import 'package:echo_loop/models/collection_content_status.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Collection community({required bool pending}) {
    return Collection(
      id: 'community-1',
      name: 'Community English',
      createdDate: DateTime(2026, 6, 12),
      source: CollectionSource.community,
      remoteId: 'remote-1',
      communityContentPending: pending,
    );
  }

  Collection podcast({String? metaJson, String? refreshError}) {
    return Collection(
      id: 'podcast-1',
      name: '6 Minute English',
      createdDate: DateTime(2026, 6, 12),
      source: CollectionSource.podcast,
      podcastMetaJson: metaJson,
      podcastLastRefreshError: refreshError,
    );
  }

  group('社区合集', () {
    test('资料已补全时为 ready，即使失败记录残留', () {
      expect(
        collectionContentStatus(
          community(pending: false),
          failedCommunityIds: {'community-1'},
        ),
        CollectionContentStatus.ready,
      );
    });

    test('待补全且没有失败记录时为 loading', () {
      expect(
        collectionContentStatus(
          community(pending: true),
          failedCommunityIds: const {},
        ),
        CollectionContentStatus.loading,
      );
    });

    test('待补全且最近一次加载失败时为 failed', () {
      expect(
        collectionContentStatus(
          community(pending: true),
          failedCommunityIds: {'community-1'},
        ),
        CollectionContentStatus.failed,
      );
    });
  });

  group('播客合集', () {
    test('刷新出错时为 failed，即使元信息缺失', () {
      expect(
        collectionContentStatus(
          podcast(refreshError: 'Exception: rss failed'),
          failedCommunityIds: const {},
        ),
        CollectionContentStatus.failed,
      );
    });

    test('元信息尚未加载且无错误时为 loading', () {
      expect(
        collectionContentStatus(podcast(), failedCommunityIds: const {}),
        CollectionContentStatus.loading,
      );
    });

    test('元信息已加载时为 ready', () {
      expect(
        collectionContentStatus(
          podcast(metaJson: '{"title":"6 Minute English"}'),
          failedCommunityIds: const {},
        ),
        CollectionContentStatus.ready,
      );
    });
  });

  test('本地合集始终为 ready', () {
    final local = Collection(
      id: 'local-1',
      name: 'Mine',
      createdDate: DateTime(2026, 6, 12),
    );

    expect(
      collectionContentStatus(local, failedCommunityIds: const {}),
      CollectionContentStatus.ready,
    );
  });
}
