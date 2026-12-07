import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:echo_loop/features/subscription/models/ai_quota_rejection.dart';
import 'package:echo_loop/services/realtime_asr_client.dart';
import 'package:flutter_test/flutter_test.dart';

class _FixedResponseAdapter implements HttpClientAdapter {
  _FixedResponseAdapter(this.statusCode, this.body);

  final int statusCode;
  final Map<String, Object?> body;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

void main() {
  test('实时会话 402 quota_exceeded 保留套餐和重置时间', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
      ..httpClientAdapter = _FixedResponseAdapter(402, {
        'code': 'quota_exceeded',
        'quota': {
          'plan': 'premium',
          'limit': 100,
          'resetAt': '2026-12-31T00:00:00Z',
        },
      });
    final service = RealtimeAsrSessionService(dio);

    await expectLater(
      service.createSession(
        feature: RealtimeAsrFeature.listenRepeat,
        accessToken: 'token',
      ),
      throwsA(
        isA<RealtimeAsrException>()
            .having((error) => error.code, 'code', 'quota_exceeded')
            .having(
              (error) => error.quotaRejection?.isPaidPlan,
              'paid plan',
              isTrue,
            )
            .having(
              (error) => error.quotaRejection?.resetAt,
              'resetAt',
              DateTime.utc(2026, 12, 31),
            ),
      ),
    );
  });

  test('实时会话 paid_required 继续映射为订阅门禁', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
      ..httpClientAdapter = _FixedResponseAdapter(402, {
        'code': 'paid_required',
      });
    final service = RealtimeAsrSessionService(dio);

    await expectLater(
      service.createSession(
        feature: RealtimeAsrFeature.listenRepeat,
        accessToken: 'token',
      ),
      throwsA(
        isA<RealtimeAsrException>()
            .having((error) => error.code, 'code', 'paid_required')
            .having(
              (error) => error.quotaRejection?.reason,
              'reason',
              AiQuotaRejectionReason.unsupportedForFreePlan,
            ),
      ),
    );
  });

  test('实时会话 feature_disabled 保留禁用状态', () async {
    final dio = Dio(BaseOptions(baseUrl: 'https://example.test'))
      ..httpClientAdapter = _FixedResponseAdapter(402, {
        'code': 'feature_disabled',
        'quota': {'plan': 'paid', 'limit': 0, 'used': 0},
      });
    final service = RealtimeAsrSessionService(dio);

    await expectLater(
      service.createSession(
        feature: RealtimeAsrFeature.listenRepeat,
        accessToken: 'token',
      ),
      throwsA(
        isA<RealtimeAsrException>()
            .having((error) => error.code, 'code', 'feature_disabled')
            .having(
              (error) => error.quotaRejection?.reason,
              'reason',
              AiQuotaRejectionReason.featureDisabled,
            ),
      ),
    );
  });
}
