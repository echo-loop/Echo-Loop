import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:echo_loop/features/user_sync/data/sync_api_client.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:echo_loop/services/backend_dio.dart';
import 'package:flutter_test/flutter_test.dart';

class _SyncAdapter implements HttpClientAdapter {
  Object? body;
  int status = 200;
  final headers = <String, List<String>>{};
  final requests = <RequestOptions>[];
  DioExceptionType? failure;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final failure = this.failure;
    if (failure != null) {
      throw DioException(requestOptions: options, type: failure);
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        ...headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late _SyncAdapter adapter;
  late SyncApiClient api;
  late List<String> logs;

  SyncMutation mutation(int id, {Map<String, Object?>? data}) => SyncMutation(
    mutationId: id,
    entityType: 'collection_subscription',
    naturalKey: 'collection-1',
    action: 'subscribe',
    baseVersion: null,
    data: data ?? {'collectionId': 'collection-1'},
  );

  Map<String, Object?> pullBody({int cursor = 0}) => {
    'changes': <Object?>[],
    'nextCursor': cursor,
    'hasMore': false,
    'serverLastMutationId': null,
    'acknowledgedMutationId': null,
  };

  Map<String, Object?> remoteRecord({String operation = 'upsert'}) => {
    'entityType': 'collection_subscription',
    'entityId': 'canonical-1',
    'naturalKey': 'collection-1',
    'operation': operation,
    'data': {'collectionId': 'collection-1', 'serverVersion': 8},
  };

  setUp(() {
    logs = [];
    adapter = _SyncAdapter();
    final dio = createBackendDio(
      baseUrl: 'https://sync.test',
      logBodies: false,
      apiLogPrint: logs.add,
    )..httpClientAdapter = adapter;
    api = SyncApiClient(
      dio,
      now: () => DateTime.utc(2026, 11, 3),
      log: logs.add,
    );
  });

  tearDown(() => api.dispose());

  test('Bootstrap 发送分页参数与可解码的音频来源并保留 Canonical ID', () async {
    adapter.body = {
      'baseCursor': 8,
      'items': [remoteRecord()],
      'nextPageToken': 'next-page',
    };
    final page = await api.bootstrap(pageToken: 'opaque-page', limit: 123);
    expect(adapter.requests.single.path, '/api/v1/me/sync/bootstrap');
    expect(adapter.requests.single.queryParameters, {
      'pageToken': 'opaque-page',
      'limit': 123,
      'audioSources': 'cloud_drive,community,podcast',
    });
    expect(page.items.single.entityId, 'canonical-1');
    expect(page.baseCursor, 8);
    expect(page.nextPageToken, 'next-page');
  });

  test('声明实体类型时 Bootstrap 与 Pull 携带排序后的逗号分隔列表', () async {
    adapter.body = {
      'baseCursor': 0,
      'items': <Object?>[],
      'nextPageToken': null,
    };
    await api.bootstrap(
      entityTypes: {'favorite_review', 'collection_subscription'},
    );
    adapter.body = pullBody();
    await api.pull(
      clientId: 'client-1',
      cursor: 0,
      entityTypes: {'favorite_review', 'collection_subscription'},
    );
    expect(
      adapter.requests.first.queryParameters['entityTypes'],
      'collection_subscription,favorite_review',
    );
    expect(
      adapter.requests.last.queryParameters['entityTypes'],
      'collection_subscription,favorite_review',
    );
    expect(
      adapter.requests.last.queryParameters['audioSources'],
      'cloud_drive,community,podcast',
    );
    await expectLater(
      api.pull(clientId: 'client-1', cursor: 0, entityTypes: {'a,b'}),
      throwsArgumentError,
    );
  });

  test('Pull 分别保留处理水位和安全确认水位', () async {
    adapter.body = {
      'changes': [
        {'seq': 8, ...remoteRecord(operation: 'delete'), 'originMutationId': 3},
      ],
      'nextCursor': 8,
      'hasMore': true,
      'serverLastMutationId': 3,
      'acknowledgedMutationId': null,
    };
    final page = await api.pull(clientId: 'client-1', cursor: 7);
    expect(page.serverLastMutationId, 3);
    expect(page.acknowledgedMutationId, isNull);
    expect(page.hasMore, isTrue);
    expect(page.changes.single.record.operation, SyncOperation.delete);
    expect(page.changes.single.originMutationId, 3);
    expect(adapter.requests.single.queryParameters['cursor'], 7);
  });

  test('Push 包含版本和 nullable 基础版本，duplicate 保持独立结果', () async {
    adapter.body = {
      'committedMutationId': 1,
      'results': [
        {'mutationId': 1, 'status': 'duplicate'},
      ],
    };
    final result = await api.push(
      clientId: 'client-1',
      mutations: [mutation(1)],
    );
    expect(result.results.single, isA<SyncMutationDuplicate>());
    final request = adapter.requests.single;
    expect(request.path, '/api/v1/me/sync/push');
    expect(request.data, {
      'schemaVersion': 1,
      'clientId': 'client-1',
      'mutations': [mutation(1).toJson()],
    });
    expect(request.contentType, Headers.jsonContentType);
  });

  test('超时向上抛出，重试同一个不可变信封', () async {
    final originalData = <String, Object?>{'collectionId': 'original'};
    final original = mutation(1, data: originalData);
    originalData['collectionId'] = 'changed';
    adapter.failure = DioExceptionType.receiveTimeout;
    await expectLater(
      api.push(clientId: 'client-1', mutations: [original]),
      throwsA(isA<DioException>()),
    );
    adapter.failure = null;
    adapter.body = {
      'committedMutationId': 1,
      'results': [
        {'mutationId': 1, 'status': 'duplicate'},
      ],
    };
    await api.push(clientId: 'client-1', mutations: [original]);
    expect(adapter.requests.first.data, adapter.requests.last.data);
    expect(original.data['collectionId'], 'original');
  });

  for (final status in [401, 409, 410, 429, 500]) {
    test('HTTP $status 作为协议失败抛出，不返回空集合', () async {
      adapter.status = status;
      adapter.body = {
        'error': 'SYNC_TEST_ERROR',
        'message': '测试错误',
        'expectedMutationId': 2,
      };
      await expectLater(
        api.pull(clientId: 'client-1', cursor: 0),
        throwsA(
          isA<SyncApiException>()
              .having((error) => error.statusCode, 'statusCode', status)
              .having(
                (error) => error.expectedMutationId,
                'expectedMutationId',
                2,
              ),
        ),
      );
    });
  }

  test('429 保留秒数和 HTTP 日期形式的 Retry-After', () async {
    adapter.status = 429;
    adapter.body = {'error': 'RATE_LIMITED', 'message': '稍后重试'};
    for (final header in [
      '12',
      HttpDate.format(DateTime.utc(2026, 11, 3, 0, 0, 12)),
    ]) {
      adapter.headers['retry-after'] = [header];
      await expectLater(
        api.pull(clientId: 'client-1', cursor: 0),
        throwsA(
          isA<SyncApiException>().having(
            (error) => error.retryAfter,
            'retryAfter',
            const Duration(seconds: 12),
          ),
        ),
      );
    }
  });

  test('非法 Retry-After 不掩盖原协议错误', () async {
    adapter.status = 429;
    adapter.body = {'error': 'RATE_LIMITED', 'message': '稍后重试'};
    adapter.headers['retry-after'] = ['invalid-date'];
    await expectLater(
      api.pull(clientId: 'client-1', cursor: 0),
      throwsA(
        isA<SyncApiException>().having(
          (error) => error.retryAfter,
          'retryAfter',
          isNull,
        ),
      ),
    );
  });

  test('非协议错误保留 Dio 异常和 HTTP 状态', () async {
    adapter.status = 502;
    adapter.body = 'Bad Gateway';
    await expectLater(
      api.pull(clientId: 'client-1', cursor: 0),
      throwsA(
        isA<DioException>().having(
          (error) => error.response?.statusCode,
          'statusCode',
          502,
        ),
      ),
    );
  });

  test('倒退 Cursor、非递增 Seq 和不安全的确认水位被拒绝', () async {
    final invalid = [
      pullBody(cursor: 3),
      {
        ...pullBody(cursor: 8),
        'changes': [
          {'seq': 8, ...remoteRecord(), 'originMutationId': null},
          {'seq': 8, ...remoteRecord(), 'originMutationId': null},
        ],
      },
      {
        ...pullBody(cursor: 8),
        'serverLastMutationId': 1,
        'acknowledgedMutationId': 2,
      },
      {...pullBody(cursor: 8), 'hasMore': true},
    ];
    for (final body in invalid) {
      adapter.body = body;
      await expectLater(
        api.pull(clientId: 'client-1', cursor: 7),
        throwsFormatException,
      );
    }
  });

  test('缺少 nullable 必填字段不能默认为安全值', () async {
    adapter.body = {'changes': [], 'nextCursor': 0, 'hasMore': false};
    await expectLater(
      api.pull(clientId: 'client-1', cursor: 0),
      throwsFormatException,
    );
    adapter.body = {'baseCursor': 0, 'items': []};
    await expectLater(api.bootstrap(), throwsFormatException);
    // 来源编号缺失不能当作「非本机产生」，否则响应丢失时无法恢复结果。
    adapter.body = {
      'changes': [
        {'seq': 1, ...remoteRecord()},
      ],
      'nextCursor': 1,
      'hasMore': false,
      'serverLastMutationId': null,
      'acknowledgedMutationId': null,
    };
    await expectLater(
      api.pull(clientId: 'client-1', cursor: 0),
      throwsFormatException,
    );
  });

  test('无效页大小、编号缺口、超过批次数量或字节上限均不发送请求', () async {
    await expectLater(
      api.pull(clientId: 'client-1', cursor: 0, limit: 201),
      throwsArgumentError,
    );
    await expectLater(api.bootstrap(limit: 501), throwsArgumentError);
    await expectLater(
      api.push(clientId: 'client-1', mutations: []),
      throwsArgumentError,
    );
    await expectLater(
      api.push(clientId: 'client-1', mutations: [mutation(1), mutation(3)]),
      throwsArgumentError,
    );
    await expectLater(
      api.push(
        clientId: 'client-1',
        mutations: List.generate(201, (i) => mutation(i + 1)),
      ),
      throwsArgumentError,
    );
    await expectLater(
      api.push(
        clientId: 'client-1',
        mutations: [
          mutation(1, data: {'large': '大' * 400000}),
        ],
      ),
      throwsArgumentError,
    );
    expect(adapter.requests, isEmpty);
  });

  test('Push 返回结果编号与请求不匹配时拒绝确认', () async {
    adapter.body = {
      'committedMutationId': 2,
      'results': [
        {'mutationId': 2, 'status': 'duplicate'},
      ],
    };
    await expectLater(
      api.push(clientId: 'client-1', mutations: [mutation(1)]),
      throwsFormatException,
    );
  });

  test('私有数据在成功及失败的 HTTP 日志中均不输出正文', () async {
    adapter.body = {
      'committedMutationId': 1,
      'results': [
        {'mutationId': 1, 'status': 'duplicate'},
      ],
    };
    await api.push(
      clientId: 'client-1',
      mutations: [
        mutation(1, data: {'secret': 'private-subscription'}),
      ],
    );
    adapter.status = 500;
    adapter.body = {
      'error': 'SYNC_INTERNAL_ERROR',
      'message': 'private-response-message',
    };
    await expectLater(
      api.pull(clientId: 'client-1', cursor: 0),
      throwsA(isA<SyncApiException>()),
    );
    expect(logs.join('\n'), isNot(contains('private-subscription')));
    expect(logs.join('\n'), isNot(contains('private-response-message')));
    expect(logs.join('\n'), contains('committed=1'));
    expect(logs.join('\n'), contains('SYNC_INTERNAL_ERROR'));
  });
  test('账号在鉴权等待期间改变，发送前拒绝旧 Client ID 使用新账号身份', () async {
    var userId = 'user-a';
    final entered = Completer<void>();
    final gate = Completer<void>();
    final dio = Dio(BaseOptions(baseUrl: 'https://sync.test'))
      ..httpClientAdapter = adapter;
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          entered.complete();
          await gate.future;
          handler.next(options);
        },
      ),
    );
    final bound = SyncApiClient(
      dio,
      expectedUserId: 'user-a',
      currentUserId: () => userId,
    );
    addTearDown(bound.dispose);
    final request = bound.bootstrap();
    final rejected = expectLater(
      request,
      throwsA(
        isA<DioException>().having(
          (error) => error.type,
          '取消原因',
          DioExceptionType.cancel,
        ),
      ),
    );
    await entered.future;
    userId = 'user-b';
    gate.complete();
    await rejected;
    expect(adapter.requests, isEmpty);
  });
}
