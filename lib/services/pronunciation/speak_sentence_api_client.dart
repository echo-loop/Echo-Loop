import 'package:dio/dio.dart';

/// 调用登录态句子发音 API，返回生成音频的公共 CDN 地址。
class SpeakSentenceApiClient {
  SpeakSentenceApiClient(this._dio);

  final Dio _dio;

  Future<Uri> createAudio({
    required String text,
    required String locale,
  }) async {
    final response = await _dio.post<Object?>(
      '/api/v1/speak-sentence',
      data: {'text': text, 'locale': locale},
    );
    final body = response.data;
    if (body is! Map<String, dynamic> || body['audioUrl'] is! String) {
      throw const FormatException('句子发音 API 响应格式无效');
    }
    final uri = Uri.tryParse(body['audioUrl'] as String);
    if (uri == null || uri.scheme != 'https' || !uri.hasAuthority) {
      throw const FormatException('句子发音 API 返回了无效音频地址');
    }
    return uri;
  }
}
