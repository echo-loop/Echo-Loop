import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:echo_loop/config/regional_service_endpoints.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/subscription/providers/subscription_controller.dart';
import 'package:echo_loop/features/subscription/state/entitlement_state.dart';
import 'package:echo_loop/providers/pronunciation/pronunciation_providers.dart';
import 'package:echo_loop/providers/short_audio_player_provider.dart';
import 'package:echo_loop/services/pronunciation/local_audio_clip_player.dart';
import 'package:echo_loop/services/pronunciation/sentence_audio_identity.dart';
import 'package:echo_loop/services/pronunciation/sentence_audio_repository.dart';
import 'package:echo_loop/services/pronunciation/speak_sentence_api_client.dart';
import 'package:echo_loop/services/pronunciation/speak_word_api_client.dart';
import 'package:echo_loop/services/pronunciation/word_audio_identity.dart';
import 'package:echo_loop/services/pronunciation/word_audio_repository.dart';
import 'package:echo_loop/services/reliable_http_downloader.dart';
import 'package:echo_loop/services/runtime_endpoint_router.dart';
import 'package:echo_loop/services/tts/tts_engine.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../../helpers/mock_providers.dart';

class _FakeBackend implements AudioClipPlayerBackend {
  @override
  Future<void> setRate(double rate) async {}

  @override
  Future<void> pause() async {}

  @override
  Future<void> resume() async {}

  _FakeBackend({this.failOnOpen = false});

  final bool failOnOpen;
  final openedPaths = <String>[];
  final _completed = StreamController<void>.broadcast();
  final _errors = StreamController<String>.broadcast();
  final _positions = StreamController<Duration>.broadcast();

  @override
  Stream<void> get completed => _completed.stream;

  @override
  Stream<String> get errors => _errors.stream;

  @override
  Stream<Duration> get positions => _positions.stream;

  @override
  Duration get position => Duration.zero;

  @override
  Future<void> open(String filePath, {Duration start = Duration.zero}) async {
    openedPaths.add(filePath);
    if (failOnOpen) {
      _errors.add('decode failed');
    } else {
      _completed.add(null);
    }
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _completed.close();
    await _errors.close();
    await _positions.close();
  }
}

/// 按调用方设定的结果响应 CDN 请求，并记录请求数量。
class _FakeCdnDownloader implements ReliableHttpDownloader {
  Object? failure;
  int? failuresRemaining;
  Completer<void>? gate;
  int requestCount = 0;

  @override
  Future<ReliableDownloadResult> download({
    required Uri uri,
    required String savePath,
    Map<String, String> headers = const <String, String>{},
    int? expectedSize,
    String? identityKey,
    bool allowResume = true,
    CancelToken? cancelToken,
    void Function(int receivedBytes, int? totalBytes)? onProgress,
  }) async {
    requestCount++;
    await gate?.future;
    final error = failure;
    if (error != null &&
        (failuresRemaining == null || failuresRemaining! > 0)) {
      if (failuresRemaining != null) failuresRemaining = failuresRemaining! - 1;
      throw error;
    }
    File(savePath)
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    return ReliableDownloadResult(
      savePath: savePath,
      bytesWritten: 3,
      resumed: false,
    );
  }
}

const _notFound = ReliableDownloadException(
  'not found',
  kind: ReliableDownloadFailure.httpStatus,
  statusCode: 404,
);

class _StubSubscriptionController extends SubscriptionController {
  _StubSubscriptionController({
    required this.initialState,
    required this.stateAfterRefresh,
  });

  final EntitlementState initialState;
  final EntitlementState stateAfterRefresh;
  int refreshCalls = 0;

  @override
  EntitlementState build() => initialState;

  @override
  Future<void> refresh({bool force = false}) async {
    refreshCalls++;
    state = stateAfterRefresh;
  }
}

/// 测试用预热所有者，区分不同页面的预热批次。
const _owner = Object();

