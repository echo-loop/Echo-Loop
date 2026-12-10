import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/models/premium_feature.dart';
import 'package:echo_loop/features/subscription/services/ai_quota_limit_store.dart';
import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/services/listen_repeat_rating_transcriber.dart';
import 'package:echo_loop/services/listen_repeat_transcription_client.dart';

import '../helpers/cloud_recognition_fakes.dart';

void main() {
  ListenRepeatRatingTranscriber transcriberWith({
    required FakeListenRepeatTranscriptionClient client,
    String? accessToken = 'token-1',
    List<String>? reconciled,
    String? userId,
    bool isPremium = false,
    AiQuotaLimitStore? quotaLimitStore,
  }) {
    return ListenRepeatRatingTranscriber(
      client,
      () => accessToken,
      () => reconciled?.add('listenRepeat'),
      readUserId: () => userId,
      isPremium: () => isPremium,
      readQuotaLimitStore: () => quotaLimitStore,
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

  test('402 时对账权益并原样抛出 quotaExceeded', () async {
    final client = FakeListenRepeatTranscriptionClient(
      failure: ListenRepeatTranscriptionFailure.quotaExceeded,
    );
    final reconciled = <String>[];

    await expectLater(
      transcriberWith(
        client: client,
        reconciled: reconciled,
      ).transcribe('a.caf'),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (e) => e.failure,
          'failure',
          ListenRepeatTranscriptionFailure.quotaExceeded,
        ),
      ),
    );
    expect(reconciled, ['listenRepeat']);
  });

  test('后端额度拒绝只阻断当前进程，重启后重新请求', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final store = AiQuotaLimitStore(prefs);
    final rejection = AiQuotaRejection(
      resetAt: DateTime.now().toUtc().add(const Duration(days: 20)),
      plan: 'paid',
    );
    final rejectedClient = FakeListenRepeatTranscriptionClient(
      failure: ListenRepeatTranscriptionFailure.quotaExceeded,
      quotaRejection: rejection,
    );
    final transcriber = transcriberWith(
      client: rejectedClient,
      userId: 'user-1',
      isPremium: true,
      quotaLimitStore: store,
    );

    await expectLater(
      transcriber.transcribe('a.caf'),
      throwsA(isA<ListenRepeatTranscriptionException>()),
    );
    await expectLater(
      transcriber.transcribe('b.caf'),
      throwsA(isA<ListenRepeatTranscriptionException>()),
    );
    expect(rejectedClient.calls, 1);

    final afterRestart = AiQuotaLimitStore(prefs);
    final acceptedClient = FakeListenRepeatTranscriptionClient(
      transcript: 'hello',
    );
    final afterRestartTranscriber = transcriberWith(
      client: acceptedClient,
      userId: 'user-1',
      isPremium: true,
      quotaLimitStore: afterRestart,
    );

    expect(await afterRestartTranscriber.transcribe('c.caf'), 'hello');
    expect(acceptedClient.calls, 1);
  });

  test('额度重置前本地拦截自动识别请求', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AiQuotaLimitStore(await SharedPreferences.getInstance());
    await store.recordRejection(
      'user-1',
      PremiumFeature.aiListenRepeat,
      AiQuotaRejection(
        resetAt: DateTime.now().toUtc().add(const Duration(days: 20)),
      ),
    );
    final client = FakeListenRepeatTranscriptionClient(transcript: 'hello');
    final transcriber = transcriberWith(
      client: client,
      userId: 'user-1',
      quotaLimitStore: store,
    );

    await expectLater(
      transcriber.transcribe('a.caf'),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (error) => error.quotaRejection?.resetAt,
          'resetAt',
          isNotNull,
        ),
      ),
    );
    expect(client.calls, 0);
  });

  test('会员权益生效后清除本地额度拦截', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AiQuotaLimitStore(await SharedPreferences.getInstance());
    await store.recordRejection(
      'user-1',
      PremiumFeature.aiListenRepeat,
      AiQuotaRejection(
        resetAt: DateTime.now().toUtc().add(const Duration(days: 20)),
      ),
    );
    final client = FakeListenRepeatTranscriptionClient(transcript: 'hello');
    final transcriber = transcriberWith(
      client: client,
      userId: 'user-1',
      isPremium: true,
      quotaLimitStore: store,
    );

    expect(await transcriber.transcribe('a.caf'), 'hello');
    expect(client.calls, 1);
    expect(
      store.activeRejection('user-1', PremiumFeature.aiListenRepeat),
      isNull,
    );
  });

  test('会员套餐自身额度用尽后，resetAt 前继续本地拦截识别请求', () async {
    SharedPreferences.setMockInitialValues({});
    final store = AiQuotaLimitStore(await SharedPreferences.getInstance());
    await store.recordRejection(
      'user-1',
      PremiumFeature.aiListenRepeat,
      AiQuotaRejection(
        resetAt: DateTime.now().toUtc().add(const Duration(days: 20)),
        plan: 'premium',
      ),
    );
    final client = FakeListenRepeatTranscriptionClient(transcript: 'hello');
    final transcriber = transcriberWith(
      client: client,
      userId: 'user-1',
      isPremium: true,
      quotaLimitStore: store,
    );

    await expectLater(
      transcriber.transcribe('a.caf'),
      throwsA(
        isA<ListenRepeatTranscriptionException>().having(
          (error) => error.quotaRejection?.isPaidPlan,
          'paid plan quota rejection',
          isTrue,
        ),
      ),
    );
    expect(client.calls, 0);
    expect(
      store.activeRejection('user-1', PremiumFeature.aiListenRepeat),
      isNotNull,
    );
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
