/// 评分用云端转录，跟读与复述共用。
///
/// 负责登录态检查与 402 额度对账（E7），把失败统一为 [ListenRepeatTranscriptionException]，
/// 调用方只需把失败映射为回合状态。
library;

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/auth/providers/auth_providers.dart'
    show supabaseSessionProvider;
import '../features/subscription/models/ai_quota_rejection.dart';
import '../features/subscription/models/premium_feature.dart';
import '../features/subscription/providers/ai_quota_limit_provider.dart';
import '../features/subscription/providers/subscription_controller.dart'
    show
        entitlementQuotaDivergenceHandlerProvider,
        subscriptionControllerProvider;
import '../features/subscription/providers/subscription_identity.dart';
import '../features/subscription/services/ai_quota_limit_store.dart';
import '../features/subscription/state/entitlement_state.dart';
import '../models/retell_review_evaluation.dart';
import '../models/speech_practice_models.dart';
import 'app_logger.dart';
import 'listen_repeat_transcription_client.dart';

/// 评分用云端转录。
class ListenRepeatRatingTranscriber {
  /// [_readAccessToken] 返回当前登录态的 token；[_reconcileQuotaDivergence] 在 402 时触发权益对账。
  ListenRepeatRatingTranscriber(
    this._client,
    this._readAccessToken,
    this._reconcileQuotaDivergence, {
    this._readUserId,
    this._isPremium,
    this._readQuotaLimitStore,
  });

  final ListenRepeatTranscriptionClient _client;
  final String? Function() _readAccessToken;
  final void Function() _reconcileQuotaDivergence;
  final String? Function()? _readUserId;
  final bool Function()? _isPremium;
  final AiQuotaLimitStore? Function()? _readQuotaLimitStore;

  /// 按录音文件缓存识别请求：同一段录音的评分与 AI 复述评估共用一次请求和结果。
  ///
  /// 进行中的请求直接复用；失败的请求会从缓存移除，下次调用重新请求。
  final Map<String, Future<String>> _transcriptsByFile = {};
  final Map<String, RetellReviewBasicRating> _basicRatingsByFile = {};

  /// 读取当前跟读额度限制，供实时 ASR 启动前避免无效会话申请。
  Future<AiQuotaRejection?> activeQuotaRejection() => _activeQuotaRejection();

  /// 返回录音的识别文本。未登录时不发请求，直接抛出 authRequired。
  Future<String> transcribe(String audioFilePath, {String? originalText}) {
    final cached = _transcriptsByFile[audioFilePath];
    if (cached != null) return cached;
    final request = _requestTranscript(
      audioFilePath,
      originalText: originalText,
    );
    _transcriptsByFile[audioFilePath] = request;
    // 只负责失败时清理缓存；返回的 request 仍由调用方处理错误。
    unawaited(
      request.then<void>(
        (_) {},
        onError: (Object _) {
          if (identical(_transcriptsByFile[audioFilePath], request)) {
            _transcriptsByFile.remove(audioFilePath);
          }
        },
      ),
    );
    return request;
  }

  /// 把其它评估接口已返回的转录写入共享缓存，供同一录音的后续 AI 评估复用。
  void cacheTranscript(
    String audioFilePath,
    String transcript, {
    RetellReviewBasicRating? rating,
  }) {
    _transcriptsByFile[audioFilePath] = Future<String>.value(transcript);
    if (rating == null) {
      _basicRatingsByFile.remove(audioFilePath);
    } else {
      _basicRatingsByFile[audioFilePath] = rating;
    }
  }

  /// 读取基础复述评估返回的评级；普通 ASR 转录没有评级时返回 null。
  RetellReviewBasicRating? cachedBasicRating(String audioFilePath) =>
      _basicRatingsByFile[audioFilePath];

  /// 录音文件被删除或被新录音替换后调用，释放对应的缓存。
  void forget(String audioFilePath) {
    _transcriptsByFile.remove(audioFilePath);
    _basicRatingsByFile.remove(audioFilePath);
  }

