import 'package:flutter_test/flutter_test.dart';

import 'package:echo_loop/features/podcast/podcast_sync_key.dart';

void main() {
  test('Apple 键与 Feed 地址无关，且可以从占位地址还原', () {
    const input = 'https://itunes.apple.com/us/podcast/show/id123?i=456';
    final before = PodcastSyncKey.derive(
      inputUrl: input,
      feedUrl: 'https://a.test',
    );
    final after = PodcastSyncKey.derive(
      inputUrl: input,
      feedUrl: 'https://b.test',
    );
    expect(before?.value, input);
    expect(before?.isApple, isTrue);
    expect(PodcastSyncKey.parse('apple:123'), isNull);
    expect(after?.value, before?.value);
    final restored = PodcastSyncKey.parse(before!.value)!;
    expect(
      PodcastSyncKey.derive(inputUrl: restored.inputUrl, feedUrl: null)?.value,
      before.value,
    );
  });

  test('RSS 键保留查询、片段与转义路径，且可以从占位地址还原', () {
    final key = PodcastSyncKey.derive(
      inputUrl: ' HTTPS://EXAMPLE.COM/a%2Fb///?q=1#episode ',
      feedUrl: null,
    )!;
    expect(key.value, 'HTTPS://EXAMPLE.COM/a%2Fb///?q=1#episode');
    final restored = PodcastSyncKey.parse(key.value)!;
    expect(
      PodcastSyncKey.derive(
        inputUrl: restored.inputUrl,
        feedUrl: 'https://other.test',
      )?.value,
      key.value,
    );
  });

  test('播客 URL 上限按 UTF-8 字节数计算', () {
    const prefix = 'https://example.com/';
    final url = '$prefix${'é' * ((2048 - prefix.length) ~/ 2)}';
    expect(PodcastSyncKey.parse(url)?.value, url);
    expect(PodcastSyncKey.parse('$url\u00e9'), isNull);
  });

  test('旧订阅可退回 Feed URL，私有凭据和超长地址仅在本机保留', () {
    expect(
      PodcastSyncKey.derive(
        inputUrl: ' ',
        feedUrl: 'http://example.com/',
      )?.value,
      'http://example.com/',
    );
    expect(
      PodcastSyncKey.derive(
        inputUrl: 'https://secret@example.com/feed',
        feedUrl: null,
      ),
      isNull,
    );
    expect(
      PodcastSyncKey.derive(
        inputUrl: 'https://example.com/${'a' * 2048}',
        feedUrl: null,
      ),
      isNull,
    );
    expect(PodcastSyncKey.parse('rss:https://example.com/feed/'), isNull);
    expect(PodcastSyncKey.parse('rss:https://@example.com/feed'), isNull);
    expect(PodcastSyncKey.derive(inputUrl: null, feedUrl: null), isNull);
  });
}
