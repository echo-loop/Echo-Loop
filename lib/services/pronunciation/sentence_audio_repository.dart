import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:path/path.dart' as p;

import '../app_logger.dart';
import '../reliable_http_downloader.dart';
import '../runtime_endpoint_router.dart';
import '../tts/tts_engine.dart';
import '../../utils/file_size.dart';
import 'sentence_audio_identity.dart';
import 'speak_sentence_api_client.dart';

typedef SentenceAudioSynthesizer = Future<TtsSynthesisResult?> Function(
  String text, {
  required String outputDir,
  required String baseName,
  required TtsSpeechConfig config,
});

/// 统一句子音频的本地缓存、CDN、Edge 和后端 API 获取顺序。
class SentenceAudioRepository {
  SentenceAudioRepository({
    required this._downloader,
    required this._resolveCacheDir,
    required this._endpointRouter,
    required this._apiClient,
    required this._synthesizeEdge,
  });

  final ReliableHttpDownloader _downloader;
  final Future<Directory> Function() _resolveCacheDir;
  final RuntimeEndpointRouter _endpointRouter;
  final SpeakSentenceApiClient _apiClient;
  final SentenceAudioSynthesizer _synthesizeEdge;
  final Map<String, Future<String?>> _inFlight = {};
  final Map<String, Future<String?>> _cdnInFlight = {};
  final Set<String> _missingCdnFiles = {};

  /// 清理句子音频的本地文件，并允许下一次播放重新查询 CDN。
  Future<int> clearLocalCache() async {
    final cacheRoot = Directory(
      p.join((await _resolveCacheDir()).path, 'sentence_audio'),
    );
    var freedBytes = 0;
    if (await cacheRoot.exists()) {
      freedBytes = await calculateDirectorySize(cacheRoot);
      await cacheRoot.delete(recursive: true);
    }
    _missingCdnFiles.clear();
    AppLogger.log('SentenceAudio', '本地缓存已清理：bytes=$freedBytes');
    return freedBytes;
  }

