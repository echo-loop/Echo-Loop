import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/collection.dart' show CloudFolder;
import '../../services/app_logger.dart';
import '../../services/background_file_download_service.dart';
import '../audio_import/audio_import_cancel.dart';
import '../audio_import/subtitle_pairing.dart';
import '../baidu_netdisk/data/baidu_netdisk_api.dart';
import '../baidu_netdisk/providers/baidu_netdisk_providers.dart';

import 'cloud_failure.dart';
import 'cloud_item_ref.dart';

typedef CloudMedia = ({
  Uri uri,
  Uri? subtitle,
  String name,
  DateTime? modified,
});

abstract interface class CloudSource {
  /// 校验本机已授权 [accountId] 对应的网盘账号；未授权或账号不符时抛出 [CloudFailure]。
  Future<void> authorize(String accountId);
  Future<List<CloudMedia>> list(CloudFolder folder);
  Future<void> download(
    Uri file,
    String path,
    String name,
    CancelToken? cancel,
    void Function(int, int?)? progress,
  );
}

final cloudSourcesProvider = Provider<Map<String, CloudSource>>(
  (ref) => {'baidu': BaiduSource(ref)},
);

class BaiduSource implements CloudSource {
  BaiduSource(this.ref);
  final Ref ref;

  Future<String> _token(String accountId) async {
    final token = await ref
        .read(baiduCredentialRepositoryProvider)
        .getValidAccessToken();
    if (token == null) throw CloudFailure.authorization;
    final profile = await ref
        .read(baiduNetdiskApiProvider)
        .fetchAccountProfile(accessToken: token);
    if (profile.uk.toString() != accountId) {
      throw CloudFailure.accountChanged;
    }
    return token;
  }

  @override
  Future<void> authorize(String accountId) => _token(accountId);

  @override
  Future<List<CloudMedia>> list(CloudFolder folder) async {
    final token = await _token(folder.accountId);
    final api = ref.read(baiduNetdiskApiProvider);
    final files = <int, CloudMedia>{};
    final entries = await api.listAllDirectoryEntries(
      accessToken: token,
      path: folder.path,
    );
    // 汇总所有分页后再配对，字幕与媒体可能分属不同页。
    final byName = {
      for (final entry in entries)
        if (!entry.isDirectory && entry.fsId > 0) entry.name: entry,
    };
    final matches = matchSubtitlesForAudios(byName.keys);
    Uri fileUri(int id, String extension) => CloudItemRef(
      provider: folder.provider,
      accountId: folder.accountId,
      fileId: '$id.$extension',
    ).uri;
    for (final entry in byName.values) {
      if (!isImportablePrimaryMediaExtension(entry.extension)) continue;
      final subtitle = byName[matches[entry.name]];
      files[entry.fsId] = (
        uri: fileUri(entry.fsId, entry.extension),
        subtitle: subtitle == null
            ? null
            : fileUri(subtitle.fsId, subtitle.extension),
        name: entry.name,
        modified: entry.modifiedAt,
      );
    }
    return files.values.toList();
  }

  @override
  Future<void> download(
    Uri file,
    String path,
    String name,
    CancelToken? cancel,
    void Function(int, int?)? progress,
  ) async {
    final token = await _token(file.pathSegments.first);
    final id = int.parse(file.pathSegments.last.split('.').first);
    final api = ref.read(baiduNetdiskApiProvider);
    cancel?.throwIfCanceled();
    final links = await api.fetchDownloadLinks(accessToken: token, fsIds: [id]);
    final link = links[id];
    if (link == null) throw StateError('网盘文件不可用');
    cancel?.throwIfCanceled();
    AppLogger.log('CloudDrive', '提交后台下载');
    await api.downloadToFile(
      accessToken: token,
      dlink: link.dlink,
      savePath: path,
      displayName: name,
      resourceKey: resourceKeyForUrl(file),
      cancelToken: cancel,
      onProgress: progress,
    );
    AppLogger.log('CloudDrive', '后台下载完成');
  }
}
