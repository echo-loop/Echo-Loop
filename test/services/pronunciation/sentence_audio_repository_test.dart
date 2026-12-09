import 'dart:io';

import 'package:dio/dio.dart';
import 'package:echo_loop/config/regional_service_endpoints.dart';
import 'package:echo_loop/services/pronunciation/sentence_audio_identity.dart';
import 'package:echo_loop/services/pronunciation/sentence_audio_repository.dart';
import 'package:echo_loop/services/pronunciation/speak_sentence_api_client.dart';
import 'package:echo_loop/services/reliable_http_downloader.dart';
import 'package:echo_loop/services/runtime_endpoint_router.dart';
import 'package:echo_loop/services/tts/tts_engine.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

const _cdn = 'https://cdn.example.test';

class _Downloader implements ReliableHttpDownloader {
  final requestedUris = <Uri>[];
  bool miss = false;

  @override
  Future<ReliableDownloadResult> download({
    required Uri uri,
    required String savePath,
    Map<String, String> headers = const {},
    int? expectedSize,
    String? identityKey,
    bool allowResume = true,
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    requestedUris.add(uri);
    if (miss) {
      miss = false;
      throw const ReliableDownloadException(
        'missing',
        kind: ReliableDownloadFailure.httpStatus,
        statusCode: 404,
      );
    }
    final file = File(savePath)..createSync(recursive: true);
    file.writeAsBytesSync([1, 2, 3]);
    return ReliableDownloadResult(
      savePath: savePath,
      bytesWritten: 3,
      resumed: false,
    );
  }
}

void main() {
  late Directory tempDir;
  late _Downloader downloader;
  late RuntimeEndpointRouter router;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('sentence_audio_');
    downloader = _Downloader();
    router = RuntimeEndpointRouter(
      endpoints: const RegionalServiceEndpoints(
        globalApiBaseUrl: '',
        chinaApiBaseUrl: '',
        globalStaticCdnBaseUrl: _cdn,
        chinaStaticCdnBaseUrl: '',
      ),
    )..updateFromUserRegion(isChinaUser: false);
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  SentenceAudioRepository createRepository({
    required SentenceAudioSynthesizer synthesizeEdge,
    Map<String, String>? apiResponse,
  }) => SentenceAudioRepository(
    downloader: downloader,
    resolveCacheDir: () async => tempDir,
    endpointRouter: router,
    apiClient: SpeakSentenceApiClient(
      Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) => handler.resolve(
              Response(
                requestOptions: options,
                data:
                    apiResponse ??
                    {
                      'audioUrl':
                          '$_cdn/sentences/en-US/${speakSentenceFileName('Hello there.')}',
                    },
              ),
            ),
          ),
        ),
    ),
    synthesizeEdge: synthesizeEdge,
  );

  const config = TtsSpeechConfig(
    languageTag: 'en-US',
    voiceName: 'en-US-AriaNeural',
  );

  test('CDN 命中下载并缓存，本地缓存再次命中', () async {
    var edgeCalls = 0;
    final repository = createRepository(
      synthesizeEdge:
          (_, {required outputDir, required baseName, required config}) async {
            edgeCalls++;
            return null;
          },
    );

    final first = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: false,
      edgeConfig: config,
    );
    final second = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: true,
      edgeConfig: config,
    );

    expect(
      first,
      p.join(
        tempDir.path,
        'sentence_audio',
        'en-US',
        speakSentenceFileName('Hello there.'),
      ),
    );
    expect(second, first);
    expect(downloader.requestedUris, hasLength(1));
    expect(edgeCalls, 0);
  });

  test('同文本的不同 locale 使用独立本地缓存路径', () async {
    final filename = speakSentenceFileName('Hello there.');
    final usFile = File(
      p.join(tempDir.path, 'sentence_audio', 'en-US', filename),
    )..createSync(recursive: true);
    usFile.writeAsBytesSync([1]);
    final gbFile = File(
      p.join(tempDir.path, 'sentence_audio', 'en-GB', filename),
    )..createSync(recursive: true);
    gbFile.writeAsBytesSync([2]);
    final repository = createRepository(
      synthesizeEdge: (
        _, {
        required outputDir,
        required baseName,
        required config,
      }) async => null,
    );

    final paths = await Future.wait([
      repository.resolve(
        text: 'Hello there.',
        locale: 'en-US',
        isPremium: true,
        edgeConfig: config,
      ),
      repository.resolve(
        text: 'Hello there.',
        locale: 'en-GB',
        isPremium: true,
        edgeConfig: config,
      ),
    ]);

    expect(paths, [usFile.path, gbFile.path]);
  });

  test('清除本地句子音频后重新查询 CDN', () async {
    downloader.miss = true;
    var edgeCalls = 0;
    final repository = createRepository(
      synthesizeEdge:
          (
            text, {
            required outputDir,
            required baseName,
            required config,
          }) async {
            edgeCalls++;
            final file = File(p.join(outputDir, '$baseName.mp3'))
              ..createSync(recursive: true)
              ..writeAsBytesSync([4, 5]);
            return TtsSynthesisResult(filePath: file.path, format: 'mp3');
          },
    );

    final firstPath = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: false,
      edgeConfig: config,
    );
    final freedBytes = await repository.clearLocalCache();
    final secondPath = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: false,
      edgeConfig: config,
    );

    expect(firstPath, isNotNull);
    expect(freedBytes, 2);
    expect(secondPath, isNotNull);
    expect(downloader.requestedUris, hasLength(2));
    expect(edgeCalls, 1);
  });

  test('免费用户 CDN 未命中时 Edge 音频落本地并返回', () async {
    downloader.miss = true;
    final repository = createRepository(
      synthesizeEdge:
          (
            text, {
            required outputDir,
            required baseName,
            required config,
          }) async {
            final file = File(p.join(outputDir, '$baseName.mp3'))
              ..createSync(recursive: true)
              ..writeAsBytesSync([4, 5]);
            return TtsSynthesisResult(filePath: file.path, format: 'mp3');
          },
    );

    final path = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: false,
      edgeConfig: config,
    );

    expect(path, isNotNull);
    expect(File(path!).readAsBytesSync(), [4, 5]);
    expect(downloader.requestedUris, hasLength(1));
  });

  test('付费用户 CDN 未命中时直接请求 API 并缓存音频', () async {
    downloader.miss = true;
    var edgeCalls = 0;
    final repository = createRepository(
      synthesizeEdge:
          (_, {required outputDir, required baseName, required config}) async {
            edgeCalls++;
            return null;
          },
    );

    final path = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: true,
      edgeConfig: config,
    );

    expect(path, isNotNull);
    expect(File(path!).readAsBytesSync(), [1, 2, 3]);
    expect(edgeCalls, 0);
    expect(downloader.requestedUris, hasLength(2));
    expect(downloader.requestedUris[0], downloader.requestedUris[1]);
  });

  test('CDN 持续返回 404 时直接缓存 API 返回的 MP3', () async {
    downloader.miss = true;
    final repository = createRepository(
      apiResponse: {'audioBase64': 'SUQzAQ==', 'locale': 'en-US'},
      synthesizeEdge: (
        _, {
        required outputDir,
        required baseName,
        required config,
      }) async => null,
    );

    Future<String?> resolve() => repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: true,
      edgeConfig: config,
    );

    final path = await resolve();
    expect(path, isNotNull);
    expect(File(path!).readAsBytesSync(), [73, 68, 51, 1]);
    expect(await resolve(), path);
    expect(downloader.requestedUris, hasLength(1));
  });

  test('API 返回无效 Base64 时不缓存音频', () async {
    downloader.miss = true;
    final repository = createRepository(
      apiResponse: {'audioBase64': 'not base64!'},
      synthesizeEdge: (
        _, {
        required outputDir,
        required baseName,
        required config,
      }) async => null,
    );

    final path = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: true,
      edgeConfig: config,
    );

    expect(path, isNull);
    expect(downloader.requestedUris, hasLength(1));
    expect(tempDir.listSync(recursive: true).whereType<File>(), isEmpty);
  });

  test('分解形式文本用规范化文本请求 API 并匹配后端 CDN 地址', () async {
    downloader.miss = true;
    final requestedTexts = <String>[];
    final repository = SentenceAudioRepository(
      downloader: downloader,
      resolveCacheDir: () async => tempDir,
      endpointRouter: router,
      apiClient: SpeakSentenceApiClient(
        Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (options, handler) {
                requestedTexts.add(options.data['text'] as String);
                return handler.resolve(
                  Response(
                    requestOptions: options,
                    data: {
                      'audioUrl':
                          '$_cdn/sentences/en-US/${speakSentenceFileName('Café.')}',
                    },
                  ),
                );
              },
            ),
          ),
      ),
      synthesizeEdge: (
        _, {
        required outputDir,
        required baseName,
        required config,
      }) async => null,
    );

    final path = await repository.resolve(
      text: 'Cafe\u0301.',
      locale: 'en-US',
      isPremium: true,
      edgeConfig: config,
    );

    expect(path, isNotNull);
    expect(requestedTexts, ['Café.']);
    expect(downloader.requestedUris, hasLength(2));
    expect(downloader.requestedUris[0], downloader.requestedUris[1]);
  });

  test('免费用户 Edge 失败时回退 API 并缓存音频', () async {
    downloader.miss = true;
    var edgeCalls = 0;
    final repository = createRepository(
      synthesizeEdge:
          (_, {required outputDir, required baseName, required config}) async {
            edgeCalls++;
            return null;
          },
    );

    final path = await repository.resolve(
      text: 'Hello there.',
      locale: 'en-US',
      isPremium: false,
      edgeConfig: config,
    );

    expect(path, isNotNull);
    expect(File(path!).readAsBytesSync(), [1, 2, 3]);
    expect(edgeCalls, 1);
    expect(downloader.requestedUris, hasLength(2));
  });
}
