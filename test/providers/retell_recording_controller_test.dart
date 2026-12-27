import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session;
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';

import 'package:echo_loop/models/speech_practice_models.dart';
import 'package:echo_loop/models/retell_review_evaluation.dart';
import 'package:echo_loop/models/rating_thresholds.dart';
import 'package:echo_loop/features/auth/providers/auth_providers.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/features/subscription/providers/subscription_controller.dart';
import 'package:echo_loop/features/subscription/providers/subscription_identity.dart';
import 'package:echo_loop/providers/learning_settings_provider.dart';
import 'package:echo_loop/providers/retell_recording_controller_provider.dart';
import 'package:echo_loop/services/sentence_ai_api_client.dart';
import 'package:echo_loop/services/listen_repeat_rating_transcriber.dart';
import 'package:echo_loop/services/listen_repeat_transcription_client.dart';
import 'package:echo_loop/services/realtime_asr_client.dart';
import 'package:echo_loop/services/retell_review_audio_preparer.dart';
import 'package:echo_loop/providers/retell_review_evaluation_provider.dart'
    show retellReviewAudioPreparerProvider;
import 'package:echo_loop/services/speech_practice_platform.dart';

import '../helpers/cloud_recognition_fakes.dart';
import '../helpers/mock_providers.dart';

class _FakeSpeechPracticeBackend implements SpeechPracticeBackend {
  final _controller = StreamController<SpeechPracticeEvent>.broadcast();
  final Completer<void> warmupStarted = Completer<void>();
  final Completer<void> warmupGate = Completer<void>();
  bool blockWarmup = false;
  String? activePromptId;
  int counter = 0;
  bool failStopSession = false;
  bool emitFinalTranscript = true;
  int cancelSessionCalls = 0;
  int shutdownCalls = 0;
  final List<String> deletedRecordings = [];

  @override
  bool get isSupported => true;

  @override
  Stream<SpeechPracticeEvent> get events => _controller.stream;

  @override
  Future<SpeechPracticePermissionState> getPermissionStatus() async {
    return const SpeechPracticePermissionState(
      microphone: SpeechPracticePermissionStatus.granted,
      speech: SpeechPracticePermissionStatus.granted,
    );
  }

  @override
  Future<SpeechPracticePermissionState> requestPermissions() {
    return getPermissionStatus();
  }

  @override
  Future<void> warmup({String locale = 'en-US'}) async {
    if (!warmupStarted.isCompleted) warmupStarted.complete();
    if (blockWarmup) await warmupGate.future;
  }

  @override
  @override
  Future<void> shutdown() async {
    shutdownCalls += 1;
  }

  @override
  Future<String> startSession({
    required String promptId,
    String locale = 'en-US',
    bool streamAudio = false,
  }) async {
    activePromptId = promptId;
    counter += 1;
    return '/tmp/$promptId-$counter.caf';
  }

  @override
  Future<String> trimRecording(String filePath, SpeechTrimRange range) async =>
      '测试裁剪';

  @override
  Future<SpeechPracticeStopResult> stopSession() async {
    if (failStopSession) {
      throw StateError('stop failed');
    }
    final promptId = activePromptId ?? 'retell:a1:0';
    if (emitFinalTranscript) {
      scheduleMicrotask(() {
        _controller.add(
          SpeechPracticeEvent(
            type: SpeechPracticeEventType.finalTranscriptReady,
            promptId: promptId,
            transcript: 'retell transcript',
          ),
        );
      });
    }
    return SpeechPracticeStopResult(filePath: '/tmp/$promptId-$counter.caf');
  }

  @override
  Future<void> cancelSession() async {
    cancelSessionCalls += 1;
    activePromptId = null;
  }

  @override
  Future<void> deleteRecording(String filePath) async {
    deletedRecordings.add(filePath);
  }

  void emitPartial(String transcript) {
    _controller.add(
      SpeechPracticeEvent(
        type: SpeechPracticeEventType.partialTranscriptUpdated,
        promptId: activePromptId ?? 'retell:a1:0',
        transcript: transcript,
      ),
    );
  }