void main() {
  late Directory tempDir;
  late _FakeCdnDownloader cdn;
  late _FakeBackend backend;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('playback_controller_');
    cdn = _FakeCdnDownloader();
    backend = _FakeBackend();
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  ProviderContainer container({
    SentenceAudioRepository? sentenceRepository,
    WordAudioRepository? wordRepository,
    bool authenticated = true,
    SubscriptionController? subscriptionController,
  }) {
    final router = RuntimeEndpointRouter(
      endpoints: const RegionalServiceEndpoints(
        globalApiBaseUrl: '',
        chinaApiBaseUrl: '',
        globalStaticCdnBaseUrl: 'https://cdn.example.test',
        chinaStaticCdnBaseUrl: '',
      ),
    )..updateFromUserRegion(isChinaUser: false);
    final repository = WordAudioRepository(
      downloader: cdn,
      resolveCacheDir: () async => tempDir,
      endpointRouter: router,
    );
    final result = ProviderContainer(
      overrides: dedupeOverrides([
        wordAudioRepositoryProvider.overrideWithValue(
          wordRepository ?? repository,
        ),
        isAuthenticatedProvider.overrideWithValue(authenticated),
        if (subscriptionController != null)
          subscriptionControllerProvider.overrideWith(
            () => subscriptionController,
          ),
        if (sentenceRepository != null)
          sentenceAudioRepositoryProvider.overrideWithValue(sentenceRepository),
        shortAudioPlayerProvider.overrideWithValue(
          LocalAudioClipPlayer(backend: backend),
        ),
      ]),
    );
    addTearDown(result.dispose);
    return result;
  }

  String cachedPathFor(String word) =>
      p.join(tempDir.path, 'word_audio', 'en-US', wordAudioFileName(word)!);

  group('speakWithResult', () {
    test('未登录时不读取单词 CDN，也不调用发音 API', () async {
      final playback = container(authenticated: false)
          .read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('hello');

      expect(result, AudioPlaybackResult.failed);
      expect(cdn.requestCount, 0);
      expect(backend.openedPaths, isEmpty);
    });

    test('CDN 有音频时下载缓存并播放，不调用 TTS', () async {
      final playback = container().read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('hello');

      expect(result, AudioPlaybackResult.completed);
      expect(backend.openedPaths, [cachedPathFor('hello')]);
    });

    test('已缓存的单词再次播放不发起 CDN 请求', () async {
      final playback = container().read(textPlaybackProvider.notifier);

      await playback.speakWithResult('hello');
      await playback.speakWithResult('hello');

      expect(cdn.requestCount, 1);
      expect(backend.openedPaths, hasLength(2));
    });

    test('CDN 404 时不回退离线 TTS', () async {
      cdn.failure = _notFound;
      final playback = container().read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('hello');

      expect(result, AudioPlaybackResult.failed);
      expect(backend.openedPaths, isEmpty);
    });

    test('句子文本走在线链路，不回退离线 TTS', () async {
      final playback = container(authenticated: false)
          .read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('hello world');

      expect(cdn.requestCount, 0);
      expect(result, AudioPlaybackResult.failed);
    });

    test('缓存文件播放失败时返回失败，不回退离线 TTS', () async {
      backend = _FakeBackend(failOnOpen: true);
      final playback = container().read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('hello');

      expect(result, AudioPlaybackResult.failed);
      expect(backend.openedPaths, [cachedPathFor('hello')]);
    });

    test('单词音频缺失时不请求离线 TTS', () async {
      cdn.failure = _notFound;
      final playback = container().read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('hello', key: 'hello');

      expect(result, AudioPlaybackResult.failed);
    });

    test('单词音频缺失时不触发模型下载提示', () async {
      cdn.failure = _notFound;
      final playback = container().read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('hello');

      expect(result, AudioPlaybackResult.failed);
    });

    test('CDN 下载期间被新请求抢占时不再播放旧单词', () async {
      cdn.gate = Completer<void>();
      final playback = container().read(textPlaybackProvider.notifier);

      final pending = playback.speakWithResult('hello');
      final preempting = playback.speakWithResult('two words');
      cdn.gate!.complete();

      expect(await pending, AudioPlaybackResult.cancelled);
      expect(await preempting, AudioPlaybackResult.failed);
      expect(backend.openedPaths, isEmpty);
    });
  });

  group('prewarmWord', () {
    test('CDN 命中时只下载到缓存，不预热 TTS', () async {
      final playback = container().read(textPlaybackProvider.notifier);

      await playback.prewarmWord('hello', owner: _owner);

      expect(cdn.requestCount, 1);
    });

    test('CDN 不存在时调用 speak-word 并缓存，但不播放', () async {
      cdn.failure = _notFound;
      cdn.failuresRemaining = 2;
      var apiCalls = 0;
      final router = RuntimeEndpointRouter(
        endpoints: const RegionalServiceEndpoints(
          globalApiBaseUrl: '',
          chinaApiBaseUrl: '',
          globalStaticCdnBaseUrl: 'https://cdn.example.test',
          chinaStaticCdnBaseUrl: '',
        ),
      )..updateFromUserRegion(isChinaUser: false);
      final digest = sha256.convert(utf8.encode('hello'));
      final wordRepository = WordAudioRepository(
        downloader: cdn,
        resolveCacheDir: () async => tempDir,
        endpointRouter: router,
        speakWordApi: SpeakWordApiClient(
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (options, handler) {
                  apiCalls++;
                  handler.resolve(
                    Response(
                      requestOptions: options,
                      data: {
                        'audioUrl':
                            'https://cdn.example.test/words/en-US/$digest.mp3',
                      },
                    ),
                  );
                },
              ),
            ),
        ),
      );
      final playback = container(wordRepository: wordRepository)
          .read(textPlaybackProvider.notifier);

      await playback.prewarmWord('hello', owner: _owner);

      expect(apiCalls, 1);
      expect(cdn.requestCount, 3);
      expect(
        File(p.join(tempDir.path, 'speak_word', 'en-US', '$digest.mp3'))
            .existsSync(),
        isTrue,
      );
      expect(backend.openedPaths, isEmpty);
    });

    test('多词意群不会回退到离线 TTS', () async {
      final playback = container().read(textPlaybackProvider.notifier);

      await playback.prewarmWord('two words', owner: _owner);

      expect(cdn.requestCount, 0);
    });
  });

  group('prewarmTexts', () {
    test('同一页面连续预热多个句子时不会互相取消', () async {
      cdn.failure = _notFound;
      cdn.failuresRemaining = 2;
      var apiCalls = 0;
      final repository = SentenceAudioRepository(
        downloader: cdn,
        resolveCacheDir: () async => tempDir,
        endpointRouter: RuntimeEndpointRouter(
          endpoints: const RegionalServiceEndpoints(
            globalApiBaseUrl: 'https://api.example.test',
            chinaApiBaseUrl: '',
            globalStaticCdnBaseUrl: 'https://cdn.example.test',
            chinaStaticCdnBaseUrl: '',
          ),
        )..updateFromUserRegion(isChinaUser: false),
        apiClient: SpeakSentenceApiClient(
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (options, handler) {
                  apiCalls++;
                  final requestBody = options.data as Map<String, dynamic>;
                  final text = requestBody['text']! as String;
                  final fileName = speakSentenceFileName(text);
                  handler.resolve(
                    Response(
                      requestOptions: options,
                      data: {
                        'audioUrl':
                            'https://cdn.example.test/sentences/en-US/$fileName',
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
      final playback = container(
        sentenceRepository: repository,
        subscriptionController: _StubSubscriptionController(
          initialState: const EntitlementState(
            status: EntitlementStatus.premium,
          ),
          stateAfterRefresh: const EntitlementState(
            status: EntitlementStatus.premium,
          ),
        ),
      ).read(textPlaybackProvider.notifier);

      await Future.wait([
        playback.prewarmText('A sentence that needs audio.', owner: _owner),
        playback.prewarmText(
          'Another sentence that needs audio.',
          owner: _owner,
        ),
      ]);

      expect(apiCalls, 2);
      expect(
        Directory(p.join(tempDir.path, 'sentence_audio', 'en-US'))
            .listSync()
            .whereType<File>(),
        hasLength(2),
      );
      expect(backend.openedPaths, isEmpty);
    });

    test('付费句子 CDN 未命中时调用 API 并缓存，但不播放', () async {
      cdn.failure = _notFound;
      cdn.failuresRemaining = 1;
      var edgeCalls = 0;
      var apiCalls = 0;
      const text = 'The example sentence.';
      final fileName = speakSentenceFileName(text);
      final repository = SentenceAudioRepository(
        downloader: cdn,
        resolveCacheDir: () async => tempDir,
        endpointRouter: RuntimeEndpointRouter(
          endpoints: const RegionalServiceEndpoints(
            globalApiBaseUrl: 'https://api.example.test',
            chinaApiBaseUrl: '',
            globalStaticCdnBaseUrl: 'https://cdn.example.test',
            chinaStaticCdnBaseUrl: '',
          ),
        )..updateFromUserRegion(isChinaUser: false),
        apiClient: SpeakSentenceApiClient(
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (options, handler) {
                  apiCalls++;
                  handler.resolve(
                    Response(
                      requestOptions: options,
                      data: {
                        'audioUrl':
                            'https://cdn.example.test/sentences/en-US/$fileName',
                      },
                    ),
                  );
                },
              ),
            ),
        ),
        synthesizeEdge:
            (
              _, {
              required outputDir,
              required baseName,
              required config,
            }) async {
              edgeCalls++;
              return null;
            },
      );
      final playback = container(
        sentenceRepository: repository,
        subscriptionController: _StubSubscriptionController(
          initialState: const EntitlementState(
            status: EntitlementStatus.premium,
          ),
          stateAfterRefresh: const EntitlementState(
            status: EntitlementStatus.premium,
          ),
        ),
      ).read(textPlaybackProvider.notifier);

      await playback.prewarmTexts([text], owner: _owner);

      expect(cdn.requestCount, 2);
      expect(edgeCalls, 0);
      expect(apiCalls, 1);
      expect(
        File(p.join(tempDir.path, 'sentence_audio', 'en-US', fileName))
            .existsSync(),
        isTrue,
      );
      expect(backend.openedPaths, isEmpty);
    });

    test('免费句子 CDN 未命中时先用 Edge 并缓存，不播放', () async {
      cdn.failure = _notFound;
      cdn.failuresRemaining = 1;
      var edgeCalls = 0;
      var apiCalls = 0;
      const text = 'The example sentence.';
      final repository = SentenceAudioRepository(
        downloader: cdn,
        resolveCacheDir: () async => tempDir,
        endpointRouter: RuntimeEndpointRouter(
          endpoints: const RegionalServiceEndpoints(
            globalApiBaseUrl: 'https://api.example.test',
            chinaApiBaseUrl: '',
            globalStaticCdnBaseUrl: 'https://cdn.example.test',
            chinaStaticCdnBaseUrl: '',
          ),
        )..updateFromUserRegion(isChinaUser: false),
        apiClient: SpeakSentenceApiClient(
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (options, handler) {
                  apiCalls++;
                  handler.reject(DioException(requestOptions: options));
                },
              ),
            ),
        ),
        synthesizeEdge:
            (
              _, {
              required outputDir,
              required baseName,
              required config,
            }) async {
              edgeCalls++;
              final file = File(p.join(outputDir, '$baseName.edge.mp3'))
                ..createSync(recursive: true)
                ..writeAsBytesSync([1, 2, 3]);
              return TtsSynthesisResult(filePath: file.path, format: 'mp3');
            },
      );
      final playback = container(
        sentenceRepository: repository,
        subscriptionController: _StubSubscriptionController(
          initialState: const EntitlementState.free(),
          stateAfterRefresh: const EntitlementState.free(),
        ),
      ).read(textPlaybackProvider.notifier);

      await playback.prewarmTexts([text], owner: _owner);

      expect(edgeCalls, 1);
      expect(apiCalls, 0);
      expect(cdn.requestCount, 1);
      expect(
        Directory(p.join(tempDir.path, 'sentence_audio', 'en-US'))
            .listSync()
            .whereType<File>()
            .single
            .lengthSync(),
        greaterThan(0),
      );
      expect(backend.openedPaths, isEmpty);
    });
  });

  group('sentence entitlement routing', () {
    test('权益未知时等待确认，确认仍未知就不请求 Edge 或 API', () async {
      final subscription = _StubSubscriptionController(
        initialState: const EntitlementState.unknown(),
        stateAfterRefresh: const EntitlementState.unknown(),
      );
      var edgeCalls = 0;
      var apiCalls = 0;
      final repository = SentenceAudioRepository(
        downloader: cdn,
        resolveCacheDir: () async => tempDir,
        endpointRouter: RuntimeEndpointRouter(
          endpoints: const RegionalServiceEndpoints(
            globalApiBaseUrl: 'https://api.example.test',
            chinaApiBaseUrl: '',
            globalStaticCdnBaseUrl: 'https://cdn.example.test',
            chinaStaticCdnBaseUrl: '',
          ),
        )..updateFromUserRegion(isChinaUser: false),
        apiClient: SpeakSentenceApiClient(
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (options, handler) {
                  apiCalls++;
                  handler.resolve(
                    Response(
                      requestOptions: options,
                      data: {'audioUrl': 'https://cdn.example.test/audio.mp3'},
                    ),
                  );
                },
              ),
            ),
        ),
        synthesizeEdge:
            (
              _, {
              required outputDir,
              required baseName,
              required config,
            }) async {
              edgeCalls++;
              return null;
            },
      );
      final playback = container(
        sentenceRepository: repository,
        subscriptionController: subscription,
      ).read(textPlaybackProvider.notifier);

      final result = await playback.speakWithResult('This is a sentence.');

      expect(result, AudioPlaybackResult.failed);
      expect(subscription.refreshCalls, 1);
      expect(cdn.requestCount, 0);
      expect(edgeCalls, 0);
      expect(apiCalls, 0);
    });
  });
}
