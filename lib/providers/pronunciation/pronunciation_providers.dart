import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';

import '../../features/auth/providers/auth_providers.dart';
import '../../services/app_logger.dart';
import '../../services/backend_dio.dart';
import '../../services/reliable_http_downloader.dart';
import '../../services/pronunciation/local_audio_clip_player.dart';
import '../../services/pronunciation/sentence_audio_identity.dart';
import '../../services/pronunciation/speak_word_api_client.dart';
import '../../services/pronunciation/sentence_audio_repository.dart';
import '../../services/pronunciation/speak_sentence_api_client.dart';
import '../../services/pronunciation/word_audio_identity.dart';
import '../../services/pronunciation/word_audio_repository.dart';
import '../../services/runtime_endpoint_router.dart';
import '../../services/tts/edge_tts_engine.dart';
import '../../services/tts/tts_engine.dart';
import '../short_audio_player_provider.dart';
import '../../features/subscription/providers/subscription_controller.dart';
import '../../features/subscription/state/entitlement_state.dart';

final wordAudioRepositoryProvider = Provider<WordAudioRepository>((ref) {
  final dio = createAuthenticatedBackendDio(
    tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
    endpointRouter: runtimeEndpointRouter,
    apiLogTag: 'SPEAK_WORD',
  );
  ref.onDispose(() => dio.close(force: true));
  return createWordAudioRepository(
    runtimeEndpointRouter,
    speakWordApi: SpeakWordApiClient(dio),
  );
});

final sentenceAudioRepositoryProvider = Provider<SentenceAudioRepository>((
  ref,
) {
  final dio = createAuthenticatedBackendDio(
    tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
    endpointRouter: runtimeEndpointRouter,
    apiLogTag: 'SPEAK_SENTENCE',
  );
  ref.onDispose(() => dio.close(force: true));
  final downloadDio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 3),
      receiveTimeout: const Duration(seconds: 8),
    ),
  );
  ref.onDispose(() => downloadDio.close(force: true));
  return SentenceAudioRepository(
    downloader: DioReliableHttpDownloader(dio: downloadDio),
    resolveCacheDir: getApplicationCacheDirectory,
    endpointRouter: runtimeEndpointRouter,
    apiClient: SpeakSentenceApiClient(dio),
    synthesizeEdge:
        (text, {required outputDir, required baseName, required config}) async {
          final engine = EdgeTtsEngine();
          try {
            await engine.initialize();
            await engine.applyConfig(config);
            return await engine.synthesize(
              text,
              outputDir: outputDir,
              baseName: baseName,
              config: config,
            );
          } finally {
            await engine.dispose();
          }
        },
  );
});

class TextPlaybackState {
  const TextPlaybackState({this.playingKey});
  final String? playingKey;
}

final textPlaybackProvider =
    NotifierProvider<TextPlaybackController, TextPlaybackState>(
      TextPlaybackController.new,
    );

/// 统一文本朗读入口：登录后按词数走本地/CDN 缓存与对应发音 API。
///
/// 所有通用播放入口都经此分流，预热与点击播放走同一套判定，避免页面各自判断。
class TextPlaybackController extends Notifier<TextPlaybackState> {
  int _sessionId = 0;
  LocalAudioClipPlayer? _player;
  bool _disposed = false;
  final Map<Object, Object> _textPrewarmBatches = {};
  final Map<Object, Set<Object>> _singleTextPrewarmOwners = {};

  @override
  TextPlaybackState build() {
    _disposed = false;
    ref.onDispose(() => _disposed = true);
    return const TextPlaybackState();
  }

  /// 朗读 [text] 并返回真实播放终态。会话被新请求或 [stop] 抢占时返回 [AudioPlaybackResult.cancelled]。
  ///
  Future<AudioPlaybackResult> speakWithResult(
    String text, {
    String? key,
  }) async {
    final sessionId = ++_sessionId;
    final playbackKey = key ?? text;
    state = TextPlaybackState(playingKey: playbackKey);
    try {
      final result = await _speak(
        text,
        playbackKey: playbackKey,
        sessionId: sessionId,
      );
      return sessionId == _sessionId ? result : AudioPlaybackResult.cancelled;
    } finally {
      if (sessionId == _sessionId) state = const TextPlaybackState();
    }
  }

