/// 单词发音仓库：优先现有 CDN 音频，缺失时通过 speak-word API 获取并缓存。
///
/// 只负责「给出可播放的本地文件或 null」。
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app_logger.dart';
import '../reliable_http_downloader.dart';
import '../runtime_endpoint_router.dart';
import '../../utils/file_size.dart';
import 'speak_word_api_client.dart';
import 'word_audio_identity.dart';

const _logTag = 'WordAudio';

/// CDN 上单词音频所在的路径前缀（locale 目录与生成端一致）。
const _cdnDirectory = 'words/en-US';

class WordAudioRepository {
  WordAudioRepository({
    required this._downloader,
    required this._resolveCacheDir,
    required this._endpointRouter,
    this._speakWordApi,
  });

  final ReliableHttpDownloader _downloader;
  final Future<Directory> Function() _resolveCacheDir;
  final RuntimeEndpointRouter _endpointRouter;
  final SpeakWordApiClient? _speakWordApi;

  /// 同一文件的并发解析共享一次下载，点击与后台预热不会重复请求。
  final _inFlight = <String, Future<String?>>{};

  /// 本进程内已确认 CDN 不存在的文件。404 是确定性结果，无需每次点击都请求。
  final _missingFileNames = <String>{};
  final _missingSpeakWordMp3Names = <String>{};
  final _speakWordInFlight = <String, Future<String?>>{};

  /// 清理旧 M4A 与 speak-word MP3 本地缓存，并允许下次重新查询 CDN。
  Future<int> clearLocalCache() async {
    final cacheRoot = await _resolveCacheDir();
    var freedBytes = 0;
    for (final directoryName in const ['word_audio', 'speak_word']) {
      final directory = Directory(p.join(cacheRoot.path, directoryName));
      if (!await directory.exists()) continue;
      freedBytes += await calculateDirectorySize(directory);
      await directory.delete(recursive: true);
    }
    _missingFileNames.clear();
    _missingSpeakWordMp3Names.clear();
    AppLogger.log('WordAudio', '本地缓存已清理：bytes=$freedBytes');
    return freedBytes;
  }

