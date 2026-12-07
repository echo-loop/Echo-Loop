import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:echo_loop/services/listen_repeat_transcription_client.dart';
import 'package:echo_loop/services/retell_review_audio_preparer.dart';

typedef _Responder = ResponseBody Function(RequestOptions options);

/// 记录所有请求并按测试指定的方式响应的 HTTP 适配器。
class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._respond);

  final _Responder _respond;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Map<String, Object?> body) {
  return ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

/// 转码替身：在 [output] 写入指定大小的内容，模拟 FFmpeg 产物。
class _FakePreparer implements RetellReviewAudioPreparer {
  _FakePreparer(this.output, {this.bytes = 16, this.fail = false});

  final File output;
  final int bytes;
  final bool fail;

  @override
  Future<File> prepare(File source) async {
    if (fail) throw const RetellReviewAudioPreparationException();
    await output.writeAsBytes(List<int>.filled(bytes, 1));
    return output;
  }
}

void main() {
  late Directory tempDir;
  late File preparedOutput;

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('listen_repeat_client_');
    preparedOutput = File('${tempDir.path}/prepared.m4a');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  ListenRepeatTranscriptionClient clientWith(
    _RecordingAdapter adapter, {
    _FakePreparer? preparer,
    void Function(RequestOptions options)? onRequest,
  }) {
    final dio = Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = adapter;
    if (onRequest != null) {
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            onRequest(options);
            handler.next(options);
          },
        ),
      );
    }
    return ListenRepeatTranscriptionClient(
      dio,
      preparer ?? _FakePreparer(preparedOutput),
    );
  }

  test('成功时返回识别文本，并以 Bearer token 上传到跟读识别端点', () async {
    final adapter = _RecordingAdapter(
      (_) => _json(200, {'text': 'hello world'}),
    );
    final client = clientWith(adapter);

    final text = await client.transcribe(
      audioFilePath: '${tempDir.path}/source.caf',
      accessToken: 'token-1',
    );

    expect(text, 'hello world');
    expect(adapter.requests, hasLength(1));
    expect(
      adapter.requests.single.path,
      endsWith('/api/v1/evaluate-listen-repeat'),
    );
    expect(adapter.requests.single.headers['Authorization'], 'Bearer token-1');
  });

  test('上传完成后删除转码产物', () async {
    final client = clientWith(
      _RecordingAdapter((_) => _json(200, {'text': 'hi'})),
    );

    await client.transcribe(
      audioFilePath: '${tempDir.path}/source.caf',
      accessToken: 'token-1',
    );

    expect(preparedOutput.existsSync(), isFalse);
  });

  test('将可选 originalText 一并传给后端', () async {
    FormData? sentForm;
    final client = clientWith(
      _RecordingAdapter((_) => _json(200, {'text': 'hello world'})),
      onRequest: (options) => sentForm = options.data as FormData,
    );

    await client.transcribe(
      audioFilePath: '${tempDir.path}/source.caf',
      accessToken: 'token-1',
      originalText: 'Hello there.',
    );

    expect(
      sentForm!.fields.map((field) => (field.key, field.value)),
      contains(('originalText', 'Hello there.')),
    );
  });

  final statusCases = <int, ListenRepeatTranscriptionFailure>{
    401: ListenRepeatTranscriptionFailure.authRequired,
    402: ListenRepeatTranscriptionFailure.quotaExceeded,
    413: ListenRepeatTranscriptionFailure.audioTooLarge,
    422: ListenRepeatTranscriptionFailure.noSpeech,
    503: ListenRepeatTranscriptionFailure.unavailable,
  };
  for (final entry in statusCases.entries) {
    test('HTTP ${entry.key} 映射为 ${entry.value.name}', () async {
      final client = clientWith(
        _RecordingAdapter((_) => _json(entry.key, {'error': 'x'})),
      );

      await expectLater(
        client.transcribe(
          audioFilePath: '${tempDir.path}/source.caf',
          accessToken: 'token-1',
        ),
        throwsA(
          isA<ListenRepeatTranscriptionException>().having(
            (e) => e.failure,
            'failure',
            entry.value,
          ),
        ),
      );
    });
  }

  test('转码产物超过 2MB 上限时不发请求，并清理产物', () async {
    final adapter = _RecordingAdapter((_) => _json(200, {'text': 'hi'}));
    final client = clientWith(
      adapter,
      preparer: _FakePreparer(preparedOutput, bytes: 2 * 1024 * 1024 + 1),
    );

    await expectLater(
      client.transcribe(
        audioFilePath: '${tempDir.path}/source.caf',
        accessToken: 'token-1',
      ),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (e) => e.failure,
          'failure',
          ListenRepeatTranscriptionFailure.audioTooLarge,
        ),
      ),
    );
    expect(adapter.requests, isEmpty);
    expect(preparedOutput.existsSync(), isFalse);
  });

  test('转码失败映射为 unavailable 且不发请求', () async {
    final adapter = _RecordingAdapter((_) => _json(200, {'text': 'hi'}));
    final client = clientWith(
      adapter,
      preparer: _FakePreparer(preparedOutput, fail: true),
    );

    await expectLater(
      client.transcribe(
        audioFilePath: '${tempDir.path}/source.caf',
        accessToken: 'token-1',
      ),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (e) => e.failure,
          'failure',
          ListenRepeatTranscriptionFailure.unavailable,
        ),
      ),
    );
    expect(adapter.requests, isEmpty);
  });

  test('成功响应缺少 text 字段时视为服务不可用', () async {
    final client = clientWith(
      _RecordingAdapter((_) => _json(200, {'other': 1})),
    );

    await expectLater(
      client.transcribe(
        audioFilePath: '${tempDir.path}/source.caf',
        accessToken: 'token-1',
      ),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (e) => e.failure,
          'failure',
          ListenRepeatTranscriptionFailure.unavailable,
        ),
      ),
    );
  });

  test('成功响应的文本为空白时视为未识别到语音', () async {
    final client = clientWith(
      _RecordingAdapter((_) => _json(200, {'text': '   '})),
    );

    await expectLater(
      client.transcribe(
        audioFilePath: '${tempDir.path}/source.caf',
        accessToken: 'token-1',
      ),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (e) => e.failure,
          'failure',
          ListenRepeatTranscriptionFailure.noSpeech,
        ),
      ),
    );
  });
}