  Future<String> _requestTranscript(
    String audioFilePath, {
    String? originalText,
  }) async {
    final accessToken = _readAccessToken();
    if (accessToken == null || accessToken.isEmpty) {
      throw const ListenRepeatTranscriptionException(
        ListenRepeatTranscriptionFailure.authRequired,
      );
    }
    final cachedRejection = await _activeQuotaRejection();
    if (cachedRejection != null) {
      AppLogger.log(
        'AiQuotaLimit',
        '本地额度拦截，不请求后端 feature=${PremiumFeature.aiListenRepeat.name} ${cachedRejection.logFields}',
      );
      throw ListenRepeatTranscriptionException(
        ListenRepeatTranscriptionFailure.quotaExceeded,
        quotaRejection: cachedRejection,
      );
    }
    try {
      return await _client.transcribe(
        audioFilePath: audioFilePath,
        accessToken: accessToken,
        originalText: originalText,
      );
    } on ListenRepeatTranscriptionException catch (error) {
      if (error.failure == ListenRepeatTranscriptionFailure.quotaExceeded) {
        // E7：后端 402 与本地权益分歧时回源对账。
        _reconcileQuotaDivergence();
        final rejection = error.quotaRejection;
        final userId = _readUserId?.call();
        if (rejection != null && userId != null) {
          final store = _readQuotaLimitStore?.call();
          if (store != null) {
            try {
              await store.recordRejection(
                userId,
                PremiumFeature.aiListenRepeat,
                rejection,
              );
            } on Object catch (cacheError) {
              AppLogger.log(
                'ListenRepeatTranscriber',
                '额度重置时间缓存失败: $cacheError',
              );
            }
          }
        }
      }
      rethrow;
    }
  }

  Future<AiQuotaRejection?> _activeQuotaRejection() async {
    final userId = _readUserId?.call();
    if (userId == null) return null;
    final store = _readQuotaLimitStore?.call();
    if (store == null) return null;
    final rejection = store.activeRejection(
      userId,
      PremiumFeature.aiListenRepeat,
    );
    if (_isPremium?.call() == true) {
      if (rejection?.isPaidPlan != true) {
        await store.clearReset(userId, PremiumFeature.aiListenRepeat);
        return null;
      }
    }
    return rejection;
  }
}

/// 评分用云端转录 Provider。
final listenRepeatRatingTranscriberProvider =
    Provider<ListenRepeatRatingTranscriber>((ref) {
      ref.watch(aiQuotaLimitCleanupProvider);
      return ListenRepeatRatingTranscriber(
        ref.watch(listenRepeatTranscriptionClientProvider),
        () => ref.read(supabaseSessionProvider).value?.accessToken,
        () =>
            ref.read(entitlementQuotaDivergenceHandlerProvider)('listenRepeat'),
        readUserId: () => ref.read(subscriptionIdentityProvider).userId,
        isPremium: () =>
            ref.read(subscriptionControllerProvider).status ==
            EntitlementStatus.premium,
        readQuotaLimitStore: () => ref.read(aiQuotaLimitStoreProvider),
      );
    });

/// 云端失败到回合评分状态的映射。额度与登录问题保留录音，由页面引导处理。
extension ListenRepeatTranscriptionFailureStatus
    on ListenRepeatTranscriptionFailure {
  SpeechPracticeAttemptStatus get attemptStatus => switch (this) {
    ListenRepeatTranscriptionFailure.authRequired =>
      SpeechPracticeAttemptStatus.authRequired,
    ListenRepeatTranscriptionFailure.quotaExceeded =>
      SpeechPracticeAttemptStatus.quotaExceeded,
    ListenRepeatTranscriptionFailure.noSpeech =>
      SpeechPracticeAttemptStatus.noEnglishDetected,
    ListenRepeatTranscriptionFailure.audioTooLarge ||
    ListenRepeatTranscriptionFailure.unavailable =>
      SpeechPracticeAttemptStatus.error,
  };
}