  void emitSpeechStarted() {
    _controller.add(
      SpeechPracticeEvent(
        type: SpeechPracticeEventType.speechStarted,
        promptId: activePromptId ?? 'retell:a1:0',
      ),
    );
  }

  void emitSilence(Duration duration) {
    _controller.add(
      SpeechPracticeEvent(
        type: SpeechPracticeEventType.silenceProgress,
        promptId: activePromptId ?? 'retell:a1:0',
        silenceDuration: duration,
      ),
    );
  }

  Future<void> dispose() async {
    await _controller.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> disposeTestResources({
    required RetellRecordingController controller,
    required ProviderContainer container,
    required _FakeSpeechPracticeBackend backend,
  }) async {
    // ProviderContainer.dispose() 不等待 Notifier 的异步 onDispose；先显式
    // 收尾录音会话和事件订阅，避免下一个测试与旧 RecordingService 交叠。
    await controller.fullReset();
    await backend.dispose();
    container.dispose();
  }

  test('非复述活动会话进入后台不会留下等待开口超时标记', () async {
    final backend = _FakeSpeechPracticeBackend();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);

    expect(controller.state.awaitingSpeechTimedOut, isFalse);

    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  test('复述播放器通知进入后台后设置超时标记以阻止自动录音', () async {
    final backend = _FakeSpeechPracticeBackend();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    await controller.handleRetellSessionBackground();

    expect(controller.state.awaitingSpeechTimedOut, isTrue);

    await controller.clearRecording();
  });

  test('人声状态随 VAD 事件切换，迟到的转录不影响', () async {
    final backend = _FakeSpeechPracticeBackend();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    await controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'Hello world',
    );
    bool isVoiceActive() =>
        container.read(retellRecordingControllerProvider).isVoiceActive;
    expect(isVoiceActive(), isFalse);

    backend.emitSpeechStarted();
    await pumpEventQueue();
    expect(isVoiceActive(), isTrue);

    // 词间短停顿不算停止说话。
    backend.emitSilence(const Duration(milliseconds: 256));
    await pumpEventQueue();
    expect(isVoiceActive(), isTrue);

    backend.emitSilence(const Duration(milliseconds: 480));
    await pumpEventQueue();
    expect(isVoiceActive(), isFalse);

    // 转录比声音晚到，不能让按钮误显示为正在说话。
    backend.emitPartial('Hello');
    await pumpEventQueue();
    expect(isVoiceActive(), isFalse);

    backend.emitSilence(Duration.zero);
    await pumpEventQueue();
    expect(isVoiceActive(), isTrue);

    await controller.cancelActiveRecording();
    expect(isVoiceActive(), isFalse);
  });

  test('后台进入时会取消正在录音的回合', () async {
    final backend = _FakeSpeechPracticeBackend();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    await controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'first paragraph',
    );

    await controller.handleRetellSessionBackground();

    expect(backend.cancelSessionCalls, 1);
    expect(backend.shutdownCalls, 1);
    expect(controller.state.phase, RetellRecordingPhase.idle);
    expect(controller.state.awaitingSpeechTimedOut, isTrue);
  });

  test('后台进入会取消处理中识别并丢弃迟到结果', () async {
    final backend = _FakeSpeechPracticeBackend()..emitFinalTranscript = false;
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );
    final processingStarted = Completer<void>();
    final subscription = container.listen(retellRecordingControllerProvider, (
      previous,
      next,
    ) {
      if (next.phase == RetellRecordingPhase.processing &&
          !processingStarted.isCompleted) {
        processingStarted.complete();
      }
    });
    addTearDown(subscription.close);

    await controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'first paragraph',
    );
    final stopping = controller.stopAndEvaluate(
      referenceText: 'first paragraph',
    );
    await processingStarted.future;
    final shutdownCallsBeforeBackground = backend.shutdownCalls;

    await controller.handleRetellSessionBackground();
    await stopping;

