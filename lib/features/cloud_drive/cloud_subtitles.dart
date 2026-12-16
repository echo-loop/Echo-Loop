import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:subtitle/subtitle.dart' show SubtitleType;

import '../../services/app_logger.dart';
import '../../utils/app_data_dir.dart';
import '../../utils/transcript_picker.dart';
import '../audio_import/subtitle_pairing.dart';
import 'cloud_source.dart';

final cloudSubtitlesProvider = Provider<CloudSubtitles>(CloudSubtitles.new);

class CloudSubtitles {
  CloudSubtitles(this.ref);
  final Ref ref;
  final _pending = <Uri, Future<String>>{};

  Future<String> download(Uri uri, String format) => _pending.putIfAbsent(
    uri,
    () => _download(uri, format).whenComplete(() {
      _pending.remove(uri);
    }),
  );

  Future<String> _download(Uri uri, String format) async {
    final source = ref.read(cloudSourcesProvider)[uri.host];
    if (source == null ||
        uri.scheme != 'cloud' ||
        !subtitleImportExtensions.contains(format)) {
      throw StateError('网盘字幕来源或格式无效');
    }
    AppLogger.log('CloudDrive', '开始获取字幕 格式=$format');
    // 后台下载器只接受应用数据目录下的目标路径。
    final root = await getAppDataDirectory();
    final dir = await root.createTemp('cloud-subtitle-');
    try {
      final file = File('${dir.path}/subtitle.$format');
      await source.download(uri, file.path, 'subtitle.$format', null, null);
      final decoded = await decodeTranscriptBytes(
        await file.readAsBytes(),
        type: format == 'vtt' ? SubtitleType.vtt : SubtitleType.srt,
      );
      return decoded.text;
    } finally {
      await dir.delete(recursive: true);
    }
  }
}