  /// 保留普通文本播放的 fire-and-forget 入口，实际逻辑只在 [speakWithResult] 实现。
  Future<void> speak(String text, {String? key}) async {
    await speakWithResult(text, key: key);
  }

  /// 后台预热文本发音，按实际播放链路填充本地缓存，但不开始播放。
  /// [owner] 标识发起预热的页面，取消只影响该页面尚未开始的后续文本。
  Future<void> prewarmWord(String word, {required Object owner}) async {
    await prewarmTexts([word], owner: owner);
  }

  /// 后台预热文本发音：本地 → CDN → speak-word，或本地 → CDN → Edge/API。
  ///
  /// 合成结果只写入本地缓存，不播放。句子按已确认的权益选择 Edge 或 API；
  /// 免费用户 Edge 失败时由句子仓库回退 API，权益未知时不启动合成。
  Future<void> prewarmTexts(
    Iterable<String> texts, {
    required Object owner,
  }) async {
    if (_disposed) {
      AppLogger.log('TextPlayback', '预热跳过：控制器已释放');
      return;
    }
    if (!ref.read(isAuthenticatedProvider)) {
      AppLogger.log('TextPlayback', '预热跳过：用户未登录');
      return;
    }
    _cancelSingleTextPrewarms(owner);
    final batch = Object();
    _textPrewarmBatches[owner] = batch;
    const locale = 'en-US';
    final words = ref.read(wordAudioRepositoryProvider);
    final sentences = ref.read(sentenceAudioRepositoryProvider);
    EntitlementState? sentenceEntitlement;
    AppLogger.log(
      'TextPlayback',
      '预热批次开始：owner=${identityHashCode(owner)} locale=$locale',
    );
    try {
      for (final text in texts) {
        if (_disposed || !identical(_textPrewarmBatches[owner], batch)) {
          AppLogger.log(
            'TextPlayback',
            '预热批次取消：owner=${identityHashCode(owner)}',
          );
          return;
        }
        if (WordAudioRepository.supportsSpeakWordText(text)) {
          AppLogger.log(
            'TextPlayback',
            '预热单词缓存：key=${wordAudioFileName(text) ?? speakWordMp3FileName(text)}',
          );
          await words.resolveWithSpeakWordApi(text, locale: locale);
          continue;
        }

        AppLogger.log(
          'TextPlayback',
          '预热句子缓存：key=sentences/$locale/${speakSentenceFileName(text)}',
        );
        sentenceEntitlement ??= await _confirmedSentenceEntitlement();
        if (sentenceEntitlement == null ||
            _disposed ||
            !identical(_textPrewarmBatches[owner], batch)) {
          AppLogger.log(
            'TextPlayback',
            '句子预热未启动：key=sentences/$locale/${speakSentenceFileName(text)} '
                'entitlementConfirmed=${sentenceEntitlement != null} '
                'disposed=$_disposed '
                'batchCurrent=${identical(_textPrewarmBatches[owner], batch)}',
          );
          return;
        }
        await _resolveSentenceAudio(
          sentences,
          text: text,
          locale: locale,
          entitlement: sentenceEntitlement,
        );
      }
    } finally {
      if (identical(_textPrewarmBatches[owner], batch)) {
        _textPrewarmBatches.remove(owner);
      }
    }
  }

  Future<void> prewarmText(String text, {required Object owner}) async {
    final requestOwner = Object();
    const locale = 'en-US';
    final cacheKey = WordAudioRepository.supportsSpeakWordText(text)
        ? wordAudioFileName(text) ?? speakWordMp3FileName(text)
        : 'sentences/$locale/${speakSentenceFileName(text)}';
    AppLogger.log(
      'TextPlayback',
      '收到单条预热：key=$cacheKey owner=${identityHashCode(owner)}',
    );
    final requests = _singleTextPrewarmOwners.putIfAbsent(
      owner,
      () => <Object>{},
    );
    requests.add(requestOwner);
    try {
      await prewarmTexts([text], owner: requestOwner);
    } finally {
      requests.remove(requestOwner);
      if (requests.isEmpty &&
          identical(_singleTextPrewarmOwners[owner], requests)) {
        _singleTextPrewarmOwners.remove(owner);
      }
    }
  }

