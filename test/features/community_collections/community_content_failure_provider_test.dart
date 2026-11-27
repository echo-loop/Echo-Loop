import 'package:echo_loop/features/community_collections/data/community_content_failure_store.dart';
import 'package:echo_loop/features/community_collections/providers/community_content_failure_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late CommunityContentFailureStore store;
  late ProviderContainer container;

  setUp(() {
    store = CommunityContentFailureStore();
    container = ProviderContainer(
      overrides: [
        communityContentFailureStoreProvider.overrideWithValue(store),
      ],
    );
  });

  tearDown(() {
    container.dispose();
    store.dispose();
  });

  test('初始值镜像存储中已有的失败记录', () {
    store.recordAttempt('a', failed: true);

    expect(container.read(communityContentFailuresProvider), {'a'});
  });

  test('存储的失败记录变化后，provider 同步更新', () async {
    container.read(communityContentFailuresProvider);

    store.recordAttempt('b', failed: true);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(communityContentFailuresProvider), {'b'});

    store.recordAttempt('b', failed: false);
    await Future<void>.delayed(Duration.zero);
    expect(container.read(communityContentFailuresProvider), isEmpty);
  });
}
