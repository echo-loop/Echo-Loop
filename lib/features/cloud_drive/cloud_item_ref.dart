/// 网盘合集中一个文件的稳定引用，持久化形式为 `cloud://服务商/账号/文件ID.扩展名`。
///
/// 该地址同时是条目的去重标识与下载地址；扩展名用于在下载前判断媒体类型。
final class CloudItemRef {
  const CloudItemRef({
    required this.provider,
    required this.accountId,
    required this.fileId,
  });

  static const _scheme = 'cloud';

  final String provider;
  final String accountId;

  /// 服务商的文件 ID 加扩展名，例如 `12345.mp3`。
  final String fileId;

  /// 解析条目地址；不是网盘文件时返回 null。
  static CloudItemRef? tryParse(String? url) {
    final uri = url == null ? null : Uri.tryParse(url);
    if (uri == null || uri.scheme != _scheme || uri.host.isEmpty) return null;
    return switch (uri.pathSegments) {
      [final accountId, final fileId]
          when accountId.isNotEmpty && fileId.isNotEmpty =>
        CloudItemRef(provider: uri.host, accountId: accountId, fileId: fileId),
      _ => null,
    };
  }

  Uri get uri =>
      Uri(scheme: _scheme, host: provider, pathSegments: [accountId, fileId]);
}
