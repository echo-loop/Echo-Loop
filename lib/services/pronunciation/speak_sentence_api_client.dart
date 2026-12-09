import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// 句子发音 API 返回的音频数据或公共 CDN 地址。
class SpeakSentenceApiAudio {
  const SpeakSentenceApiAudio.audio(this.audioBytes) : audioUrl = null;

  const SpeakSentenceApiAudio.url(this.audioUrl) : audioBytes = null;

  final Uint8List? audioBytes;
  final Uri? audioUrl;
}

/// 调用登录态下的句子发音 API，解析缓存命中的 URL 或新合成的音频。
class SpeakSentenceApiClient {
  SpeakSentenceApiClient(this._dio);

  final Dio _dio;

  Future<SpeakSentenceApiAudio> createAudio({
    required String text,
    required String locale,
  }) async {
    final response = await _dio.post<Object?>(
      '/api/v1/speak-sentence',
      data: {'text': text, 'locale': locale},
    );
    final body = response.data;
    if (body is! Map<String, dynamic>) {
      throw const FormatException('句子发音 API 响应格式无效');
    }
    final audioBase64 = body['audioBase64'];
    if (audioBase64 is String) {
      try {
        final audioBytes = base64Decode(audioBase64);
        if (audioBytes.isEmpty) {
          throw const FormatException('句子发音 API 返回了空音频');
        }
        return SpeakSentenceApiAudio.audio(audioBytes);
      } on FormatException {
        rethrow;
      } on Object {
        throw const FormatException('句子发音 API 返回了无效音频数据');
      }
    }
    final audioUrl = body['audioUrl'];
    if (audioUrl is! String) {
      throw const FormatException('句子发音 API 未返回音频地址');
    }
    final uri = Uri.tryParse(audioUrl);
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority) {
      throw const FormatException('句子发音 API 返回了无效音频地址');
    }
    return SpeakSentenceApiAudio.url(uri);
  }
}