  /// 返回 [text] 的本地音频路径；无法提供音频时返回 null。
  Future<String?> resolve(String text) async {
    final fileName = wordAudioFileName(text);
    if (fileName == null || _missingFileNames.contains(fileName)) return null;
    final running = _inFlight[fileName];
    if (running != null) return running;
    final future = _fetch(fileName);
    _inFlight[fileName] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(fileName);
    }
  }

  /// 先查现有词音缓存；未命中时通过后端 API 创建或取得新词音并缓存。
  /// API 不可用或文本不符合接口合同则返回 null，不回退离线 TTS。
  Future<String?> resolveWithSpeakWordApi(
    String text, {
    required String locale,
  }) async {
    if (_speakWordApi != null && supportsSpeakWordText(text)) {
      final cachedM4a = await _cachedM4aPath(text);
      if (cachedM4a != null) return cachedM4a;

      final cachedMp3 = await _cachedSpeakWordPath(text, locale);
      if (cachedMp3 != null) return cachedMp3;
    } else {
      return resolve(text);
    }

    final normalized = normalizeWordForAudio(text);
    final key = '$locale|$normalized';
    final running = _speakWordInFlight[key];
    if (running != null) return running;
    final future = _createSpeakWordAudio(normalized, locale: locale);
    _speakWordInFlight[key] = future;
    try {
      return await future;
    } finally {
      _speakWordInFlight.remove(key);
    }
  }

  Future<String?> _createSpeakWordAudio(
    String text, {
    required String locale,
  }) async {
    try {
      final digest = speakWordAudioDigest(text);
      final cacheDirectory = await _resolveCacheDir();
      final cachedFile = File(
        p.join(cacheDirectory.path, 'speak_word', locale, '$digest.mp3'),
      );
      await cachedFile.parent.create(recursive: true);
      // 并行检查两种 CDN 格式以缩短等待；都命中时仍优先使用存量 M4A。
      final m4aFuture = resolve(text);
      final mp3Future = _downloadSpeakWordMp3(
        digest,
        locale: locale,
        savePath: cachedFile.path,
      );
      final m4aFile = await m4aFuture;
      if (m4aFile != null) return m4aFile;
      final mp3File = await mp3Future;
      if (mp3File != null) return mp3File;

      AppLogger.log(_logTag, 'CDN 音频未命中，调用 speak-word API：locale=$locale');
      final audio = await _speakWordApi!.createAudio(
        text: text,
        locale: locale,
      );
      final audioBytes = audio.audioBytes;
      if (audioBytes != null) {
        await cachedFile.writeAsBytes(audioBytes, flush: true);
        AppLogger.log(
          _logTag,
          '单词发音 API 音频已写入本地缓存：${cachedFile.uri.pathSegments.last} '
          'bytes=${audioBytes.length}',
        );
        return cachedFile.path;
      }

      final uri = audio.audioUrl;
      if (uri == null) {
        throw const FormatException('单词发音 API 未返回音频内容');
      }
      final fileName = p.basename(uri.path);
      final expectedUri = _endpointRouter.staticCdnUri(
        '/words/$locale/$digest.mp3',
      );
      if (fileName != '$digest.mp3' || !_isExpectedCdnUri(uri, expectedUri)) {
        AppLogger.log(_logTag, '单词发音 API 返回了无效 CDN 地址或文件名：$fileName');
        return null;
      }
      final result = await _downloader.download(
        uri: uri,
        savePath: cachedFile.path,
        allowResume: false,
      );
      AppLogger.log(
        _logTag,
        '单词发音 API 音频下载完成：$fileName bytes=${result.bytesWritten}',
      );
      return cachedFile.path;
    } on DioException catch (error) {
      AppLogger.log(_logTag, '单词发音 API 请求失败：${error.type.name}');
      return null;
    } on ReliableDownloadException catch (error) {
      AppLogger.log(_logTag, '单词发音 API 音频下载失败：$error');
      return null;
    } on FileSystemException catch (error) {
      AppLogger.log(_logTag, '单词发音 API 缓存写入失败：$error');
      return null;
    } on FormatException catch (error) {
      AppLogger.log(_logTag, '单词发音 API 响应无效：$error');
      return null;
    }
  }

  Future<String?> _cachedSpeakWordPath(String text, String locale) async {
    final digest = speakWordAudioDigest(text);
    final cacheDirectory = await _resolveCacheDir();
    final file = File(
      p.join(cacheDirectory.path, 'speak_word', locale, '$digest.mp3'),
    );
    if (!await file.exists() || await file.length() == 0) return null;
    AppLogger.log(_logTag, '单词发音 API 本地缓存命中：$digest.mp3');
    return file.path;
  }

  Future<String?> _cachedM4aPath(String text) async {
    final fileName = wordAudioFileName(text);
    if (fileName == null || _missingFileNames.contains(fileName)) return null;
    final file = File(p.join(await _localDirectory(), fileName));
    if (!await file.exists()) return null;
    if (await file.length() == 0) {
      await file.delete();
      return null;
    }
    AppLogger.log(_logTag, 'M4A 本地缓存命中：$fileName');
    return file.path;
  }

  Future<String?> _downloadSpeakWordMp3(
    String digest, {
    required String locale,
    required String savePath,
  }) async {
    final fileName = '$digest.mp3';
    if (_missingSpeakWordMp3Names.contains('$locale|$fileName')) return null;
    final uri = _endpointRouter.staticCdnUri('/words/$locale/$fileName');
    try {
      final result = await _downloader.download(
        uri: uri,
        savePath: savePath,
        allowResume: false,
      );
      AppLogger.log(
        _logTag,
        'MP3 CDN 下载完成：locale=$locale file=$fileName '
        'bytes=${result.bytesWritten}',
      );
      return savePath;
    } on ReliableDownloadException catch (error) {
      if (error.kind == ReliableDownloadFailure.httpStatus &&
          error.statusCode == 404) {
        _missingSpeakWordMp3Names.add('$locale|$fileName');
        AppLogger.log(_logTag, 'MP3 CDN 不存在：$fileName');
      } else {
        AppLogger.log(_logTag, 'MP3 CDN 下载失败：$error');
      }
      return null;
    } on FileSystemException catch (error) {
      AppLogger.log(_logTag, 'MP3 CDN 缓存写入失败：$error');
      return null;
    }
  }

  bool _isExpectedCdnUri(Uri uri, Uri expectedUri) =>
      uri.scheme == expectedUri.scheme &&
      uri.host == expectedUri.host &&
      uri.port == expectedUri.port &&
      uri.path == expectedUri.path &&
      uri.userInfo.isEmpty &&
      uri.fragment.isEmpty;

  /// API 接受 1–5 个 ASCII 英文词，总长度不超过 100 字符。
  static bool supportsSpeakWordText(String text) {
    const wordPattern = r"^[A-Za-z]+(?:[.'’-][A-Za-z]+)*$";
    if (text.length > 100) return false;
    final normalized = text.trim();
    if (normalized.isEmpty) return false;
    final words = normalized.split(RegExp(r'\s+'));
    return words.length <= 5 && words.every(RegExp(wordPattern).hasMatch);
  }

  Future<String?> _fetch(String fileName) async {
    final file = File(p.join(await _localDirectory(), fileName));
    if (await file.exists()) {
      if (await file.length() > 0) {
        AppLogger.log(_logTag, '本地缓存命中：$fileName');
        return file.path;
      }
      // 空文件通常来自中断或磁盘异常，留着只会永久命中一个无法播放的文件。
      await file.delete();
    }
    final uri = _endpointRouter.staticCdnUri('/$_cdnDirectory/$fileName');
    try {
      final result = await _downloader.download(
        uri: uri,
        savePath: file.path,
        allowResume: false,
      );
      AppLogger.log(_logTag, 'CDN 下载完成：$fileName bytes=${result.bytesWritten}');
      return file.path;
    } on ReliableDownloadException catch (error) {
      if (error.kind == ReliableDownloadFailure.httpStatus &&
          error.statusCode == 404) {
        _missingFileNames.add(fileName);
        AppLogger.log(_logTag, 'M4A CDN 不存在：$fileName');
      } else {
        AppLogger.log(_logTag, 'CDN 下载失败：$fileName error=$error');
      }
      return null;
    } on FileSystemException catch (error) {
      AppLogger.log(_logTag, '缓存写入失败：$fileName error=$error');
      return null;
    }
  }

  Future<String> _localDirectory() async {
    final base = await _resolveCacheDir();
    final directory = Directory(p.join(base.path, 'word_audio', 'en-US'));
    if (!await directory.exists()) {
      await directory.create(recursive: true);
    }
    return directory.path;
  }
}

/// 生产环境仓库：CDN 与后端请求使用短超时，不在词音缓存缺失时合成本地 TTS。
WordAudioRepository createWordAudioRepository(
  RuntimeEndpointRouter endpointRouter, {
  SpeakWordApiClient? speakWordApi,
}) {
  return WordAudioRepository(
    downloader: DioReliableHttpDownloader(
      dio: Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 3),
          receiveTimeout: const Duration(seconds: 5),
        ),
      ),
      maxRetries: 0,
    ),
    resolveCacheDir: getApplicationCacheDirectory,
    endpointRouter: endpointRouter,
    speakWordApi: speakWordApi,
  );
}
