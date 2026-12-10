import 'dart:io';

import 'package:dio/dio.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show Session;

import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/services/listen_repeat_transcription_client.dart';
import 'package:echo_loop/services/retell_review_audio_preparer.dart';

/// 云端评分转录替身：返回预设文本或抛出预设失败，并记录调用次数与 token。
class FakeListenRepeatTranscriptionClient
    extends ListenRepeatTranscriptionClient {
  FakeListenRepeatTranscriptionClient({
    this.transcript,
    this.failure,
    this.quotaRejection,
    this.unexpectedError,
  }) : super(Dio(), UnusedAudioPreparer());

  final String? transcript;
  ListenRepeatTranscriptionFailure? failure;
  final AiQuotaRejection? quotaRejection;
  final Object? unexpectedError;
  int calls = 0;
  String? lastAccessToken;
  String? lastOriginalText;

  @override
  Future<String> transcribe({
    required String audioFilePath,
    required String accessToken,
    String? originalText,
  }) async {
    calls += 1;
    lastAccessToken = accessToken;
    lastOriginalText = originalText;
    final failure = this.failure;
    if (failure != null) {
      throw ListenRepeatTranscriptionException(
        failure,
        quotaRejection: quotaRejection,
      );
    }
    final unexpectedError = this.unexpectedError;
    if (unexpectedError != null) {
      throw unexpectedError;
    }
    return transcript!;
  }
}

/// 不应被调用的转码替身：云端替身不走转码，调用即说明测试路径有误。
class UnusedAudioPreparer implements RetellReviewAudioPreparer {
  @override
  Future<File> prepare(File source) => throw UnimplementedError();
}

/// 已登录会话替身，只提供 access token。
class FakeSession implements Session {
  @override
  String get accessToken => 'test-access-token';

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