  /// 取消指定页面尚未开始的后续文本预热。
  void cancelTextPrewarm({required Object owner}) {
    _textPrewarmBatches.remove(owner);
    _cancelSingleTextPrewarms(owner);
  }

  void _cancelSingleTextPrewarms(Object owner) {
    final requestOwners = _singleTextPrewarmOwners.remove(owner);
    if (requestOwners == null) return;
    for (final requestOwner in requestOwners) {
      _textPrewarmBatches.remove(requestOwner);
    }
  }

  Future<AudioPlaybackResult> _speak(
    String text, {
    required String playbackKey,
    required int sessionId,
  }) async {
    if (!ref.read(isAuthenticatedProvider)) return AudioPlaybackResult.failed;
    const locale = 'en-US';
    if (!WordAudioRepository.supportsSpeakWordText(text)) {
      final entitlement = await _confirmedSentenceEntitlement();
      if (_disposed) return AudioPlaybackResult.cancelled;
      if (entitlement == null) return AudioPlaybackResult.failed;
      final path = await _resolveSentenceAudio(
        ref.read(sentenceAudioRepositoryProvider),
        text: text,
        locale: locale,
        entitlement: entitlement,
      );
      if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
      if (path == null) return AudioPlaybackResult.failed;
      return _playCachedFile(
        path,
        playbackKey: playbackKey,
        sessionId: sessionId,
      );
    }
    final cachedPath = await ref
        .read(wordAudioRepositoryProvider)
        .resolveWithSpeakWordApi(text, locale: locale);
    if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
    if (cachedPath != null) {
      final result = await _playCachedFile(
        cachedPath,
        playbackKey: playbackKey,
        sessionId: sessionId,
      );
      if (result != AudioPlaybackResult.failed) return result;
      AppLogger.log('TextPlayback', '缓存音频播放失败');
    }
    if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
    return AudioPlaybackResult.failed;
  }

  Future<EntitlementState?> _confirmedSentenceEntitlement() async {
    var entitlement = ref.read(subscriptionControllerProvider);
    if (entitlement.status == EntitlementStatus.unknown ||
        entitlement.isStale) {
      await ref.read(subscriptionControllerProvider.notifier).refresh();
      if (_disposed) return null;
      entitlement = ref.read(subscriptionControllerProvider);
    }
    if (entitlement.status == EntitlementStatus.unknown ||
        (entitlement.status == EntitlementStatus.free && entitlement.isStale)) {
      AppLogger.log('TextPlayback', '句子发音跳过：权益未确认，避免误走免费 Edge 路径');
      return null;
    }
    return entitlement;
  }

  Future<String?> _resolveSentenceAudio(
    SentenceAudioRepository repository, {
    required String text,
    required String locale,
    required EntitlementState entitlement,
  }) => repository.resolve(
    text: text,
    locale: locale,
    isPremium: entitlement.isActive,
    edgeConfig: const TtsSpeechConfig(
      languageTag: 'en-US',
      voiceName: defaultEdgeVoice,
    ),
  );

  Future<AudioPlaybackResult> _playCachedFile(
    String path, {
    required String playbackKey,
    required int sessionId,
  }) async {
    if (sessionId != _sessionId) return AudioPlaybackResult.cancelled;
    try {
      return await _audioPlayer.playFile(path, playbackKey: playbackKey);
    } catch (error, stackTrace) {
      AppLogger.log(
        'TextPlayback',
        'cached word audio failed error=$error\n$stackTrace',
      );
      return AudioPlaybackResult.failed;
    }
  }

  LocalAudioClipPlayer get _audioPlayer {
    final existing = _player;
    if (existing != null) return existing;
    final created = ref.read(shortAudioPlayerProvider);
    _player = created;
    return created;
  }

  Future<void> stop() async {
    _sessionId++;
    await _player?.stop();
    if (_disposed) return;
    state = const TextPlaybackState();
  }
}