    expect(controller.state.phase, RetellRecordingPhase.idle);
    expect(controller.state.awaitingSpeechTimedOut, isTrue);
    expect(controller.state.currentAttempt, isNull);
    expect(backend.shutdownCalls, greaterThan(shutdownCallsBeforeBackground));
    expect(backend.deletedRecordings, ['/tmp/retell:a1:0-1.caf']);
  });

  test('后台取消尚未完成时的新录音等待旧启动收尾后再开始', () async {
    final backend = _FakeSpeechPracticeBackend()..blockWarmup = true;
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    final oldStart = controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'first paragraph',
    );
    await backend.warmupStarted.future;

    final backgroundCancellation = controller.handleRetellSessionBackground();
    final newStart = controller.startRecording(
      promptId: 'retell:a1:1',
      referenceText: 'second paragraph',
    );
    backend.warmupGate.complete();
    await Future.wait([oldStart, backgroundCancellation, newStart]);

    expect(backend.activePromptId, 'retell:a1:1');
    expect(controller.state.promptId, 'retell:a1:1');
    expect(controller.state.phase, RetellRecordingPhase.recording);
    expect(controller.state.awaitingSpeechTimedOut, isFalse);
  });

  test('RetellRecordingController 在停止录音后触发有效录音时长回调', () async {
    final backend = _FakeSpeechPracticeBackend();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );
    Duration? recordedDuration;
    controller.setRecordingCompletionHandler((duration) {
      recordedDuration = duration;
    });

    await controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'ask your professor today for authorization again',
    );

    backend.emitSpeechStarted();
    backend.emitPartial('ask your professor today');
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    backend.emitSilence(const Duration(milliseconds: 100));

    await controller.stopAndEvaluate(
      referenceText: 'ask your professor today for authorization again',
    );

    expect(recordedDuration, isNotNull);
    expect(
      recordedDuration,
      greaterThanOrEqualTo(const Duration(milliseconds: 900)),
    );
  });

  test('启动中清理会取消旧段录音，后续段落可以独立启动', () async {
    final backend = _FakeSpeechPracticeBackend()..blockWarmup = true;
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    final oldStart = controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'first paragraph',
    );
    await backend.warmupStarted.future;

    final clearing = controller.clearRecording();
    backend.warmupGate.complete();
    await clearing;
    await oldStart;

    expect(controller.state.phase, RetellRecordingPhase.idle);
    expect(backend.activePromptId, isNull);

    await controller.startRecording(
      promptId: 'retell:a1:1',
      referenceText: 'second paragraph',
    );

    expect(backend.activePromptId, 'retell:a1:1');
    expect(controller.state.promptId, 'retell:a1:1');
  });

  test('不同 prompt 不会加入旧段尚未完成的启动 future', () async {
    final backend = _FakeSpeechPracticeBackend()..blockWarmup = true;
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    final oldStart = controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'first paragraph',
    );
    await backend.warmupStarted.future;
    final nextStart = controller.startRecording(
      promptId: 'retell:a1:1',
      referenceText: 'second paragraph',
    );
    backend.warmupGate.complete();
    await Future.wait([oldStart, nextStart]);

    expect(backend.activePromptId, 'retell:a1:1');
    expect(controller.state.promptId, 'retell:a1:1');
  });

  test('停止会话失败应显示通用错误而非设备不支持', () async {
    final backend = _FakeSpeechPracticeBackend()..failStopSession = true;
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );

    await controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'first paragraph',
    );
    await controller.stopAndEvaluate(referenceText: 'first paragraph');

    expect(
      controller.state.currentAttempt?.status,
      SpeechPracticeAttemptStatus.error,
    );
    expect(
      controller.state.currentAttempt?.errorMessage,
      contains('stop failed'),
    );
  });

  test('RetellRecordingController 取消录音不触发统计回调', () async {
    final backend = _FakeSpeechPracticeBackend();
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );
    Duration? recordedDuration;
    controller.setRecordingCompletionHandler((duration) {
      recordedDuration = duration;
    });

    await controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'ask your professor today',
    );
    await controller.cancelActiveRecording();

    expect(recordedDuration, isNull);
  });

  test('RetellRecordingController 停止录音失败不触发统计回调', () async {
    final backend = _FakeSpeechPracticeBackend()..failStopSession = true;
    final container = ProviderContainer(
      overrides: dedupeOverrides([
        analyticsOverride(),
        initialLearningSettingsProvider.overrideWithValue(
          const LearningSettings(),
        ),
        speechPracticeBackendProvider.overrideWithValue(backend),
      ]),
    );
    final controller = container.read(
      retellRecordingControllerProvider.notifier,
    );
    addTearDown(
      () => disposeTestResources(
        controller: controller,
        container: container,
        backend: backend,
      ),
    );
    Duration? recordedDuration;
    controller.setRecordingCompletionHandler((duration) {
      recordedDuration = duration;
    });

    await controller.startRecording(
      promptId: 'retell:a1:0',
      referenceText: 'ask your professor today',
    );
    await controller.stopAndEvaluate(referenceText: 'ask your professor today');

    expect(recordedDuration, isNull);
  });

  group('RetellRecordingController 云端评分', () {
    ProviderContainer cloudContainer({
      required _FakeSpeechPracticeBackend backend,
      required SentenceAiApiClient client,
      ListenRepeatTranscriptionClient? transcriptionClient,
      RealtimeAsrRepository? realtimeAsrRepository,
      bool pro = false,
      Session? session,
      void Function(String context)? onQuotaDivergence,
    }) {
      final container = ProviderContainer(
        overrides: dedupeOverrides([
          analyticsOverride(),
          initialLearningSettingsProvider.overrideWithValue(
            const LearningSettings(),
          ),
          speechPracticeBackendProvider.overrideWithValue(backend),
          speechPracticeBackendProvider.overrideWithValue(backend),
          sentenceAiApiClientProvider.overrideWithValue(client),
          if (transcriptionClient != null)
            listenRepeatTranscriptionClientProvider.overrideWithValue(
              transcriptionClient,
            ),
          if (realtimeAsrRepository != null)
            realtimeAsrRepositoryProvider.overrideWithValue(
              realtimeAsrRepository,
            ),
          retellReviewAudioPreparerProvider.overrideWithValue(
            _TestReviewAudioPreparer(),
          ),
          supabaseSessionProvider.overrideWithValue(
            AsyncData<Session?>(session),
          ),
          subscriptionIdentityProvider.overrideWithValue(
            SubscriptionIdentity.anonymous,
          ),
          subscriptionEntitlementOverride(pro: pro),
          entitlementQuotaDivergenceHandlerProvider.overrideWithValue(
            onQuotaDivergence ?? (_) {},
          ),
        ]),
      );
      return container;
    }

    Future<RetellRecordingState> recordAndStop(
      RetellRecordingController controller,
      ProviderContainer container,
      _FakeSpeechPracticeBackend backend,
    ) async {
      await controller.startRecording(
        promptId: 'retell:cloud:0',
        referenceText: 'Hello world',
      );
      backend.emitSpeechStarted();
      await controller.stopAndEvaluate(referenceText: 'Hello world');
      return container.read(retellRecordingControllerProvider);
    }

    test('云端转录成功后按转录文本评分，并释放原生识别资源', () async {
      final backend = _FakeSpeechPracticeBackend();
      final client = _FakeReviewBasicApiClient(
        result: const RetellReviewBasicResult(
          transcript: 'Hello world',
          rating: RetellReviewBasicRating.perfect,
        ),
      );
      final transcriptionClient = FakeListenRepeatTranscriptionClient(
        transcript: 'unexpected second transcript',
      );
      final container = cloudContainer(
        backend: backend,
        client: client,
        transcriptionClient: transcriptionClient,
        session: FakeSession(),
      );
      final controller = container.read(
        retellRecordingControllerProvider.notifier,
      );
      addTearDown(
        () => disposeTestResources(
          controller: controller,
          container: container,
          backend: backend,
        ),
      );

      final state = await recordAndStop(controller, container, backend);

      expect(client.calls, 1);
      expect(client.lastAccessToken, 'test-access-token');
      expect(client.lastOriginalText, 'Hello world');
      expect(state.phase, RetellRecordingPhase.idle);
      expect(state.currentAttempt?.status, SpeechPracticeAttemptStatus.passed);
      expect(state.currentAttempt?.score, RatingThresholds.retell.perfect);
      expect(state.currentAttempt?.hasRecording, isTrue);
      expect(
        await container
            .read(listenRepeatRatingTranscriberProvider)
            .transcribe(
              state.currentAttempt!.filePath!,
              originalText: 'Hello world',
            ),
        'Hello world',
      );
      expect(
        container
            .read(listenRepeatRatingTranscriberProvider)
            .cachedBasicRating(state.currentAttempt!.filePath!),
        RetellReviewBasicRating.perfect,
      );
      expect(transcriptionClient.calls, 0);
    });

    test('实时转录完成后调用文本基础评分 API 并使用后端评级', () async {
      final backend = _FakeSpeechPracticeBackend();
      final client = _FakeReviewBasicApiClient(
        transcriptResult: const RetellReviewBasicResult(
          transcript: 'The shop closes at eight.',
          rating: RetellReviewBasicRating.fair,
        ),
      );
      final realtimeRepository = _FakeRealtimeAsrRepository(
        _FakeRealtimeAsrConnection('The shop closes at eight.'),
      );
      final container = cloudContainer(
        backend: backend,
        client: client,
        realtimeAsrRepository: realtimeRepository,
        pro: true,
        session: FakeSession(),
      );
      final controller = container.read(
        retellRecordingControllerProvider.notifier,
      );
      addTearDown(
        () => disposeTestResources(
          controller: controller,
          container: container,
          backend: backend,
        ),
      );

      final state = await recordAndStop(controller, container, backend);

      expect(realtimeRepository.calls, 1);
      expect(client.calls, 0);
      expect(client.transcriptCalls, 1);
      expect(client.lastTranscript, 'The shop closes at eight.');
      expect(client.lastOriginalText, 'Hello world');
      expect(state.currentAttempt?.score, RatingThresholds.retell.fair);
      expect(
        container
            .read(listenRepeatRatingTranscriberProvider)
            .cachedBasicRating(state.currentAttempt!.filePath!),
        RetellReviewBasicRating.fair,
      );
    });

    test('实时转录为空时不调用文本评分 API', () async {
      final backend = _FakeSpeechPracticeBackend();
      final client = _FakeReviewBasicApiClient();
      final realtimeRepository = _FakeRealtimeAsrRepository(
        _FakeRealtimeAsrConnection('  '),
      );
      final container = cloudContainer(
        backend: backend,
        client: client,
        realtimeAsrRepository: realtimeRepository,
        pro: true,
        session: FakeSession(),
      );
      final controller = container.read(
        retellRecordingControllerProvider.notifier,
      );
      addTearDown(
        () => disposeTestResources(
          controller: controller,
          container: container,
          backend: backend,
        ),
      );

      final state = await recordAndStop(controller, container, backend);

      expect(client.transcriptCalls, 0);
      expect(
        state.currentAttempt?.status,
        SpeechPracticeAttemptStatus.noEnglishDetected,
      );
    });

    test('实时 ASR 额度用尽不取消录音，结束后保留可回放录音 badge', () async {
      final backend = _FakeSpeechPracticeBackend();
      final client = _FakeReviewBasicApiClient();
      final rejection = AiQuotaRejection(
        resetAt: DateTime.utc(2027, 1),
        plan: 'paid',
      );
      final realtimeRepository = _QuotaRealtimeAsrRepository(rejection);
      final container = cloudContainer(
        backend: backend,
        client: client,
        realtimeAsrRepository: realtimeRepository,
        pro: true,
        session: FakeSession(),
      );
      final controller = container.read(
        retellRecordingControllerProvider.notifier,
      );
      addTearDown(
        () => disposeTestResources(
          controller: controller,
          container: container,
          backend: backend,
        ),
      );

      await controller.startRecording(
        promptId: 'retell:cloud:quota',
        referenceText: 'Hello world',
      );
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(retellRecordingControllerProvider).phase,
        RetellRecordingPhase.recording,
      );
      expect(backend.cancelSessionCalls, 0);

      backend.emitSpeechStarted();
      await controller.stopAndEvaluate(referenceText: 'Hello world');
      final attempt = container
          .read(retellRecordingControllerProvider)
          .currentAttempt;

      expect(attempt?.status, SpeechPracticeAttemptStatus.quotaExceeded);
      expect(attempt?.hasRecording, isTrue);
      expect(attempt?.errorMessage, isNull);
      expect(attempt?.quotaRejection, rejection);
      expect(backend.cancelSessionCalls, 0);
      expect(client.calls, 0);
    });

    for (final (description, error) in [
      ('录音期间连接失败', const RealtimeAsrException('request_failed', 'offline')),
      ('一直未就绪', null),
    ]) {
      test('实时识别$description时继续录音，结束后保留可回放录音 badge', () async {
        final backend = _FakeSpeechPracticeBackend();
        final client = _FakeReviewBasicApiClient();
        final container = cloudContainer(
          backend: backend,
          client: client,
          realtimeAsrRepository: _UnavailableRealtimeAsrRepository(
            error: error,
          ),
          pro: true,
          session: FakeSession(),
        );
        final controller = container.read(
          retellRecordingControllerProvider.notifier,
        );
        addTearDown(
          () => disposeTestResources(
            controller: controller,
            container: container,
            backend: backend,
          ),
        );

        await controller.startRecording(
          promptId: 'retell:cloud:offline',
          referenceText: 'Hello world',
        );
        await pumpEventQueue();
        expect(
          container.read(retellRecordingControllerProvider).phase,
          RetellRecordingPhase.recording,
        );

        backend.emitSpeechStarted();
        await controller.stopAndEvaluate(referenceText: 'Hello world');
        final state = container.read(retellRecordingControllerProvider);

        expect(backend.cancelSessionCalls, 0);
        expect(state.phase, RetellRecordingPhase.idle);
        expect(state.currentAttempt?.status, SpeechPracticeAttemptStatus.error);
        expect(state.currentAttempt?.hasRecording, isTrue);
        expect(client.calls, 0);
      });
    }

    test('额度用尽时保留录音、标记 quotaExceeded 并对账权益', () async {
      final backend = _FakeSpeechPracticeBackend();
      final client = _FakeReviewBasicApiClient(failureStatus: 402);
      final reconciled = <String>[];
      final container = cloudContainer(
        backend: backend,
        client: client,
        session: FakeSession(),
        onQuotaDivergence: reconciled.add,
      );
      final controller = container.read(
        retellRecordingControllerProvider.notifier,
      );
      addTearDown(
        () => disposeTestResources(
          controller: controller,
          container: container,
          backend: backend,
        ),
      );

      final state = await recordAndStop(controller, container, backend);

      expect(
        state.currentAttempt?.status,
        SpeechPracticeAttemptStatus.quotaExceeded,
      );
      expect(state.currentAttempt?.hasRecording, isTrue);
      expect(state.currentAttempt?.score, isNull);
      expect(state.currentAttempt?.errorMessage, isNull);
      expect(reconciled, ['retellReview']);
    });

    test('未登录时不上传音频，直接标记 authRequired', () async {
      final backend = _FakeSpeechPracticeBackend();
      final client = _FakeReviewBasicApiClient();
      final container = cloudContainer(backend: backend, client: client);
      final controller = container.read(
        retellRecordingControllerProvider.notifier,
      );
      addTearDown(
        () => disposeTestResources(
          controller: controller,
          container: container,
          backend: backend,
        ),
      );

      final state = await recordAndStop(controller, container, backend);

      expect(client.calls, 0);
      expect(
        state.currentAttempt?.status,
        SpeechPracticeAttemptStatus.authRequired,
      );
      expect(state.currentAttempt?.hasRecording, isTrue);
    });
  });
}