  Future<String?> resolve({
    required String text,
    required String locale,
    required bool isPremium,
    required TtsSpeechConfig edgeConfig,
  }) async {
    // 后端先按原文长度校验，再 NFC 规范化并 trim。
    if (text.length > 500) return null;
    final normalizedText = normalizeSpeakSentenceText(text);
    if (normalizedText.isEmpty) return null;
    final filename = speakSentenceFileName(normalizedText);
    final inFlightKey = '$locale|$filename';
    final running = _inFlight[inFlightKey];
    if (running != null) return running;
    final future = _resolve(
      normalizedText,
      locale: locale,
      filename: filename,
      isPremium: isPremium,
      edgeConfig: edgeConfig,
    );
    _inFlight[inFlightKey] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(inFlightKey);
    }
  }

  Future<String?> _resolve(
    String text, {
    required String locale,
    required String filename,
    required bool isPremium,
    required TtsSpeechConfig edgeConfig,
  }) async {
    final cachedPath = await _loadLocalOrCdn(
      locale: locale,
      filename: filename,
    );
    if (cachedPath != null) return cachedPath;

    final file = File(p.join(await _cacheDirectory(locale), filename));
    if (!isPremium) {
      try {
        final result = await _synthesizeEdge(
          text,
          outputDir: file.parent.path,
          baseName: p.basenameWithoutExtension(filename),
          config: edgeConfig,
        );
        if (result != null) {
          final generated = File(result.filePath);
          if (await generated.exists() && await generated.length() > 0) {
            if (generated.path != file.path) await generated.rename(file.path);
            AppLogger.log('SentenceAudio', 'Edge 音频已缓存：$filename');
            return file.path;
          }
        }
      } on Object catch (error, stackTrace) {
        AppLogger.log('SentenceAudio', 'Edge 不可用，回退 API：$error\n$stackTrace');
      }
    }
    return _createWithApi(text, locale, filename, file);
  }

  Future<String?> _loadLocalOrCdn({
    required String locale,
    required String filename,
  }) async {
    final key = '$locale|$filename';
    final running = _cdnInFlight[key];
    if (running != null) return running;
    final future = _loadLocalOrCdnOnce(
      locale: locale,
      filename: filename,
      key: key,
    );
    _cdnInFlight[key] = future;
    try {
      return await future;
    } finally {
      _cdnInFlight.remove(key);
    }
  }

  Future<String?> _loadLocalOrCdnOnce({
    required String locale,
    required String filename,
    required String key,
  }) async {
    final file = File(p.join(await _cacheDirectory(locale), filename));
    if (await file.exists()) {
      if (await file.length() > 0) {
        AppLogger.log('SentenceAudio', '本地缓存命中：$filename');
        return file.path;
      }
      await file.delete();
    }

    if (!_missingCdnFiles.contains(key)) {
      try {
        await _downloader.download(
          uri: _endpointRouter.staticCdnUri('/sentences/$locale/$filename'),
          savePath: file.path,
          allowResume: false,
        );
        AppLogger.log('SentenceAudio', 'CDN 下载完成：$filename');
        return file.path;
      } on ReliableDownloadException catch (error) {
        if (error.kind == ReliableDownloadFailure.httpStatus &&
            error.statusCode == 404) {
          _missingCdnFiles.add(key);
        } else {
          AppLogger.log('SentenceAudio', 'CDN 下载失败：$error');
        }
      } on FileSystemException catch (error) {
        AppLogger.log('SentenceAudio', 'CDN 缓存写入失败：$error');
      }
    }
    return null;
  }

  Future<String?> _createWithApi(
    String text,
    String locale,
    String filename,
    File file,
  ) async {
    try {
      AppLogger.log('SentenceAudio', '调用 speak-sentence API：locale=$locale');
      final audio = await _apiClient.createAudio(text: text, locale: locale);
      final bytes = audio.audioBytes;
      if (bytes != null) {
        final tempDir = await file.parent.createTemp('.sentence-');
        try {
          final tempFile = File(p.join(tempDir.path, filename));
          await tempFile.writeAsBytes(bytes, flush: true);
          await tempFile.rename(file.path);
        } finally {
          await tempDir.delete(recursive: true);
        }
        return file.path;
      }
      final uri = audio.audioUrl;
      if (uri == null) {
        throw const FormatException('句子发音 API 未返回音频内容');
      }
      final expectedUri = _endpointRouter.staticCdnUri(
        '/sentences/$locale/$filename',
      );
      if (!_isExpectedUri(uri, expectedUri)) {
        throw const FormatException('句子发音 API 返回了非预期 CDN 地址');
      }
      await _downloader.download(
        uri: uri,
        savePath: file.path,
        allowResume: false,
      );
      if (await file.length() == 0) {
        await file.delete();
        throw const FormatException('句子发音 API 返回空音频');
      }
      return file.path;
    } on DioException catch (error) {
      AppLogger.log(
        'SentenceAudio',
        'speak-sentence API 请求失败：${error.type.name}',
      );
      return null;
    } on ReliableDownloadException catch (error) {
      AppLogger.log('SentenceAudio', 'API 音频下载失败：$error');
      return null;
    } on FileSystemException catch (error) {
      AppLogger.log('SentenceAudio', '本地缓存写入失败：$error');
      return null;
    } on FormatException catch (error) {
      AppLogger.log('SentenceAudio', 'API 音频响应无效：$error');
      return null;
    }
  }

  Future<String> _cacheDirectory(String locale) async {
    final base = await _resolveCacheDir();
    final directory = Directory(p.join(base.path, 'sentence_audio', locale));
    await directory.create(recursive: true);
    return directory.path;
  }

  bool _isExpectedUri(Uri uri, Uri expected) =>
      uri.scheme == expected.scheme &&
      uri.host == expected.host &&
      uri.port == expected.port &&
      uri.path == expected.path &&
      uri.userInfo.isEmpty &&
      uri.fragment.isEmpty;
}
