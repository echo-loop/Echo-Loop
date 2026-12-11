/// 跟读云端识别客户端，调用 `POST /api/v1/evaluate-listen-repeat`。
///
/// 只把录音转成文本，与原句的匹配由调用方完成。额度与登录态由后端裁决，
/// 这里只把 401 / 402 / 422 等响应映射为 [ListenRepeatTranscriptionFailure]，不做本地预判，
/// 避免本地估计与后端额度不一致时误拦截免费用户。
library;

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:universal_io/io.dart';

import '../config/api_config.dart';
import '../features/auth/providers/auth_providers.dart';
import '../features/subscription/models/ai_quota_rejection.dart';
import '../providers/package_info_provider.dart';
import 'app_logger.dart';
import 'backend_dio.dart';
import 'retell_review_audio_preparer.dart';
import 'runtime_endpoint_router.dart';

/// 单次上传的音频上限，与服务端 `MAX_AUDIO_BYTES`（2MB）一致。
const _maxUploadBytes = 2 * 1024 * 1024;

/// 云端跟读识别失败的归类，决定跟读页给出的状态与引导。
enum ListenRepeatTranscriptionFailure {
  /// 未登录或 token 失效（后端 401）。
  authRequired,

  /// 共享 AI 积分不足（后端 402 或额度类 429）。
  quotaExceeded,

  /// 录音中没有可识别的英语（后端 422）。
  noSpeech,

  /// 音频超过上传上限。
  audioTooLarge,

  /// 转码失败、超时或服务暂不可用。
  unavailable,
}

/// 云端跟读识别失败。
class ListenRepeatTranscriptionException implements Exception {
  const ListenRepeatTranscriptionException(
    this.failure, {
    this.message,
    this.quotaRejection,
  });

  final ListenRepeatTranscriptionFailure failure;
  final String? message;
  final AiQuotaRejection? quotaRejection;

  @override
  String toString() =>
      'ListenRepeatTranscriptionException(${failure.name}, $message)';
}

/// 跟读云端识别客户端。
class ListenRepeatTranscriptionClient {
  /// [_dio] 需已带登录态拦截器；[_audioPreparer] 负责上传前的转码。
  ListenRepeatTranscriptionClient(this._dio, this._audioPreparer);

  final Dio _dio;
  final RetellReviewAudioPreparer _audioPreparer;

  /// 上传录音并返回识别文本。调用方需保证 [accessToken] 有效。
  Future<String> transcribe({
    required String audioFilePath,
    required String accessToken,
    String? originalText,
  }) async {
    final upload = await _prepareUpload(audioFilePath);
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/evaluate-listen-repeat',
        data: FormData.fromMap({
          'file': await MultipartFile.fromFile(
            upload.path,
            filename: 'listen-repeat.m4a',
          ),
          'language': 'en',
          if (originalText != null) 'originalText': originalText,
        }),
        options: Options(headers: {'Authorization': 'Bearer $accessToken'}),
      );
      final text = response.data?['text'];
      if (text is! String) {
        throw const ListenRepeatTranscriptionException(
          ListenRepeatTranscriptionFailure.unavailable,
          message: 'response has no text field',
        );
      }
      // 空白文本等同于没有识别到语音；下游的评估接口会把空转录当作非法输入。
      if (text.trim().isEmpty) {
        throw const ListenRepeatTranscriptionException(
          ListenRepeatTranscriptionFailure.noSpeech,
        );
      }
      return text;
    } on DioException catch (error) {
      throw _mapDioException(error);
    } finally {
      await _deleteQuietly(upload);
    }
  }

  /// 转码为服务端可接受的低码率音频，并确认不超过上传上限。
  Future<File> _prepareUpload(String audioFilePath) async {
    final File prepared;
    try {
      prepared = await _audioPreparer.prepare(File(audioFilePath));
    } on RetellReviewAudioPreparationException {
      throw const ListenRepeatTranscriptionException(
        ListenRepeatTranscriptionFailure.unavailable,
        message: 'audio preparation failed',
      );
    }
    if (await prepared.length() > _maxUploadBytes) {
      await _deleteQuietly(prepared);
      throw const ListenRepeatTranscriptionException(
        ListenRepeatTranscriptionFailure.audioTooLarge,
      );
    }
    return prepared;
  }

  ListenRepeatTranscriptionException _mapDioException(DioException error) {
    final isQuota = AiQuotaRejection.isQuotaResponse(
      error.response?.statusCode,
      error.response?.data,
    );
    final failure = switch (error.response?.statusCode) {
      401 => ListenRepeatTranscriptionFailure.authRequired,
      _ when isQuota => ListenRepeatTranscriptionFailure.quotaExceeded,
      413 => ListenRepeatTranscriptionFailure.audioTooLarge,
      422 => ListenRepeatTranscriptionFailure.noSpeech,
      _ => ListenRepeatTranscriptionFailure.unavailable,
    };
    return ListenRepeatTranscriptionException(
      failure,
      message: error.message,
      quotaRejection: isQuota
          ? AiQuotaRejection.fromResponseData(error.response?.data)
          : null,
    );
  }

  /// 临时转码文件清理失败不影响识别结果，只记日志。
  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (error) {
      AppLogger.log('ListenRepeatCloud', '临时音频清理失败: $error');
    }
  }
}

/// 跟读云端识别客户端 Provider。
final listenRepeatTranscriptionClientProvider =
    Provider<ListenRepeatTranscriptionClient>((ref) {
      final dio = createAuthenticatedBackendDio(
        tokenCoordinator: ref.read(supabaseTokenCoordinatorProvider),
        baseUrl: apiBaseUrl,
        endpointRouter: runtimeEndpointRouter,
        appVersion: readAppVersion(ref),
        connectTimeout: const Duration(seconds: 15),
        receiveTimeout: const Duration(seconds: 30),
        apiLogTag: 'LISTEN-REPEAT-API',
      );
      ref.onDispose(() => dio.close());
      return ListenRepeatTranscriptionClient(
        dio,
        FfmpegRetellReviewAudioPreparer(),
      );
    });