class _FakeReviewBasicApiClient extends SentenceAiApiClient {
  _FakeReviewBasicApiClient({
    this.result,
    this.transcriptResult,
    this.failureStatus,
  }) : super.withDio(Dio());

  final RetellReviewBasicResult? result;
  final RetellReviewBasicResult? transcriptResult;
  final int? failureStatus;
  int calls = 0;
  int transcriptCalls = 0;
  String? lastAccessToken;
  String? lastOriginalText;
  String? lastTranscript;

  @override
  Future<RetellReviewBasicResult> evaluateReviewBasic({
    required File audioFile,
    required String originalText,
    required String accessToken,
  }) async {
    calls += 1;
    lastAccessToken = accessToken;
    lastOriginalText = originalText;
    final status = failureStatus;
    if (status != null) {
      throw DioException(
        requestOptions: RequestOptions(path: '/api/v1/evaluate-review-basic'),
        response: Response(
          requestOptions: RequestOptions(path: '/api/v1/evaluate-review-basic'),
          statusCode: status,
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return result!;
  }

  @override
  Future<RetellReviewBasicResult> evaluateReviewBasicTranscript({
    required String transcript,
    required String originalText,
    required String accessToken,
  }) async {
    transcriptCalls += 1;
    lastTranscript = transcript;
    lastAccessToken = accessToken;
    lastOriginalText = originalText;
    final status = failureStatus;
    if (status != null) {
      throw DioException(
        requestOptions: RequestOptions(
          path: '/api/v1/evaluate-review-basic-transcript',
        ),
        response: Response(
          requestOptions: RequestOptions(
            path: '/api/v1/evaluate-review-basic-transcript',
          ),
          statusCode: status,
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return transcriptResult!;
  }
}

class _FakeRealtimeAsrRepository extends RealtimeAsrRepository {
  _FakeRealtimeAsrRepository(this.connection)
    : super(RealtimeAsrSessionService(Dio()), const IoRealtimeAsrTransport());

  final RealtimeAsrConnection connection;
  int calls = 0;

  @override
  Future<RealtimeAsrConnection> openSession({
    required RealtimeAsrFeature feature,
    required String accessToken,
    String language = 'en',
  }) async {
    calls += 1;
    expect(feature, RealtimeAsrFeature.retellReview);
    expect(accessToken, 'test-access-token');
    return connection;
  }
}

/// 实时识别不可用：[error] 为空时连接一直不就绪，否则连接直接失败。
class _UnavailableRealtimeAsrRepository extends RealtimeAsrRepository {
  _UnavailableRealtimeAsrRepository({this.error})
    : super(RealtimeAsrSessionService(Dio()), const IoRealtimeAsrTransport());

  final RealtimeAsrException? error;

  @override
  Future<RealtimeAsrConnection> openSession({
    required RealtimeAsrFeature feature,
    required String accessToken,
    String language = 'en',
  }) {
    expect(feature, RealtimeAsrFeature.retellReview);
    final failure = error;
    return failure == null
        ? Completer<RealtimeAsrConnection>().future
        : Future<RealtimeAsrConnection>.error(failure);
  }
}

class _QuotaRealtimeAsrRepository extends RealtimeAsrRepository {
  _QuotaRealtimeAsrRepository(this.rejection)
    : super(RealtimeAsrSessionService(Dio()), const IoRealtimeAsrTransport());

  final AiQuotaRejection rejection;

  @override
  Future<RealtimeAsrConnection> openSession({
    required RealtimeAsrFeature feature,
    required String accessToken,
    String language = 'en',
  }) async {
    expect(feature, RealtimeAsrFeature.retellReview);
    throw RealtimeAsrException(
      'quota_exceeded',
      'quota used up',
      quotaRejection: rejection,
    );
  }
}

class _FakeRealtimeAsrConnection implements RealtimeAsrConnection {
  _FakeRealtimeAsrConnection(this.transcript);

  final String transcript;
  final StreamController<String> _transcripts =
      StreamController<String>.broadcast();

  @override
  Future<void> get ready async {}

  @override
  Stream<String> get transcripts => _transcripts.stream;

  @override
  Future<String> get finalTranscript async => transcript;

  @override
  void addAudio(Uint8List pcmS16le) {}

  @override
  Future<String> finish({
    Duration timeout = const Duration(seconds: 10),
  }) async => transcript;

  @override
  Future<void> cancel() async {
    await _transcripts.close();
  }
}

class _TestReviewAudioPreparer implements RetellReviewAudioPreparer {
  @override
  Future<File> prepare(File source) async {
    final file = File(
      '${Directory.systemTemp.path}/retell-review-test-${DateTime.now().microsecondsSinceEpoch}.m4a',
    );
    await file.writeAsBytes([1]);
    return file;
  }
}
