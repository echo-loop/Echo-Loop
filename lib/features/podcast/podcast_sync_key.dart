import 'dart:convert';

import '../user_sync/domain/sync_json.dart' show maxNaturalKeyBytes;
import 'podcast_url_resolver.dart';

/// 播客订阅的自然键，由创建时保存的输入地址派生。
final class PodcastSyncKey {
  const PodcastSyncKey._(this.value, this.inputUrl);

  static final _authorityWithUserInfo = RegExp(
    r'^https?://[^/?#]*@',
    caseSensitive: false,
  );
  static final _whitespace = RegExp(r'\s');

  final String value;
  final String inputUrl;

  static PodcastSyncKey? derive({
    required String? inputUrl,
    required String? feedUrl,
  }) {
    final input = inputUrl?.trim();
    final address = input == null || input.isEmpty ? feedUrl?.trim() : input;
    if (address == null || address.isEmpty) return null;
    return parse(address);
  }

  bool get isApple =>
      PodcastUrlResolver.extractApplePodcastId(Uri.parse(inputUrl)) != null;

  static PodcastSyncKey? parse(String address) {
    if (utf8.encode(address).length > maxNaturalKeyBytes ||
        _whitespace.hasMatch(address) ||
        _parseAddress(address) == null) {
      return null;
    }
    return PodcastSyncKey._(address, address);
  }

  static Uri? _parseAddress(String address) {
    final uri = Uri.tryParse(address);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https') ||
        uri.host.isEmpty ||
        _authorityWithUserInfo.hasMatch(address) ||
        address.contains(r'\')) {
      return null;
    }
    return uri;
  }
}
