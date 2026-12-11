import 'package:flutter_test/flutter_test.dart';

import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/listen_repeat_rating_transcriber.dart';
import 'package:echo_loop/services/listen_repeat_transcription_client.dart';

import '../helpers/cloud_recognition_fakes.dart';

void main() {
  ListenRepeatRatingTranscriber transcriberWith({
    required FakeListenRepeatTranscriptionClient client,
    String? accessToken = 'token-1',
    List<String>? reconciled,
  }) {
    return ListenRepeatRatingTranscriber(
      client,
      () => accessToken,
      () => reconciled?.add('listenRepeat'),
    );
  }

  test('未登录时不发请求，直接抛出 authRequired', () async {
    final client = FakeListenRepeatTranscriptionClient(transcript: 'hi');

    await expectLater(
      transcriberWith(client: client, accessToken: null).transcribe('a.caf'),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (e) => e.failure,
          'failure',
          ListenRepeatTranscriptionFailure.authRequired,
        ),
      ),
    );
    expect(client.calls, 0);
  });

  test('空 token 同样视为未登录', () async {
    final client = FakeListenRepeatTranscriptionClient(transcript: 'hi');

    await expectLater(
      transcriberWith(client: client, accessToken: '').transcribe('a.caf'),
      throwsA(isA<ListenRepeatTranscriptionException>()),
    );
    expect(client.calls, 0);
  });

  test('已登录时返回识别文本', () async {
    final client = FakeListenRepeatTranscriptionClient(transcript: 'hello');

    final text = await transcriberWith(client: client).transcribe('a.caf');

    expect(text, 'hello');
    expect(client.lastAccessToken, 'token-1');
  });

  test('402 时对账权益，重试由后端重新判断', () async {
    final client = FakeListenRepeatTranscriptionClient(
      transcript: 'hello',
      failure: ListenRepeatTranscriptionFailure.quotaExceeded,
    );
    final reconciled = <String>[];

    final transcriber = transcriberWith(client: client, reconciled: reconciled);

    await expectLater(
      transcriber.transcribe('a.caf'),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (e) => e.failure,
          'failure',
          ListenRepeatTranscriptionFailure.quotaExceeded,
        ),
      ),
    );
    expect(reconciled, ['listenRepeat']);
    client.failure = null;
    expect(await transcriber.transcribe('a.caf'), 'hello');
    expect(client.calls, 2);
  });

  test('其它失败不触发权益对账', () async {
    final client = FakeListenRepeatTranscriptionClient(
      failure: ListenRepeatTranscriptionFailure.unavailable,
    );
    final reconciled = <String>[];

    await expectLater(
      transcriberWith(
        client: client,
        reconciled: reconciled,
      ).transcribe('a.caf'),
      throwsA(isA<ListenRepeatTranscriptionException>()),
    );
    expect(reconciled, isEmpty);
  });

  test('失败归类映射为回合评分状态', () {
    expect(
      ListenRepeatTranscriptionFailure.authRequired.attemptStatus,
      SpeechPracticeAttemptStatus.authRequired,
    );
    expect(
      ListenRepeatTranscriptionFailure.quotaExceeded.attemptStatus,
      SpeechPracticeAttemptStatus.quotaExceeded,
    );
    expect(
      ListenRepeatTranscriptionFailure.noSpeech.attemptStatus,
      SpeechPracticeAttemptStatus.noEnglishDetected,
    );
    expect(
      ListenRepeatTranscriptionFailure.audioTooLarge.attemptStatus,
      SpeechPracticeAttemptStatus.error,
    );
    expect(
      ListenRepeatTranscriptionFailure.unavailable.attemptStatus,
      SpeechPracticeAttemptStatus.error,
    );
  });

  group('同一录音的识别请求', () {
    test('进行中的重复调用共用同一个请求和结果', () async {
      final client = FakeListenRepeatTranscriptionClient(transcript: 'hello');
      final transcriber = transcriberWith(client: client);

      final first = transcriber.transcribe('a.caf');
      final second = transcriber.transcribe('a.caf');

      expect(identical(first, second), isTrue);
      expect(await first, 'hello');
      expect(await second, 'hello');
      expect(client.calls, 1);
    });

    test('成功结果被缓存，后续调用不再请求', () async {
      final client = FakeListenRepeatTranscriptionClient(transcript: 'hello');
      final transcriber = transcriberWith(client: client);

      await transcriber.transcribe('a.caf');
      await transcriber.transcribe('a.caf');

      expect(client.calls, 1);
    });

    test('失败后移除缓存，下一次调用重新请求', () async {
      final client = FakeListenRepeatTranscriptionClient(
        failure: ListenRepeatTranscriptionFailure.unavailable,
        transcript: 'hello',
      );
      final transcriber = transcriberWith(client: client);

      await expectLater(
        transcriber.transcribe('a.caf'),
        throwsA(isA<ListenRepeatTranscriptionException>()),
      );
      client.failure = null;

      expect(await transcriber.transcribe('a.caf'), 'hello');
      expect(client.calls, 2);
    });

    test('forget 后同一路径重新请求；不同路径互不影响', () async {
      final client = FakeListenRepeatTranscriptionClient(transcript: 'hello');
      final transcriber = transcriberWith(client: client);

      await transcriber.transcribe('a.caf');
      await transcriber.transcribe('b.caf');
      transcriber.forget('a.caf');
      await transcriber.transcribe('a.caf');
      await transcriber.transcribe('b.caf');

      expect(client.calls, 3);
    });
  });
}
