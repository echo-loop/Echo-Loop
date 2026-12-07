import 'package:dio/dio.dart';
import 'package:echo_loop/services/pronunciation/speak_word_api_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('解析缓存未命中时直接返回的音频字节', () async {
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              data: {'audioBase64': 'AQID', 'locale': 'en-US'},
            ),
          ),
        ),
      );
    final client = SpeakWordApiClient(dio);

    final result = await client.createAudio(text: 'hello', locale: 'en-US');

    expect(result.audioBytes, [1, 2, 3]);
    expect(result.audioUrl, isNull);
  });

  test('解析缓存命中时返回的 HTTPS CDN 地址', () async {
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) => handler.resolve(
            Response(
              requestOptions: options,
              data: {'audioUrl': 'https://cdn.example.test/words/en-US/a.mp3'},
            ),
          ),
        ),
      );
    final client = SpeakWordApiClient(dio);

    final result = await client.createAudio(text: 'hello', locale: 'en-US');

    expect(
      result.audioUrl,
      Uri.parse('https://cdn.example.test/words/en-US/a.mp3'),
    );
    expect(result.audioBytes, isNull);
  });

  test('拒绝空音频、错误 Base64 和非 HTTPS 地址', () async {
    for (final data in [
      {'audioBase64': ''},
      {'audioBase64': 'not base64!'},
      {'audioUrl': 'http://cdn.example.test/a.mp3'},
    ]) {
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) =>
                handler.resolve(Response(requestOptions: options, data: data)),
          ),
        );
      final client = SpeakWordApiClient(dio);

      await expectLater(
        client.createAudio(text: 'hello', locale: 'en-US'),
        throwsFormatException,
      );
    }
  });
}
