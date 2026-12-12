import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:echo_loop/services/transcription_api_client.dart';

class MockDio extends Mock implements Dio {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });
  group('UploadUrlResponse.fromJson', () {
    test('音频已存在', () {
      final json = {
        'audioExists': true,
        'uploadUrl': null,
        'objectName': null,
        'publicUrl': null,
      };
      final resp = UploadUrlResponse.fromJson(json);
      expect(resp.audioExists, isTrue);
      expect(resp.uploadUrl, isNull);
    });

    test('音频不存在，返回上传 URL', () {
      final json = {
        'audioExists': false,
        'uploadUrl': 'https://r2.example.com/put?token=xxx',
        'objectName': 'user-audio/abc123.mp3',
        'publicUrl': 'https://cdn.example.com/user-audio/abc123.mp3',
      };
      final resp = UploadUrlResponse.fromJson(json);
      expect(resp.audioExists, isFalse);
      expect(resp.uploadUrl, 'https://r2.example.com/put?token=xxx');
      expect(resp.objectName, 'user-audio/abc123.mp3');
      expect(resp.publicUrl, 'https://cdn.example.com/user-audio/abc123.mp3');
    });
  });

  group('SubmitTranscriptionResponse.fromJson', () {
    test('缓存命中', () {
      final json = {
        'cached': true,
        'jobId': null,
        'transcript': {
          'sentences': [
            {'text': 'Hello', 'startTime': 0, 'endTime': 1000},
          ],
          'fullText': 'Hello',
        },
      };
      final resp = SubmitTranscriptionResponse.fromJson(json);
      expect(resp.cached, isTrue);
      expect(resp.transcript, isNotNull);
      expect(resp.transcript!.sentences, hasLength(1));
      expect(resp.transcript!.sentences.first.text, 'Hello');
    });

    test('缓存未命中', () {
      final json = {'cached': false, 'jobId': 'job-123', 'transcript': null};
      final resp = SubmitTranscriptionResponse.fromJson(json);
      expect(resp.cached, isFalse);
      expect(resp.jobId, 'job-123');
      expect(resp.transcript, isNull);
    });
  });

  group('JobStatusResponse', () {
    test('各状态正确解析', () {
      expect(
        JobStatusResponse.fromJson({'status': 'queued'}).isPending,
        isTrue,
      );
      expect(
        JobStatusResponse.fromJson({'status': 'running'}).isPending,
        isTrue,
      );
      expect(
        JobStatusResponse.fromJson({'status': 'succeeded'}).isCompleted,
        isTrue,
      );
      expect(
        JobStatusResponse.fromJson({'status': 'failed', 'errorMessage': 'oops'})
            .isFailed,
        isTrue,
      );
    });

    test('失败时包含错误信息', () {
      final resp = JobStatusResponse.fromJson({
        'status': 'failed',
        'errorMessage': 'Deepgram error',
      });
      expect(resp.errorMessage, 'Deepgram error');
    });
  });

  group('TranscriptResult.fromJson', () {
    test('正确解析句子列表（后端单位为秒）', () {
      final json = {
        'sentences': [
          {'text': 'Hello world.', 'startTime': 0, 'endTime': 2.0},
          {'text': 'How are you?', 'startTime': 2.5, 'endTime': 4.0},
        ],
        'fullText': 'Hello world. How are you?',
      };
      final result = TranscriptResult.fromJson(json);
      expect(result.sentences, hasLength(2));
      expect(result.fullText, 'Hello world. How are you?');
      expect(result.sentences[0].startTime, Duration.zero);
      expect(result.sentences[0].endTime, const Duration(seconds: 2));
      expect(result.sentences[1].startTime, const Duration(milliseconds: 2500));
      expect(result.sentences[1].endTime, const Duration(seconds: 4));
    });

    test('空句子列表', () {
      final json = {'sentences': <Map<String, dynamic>>[], 'fullText': ''};
      final result = TranscriptResult.fromJson(json);
      expect(result.sentences, isEmpty);
    });

    test('缺少 fullText 字段默认空字符串', () {
      final json = {'sentences': <Map<String, dynamic>>[]};
      final result = TranscriptResult.fromJson(json);
      expect(result.fullText, '');
    });
  });

  group('TranscriptionApiClient', () {
    test('构造函数创建正确的 Dio 实例', () {
      final client = TranscriptionApiClient(baseUrl: 'https://test.com');
      // 验证不抛异常
      expect(client, isNotNull);
      client.dispose();
    });

    test('withDio 构造函数接受自定义 Dio', () {
      final dio = Dio(BaseOptions(baseUrl: 'https://mock.com'));
      final client = TranscriptionApiClient.withDio(dio);
      expect(client, isNotNull);
      client.dispose();
    });

    test('getUploadUrl 使用 v2 API 并携带 Bearer token', () async {
      final dio = MockDio();
      final client = TranscriptionApiClient.withDio(dio);
      when(
        () => dio.post<Map<String, dynamic>>(
          '/api/v2/user-audio/upload-url',
          data: {'sha256': 'sha', 'mimeType': 'audio/mpeg', 'fileSize': 123},
          options: any(
            named: 'options',
            that: isA<Options>().having(
              (o) => o.headers?['Authorization'],
              'Authorization',
              'Bearer access-token',
            ),
          ),
        ),
      ).thenAnswer(
        (_) async => Response(
          data: {'audioExists': true},
          requestOptions: RequestOptions(),
        ),
      );

      final response = await client.getUploadUrl(
        sha256: 'sha',
        mimeType: 'audio/mpeg',
        fileSize: 123,
        accessToken: 'access-token',
      );

      expect(response.audioExists, isTrue);
    });

    test('submitTranscription 使用 v2 API 并携带 Bearer token（默认不合并）', () async {
      final dio = MockDio();
      final client = TranscriptionApiClient.withDio(dio);
      when(
        () => dio.post<Map<String, dynamic>>(
          '/api/v2/user-audio/submit-transcription',
          data: {'sha256': 'sha', 'language': 'en', 'mergeSentences': false},
          options: any(
            named: 'options',
            that: isA<Options>().having(
              (o) => o.headers?['Authorization'],
              'Authorization',
              'Bearer access-token',
            ),
          ),
        ),
      ).thenAnswer(
        (_) async => Response(
          data: {'cached': false, 'jobId': 'job-1'},
          requestOptions: RequestOptions(),
        ),
      );

      final response = await client.submitTranscription(
        sha256: 'sha',
        language: 'en',
        accessToken: 'access-token',
      );

      expect(response.jobId, 'job-1');
    });

    test('submitTranscription 携带预扣时长和合并选项', () async {
      final dio = MockDio();
      final client = TranscriptionApiClient.withDio(dio);
      when(
        () => dio.post<Map<String, dynamic>>(
          '/api/v2/user-audio/submit-transcription',
          data: {
            'sha256': 'sha',
            'language': 'en',
            'mergeSentences': false,
            'durationSeconds': 125,
          },
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          data: {'cached': false, 'jobId': 'job-2'},
          requestOptions: RequestOptions(),
        ),
      );

      final response = await client.submitTranscription(
        sha256: 'sha',
        language: 'en',
        accessToken: 'access-token',
        mergeSentences: false,
        durationSeconds: 125,
      );

      expect(response.jobId, 'job-2');
    });

    test('getJobStatus 和 getTranscript 使用 v2 API 并携带 Bearer token', () async {
      final dio = MockDio();
      final client = TranscriptionApiClient.withDio(dio);
      final authOptions = isA<Options>().having(
        (o) => o.headers?['Authorization'],
        'Authorization',
        'Bearer access-token',
      );
      when(
        () => dio.get<Map<String, dynamic>>(
          '/api/v2/user-audio/job-status/job-1',
          options: any(named: 'options', that: authOptions),
        ),
      ).thenAnswer(
        (_) async => Response(
          data: {'status': 'succeeded'},
          requestOptions: RequestOptions(),
        ),
      );
      when(
        () => dio.get<Map<String, dynamic>>(
          '/api/v2/user-audio/transcript',
          queryParameters: {
            'sha256': 'sha',
            'language': 'en',
            'mergeSentences': false,
          },
          options: any(named: 'options', that: authOptions),
        ),
      ).thenAnswer(
        (_) async => Response(
          data: {'sentences': [], 'fullText': ''},
          requestOptions: RequestOptions(),
        ),
      );

      final status = await client.getJobStatus(
        'job-1',
        accessToken: 'access-token',
      );
      final transcript = await client.getTranscript(
        'sha',
        'en',
        accessToken: 'access-token',
      );

      expect(status.isCompleted, isTrue);
      expect(transcript.sentences, isEmpty);
    });

    test('getTranscript 传递任务 ID 和分句选项', () async {
      final dio = MockDio();
      final client = TranscriptionApiClient.withDio(dio);
      when(
        () => dio.get<Map<String, dynamic>>(
          '/api/v2/user-audio/transcript',
          queryParameters: {
            'sha256': 'sha',
            'language': 'en',
            'jobId': 'job-1',
            'mergeSentences': false,
          },
          options: any(named: 'options'),
        ),
      ).thenAnswer(
        (_) async => Response(
          data: {'sentences': [], 'fullText': ''},
          requestOptions: RequestOptions(),
        ),
      );

      final transcript = await client.getTranscript(
        'sha',
        'en',
        accessToken: 'access-token',
        jobId: 'job-1',
        mergeSentences: false,
      );

      expect(transcript.sentences, isEmpty);
    });
  });
}
