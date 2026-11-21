import 'package:echo_loop/features/user_sync/domain/sync_json.dart';
import 'package:echo_loop/features/user_sync/domain/sync_protocol.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('所有 Push 结果保留明确类型并能持久化往返', () {
    final outcomes = <Map<String, Object?>>[
      {
        'mutationId': 1,
        'status': 'applied',
        'entityId': 'canonical-1',
        'naturalKey': 'remote-1',
        'serverVersion': 3,
      },
      {
        'mutationId': 2,
        'status': 'noop',
        'entityId': null,
        'naturalKey': 'remote-1',
        'serverVersion': null,
      },
      {
        'mutationId': 3,
        'status': 'conflict',
        'entityId': null,
        'naturalKey': 'remote-1',
        'currentState': null,
        'currentServerVersion': 0,
      },
      {
        'mutationId': 4,
        'status': 'rejected',
        'naturalKey': null,
        'code': 'INVALID_MUTATION',
        'message': '操作无效',
      },
      {'mutationId': 5, 'status': 'duplicate'},
    ];
    final result = SyncPushResponse.fromJson({
      'committedMutationId': 5,
      'results': outcomes,
    });
    expect(result.results.map((item) => item.toJson()), outcomes);
    expect(result.results[0], isA<SyncMutationAccepted>());
    expect(result.results[1], isA<SyncMutationAccepted>());
    expect(result.results[2], isA<SyncMutationConflict>());
    expect(result.results[3], isA<SyncMutationRejected>());
    expect(result.results[4], isA<SyncMutationDuplicate>());
  });

  test('未知结果、丢失版本或编号不连续时拒绝响应', () {
    final invalid = <Map<String, Object?>>[
      {'mutationId': 1, 'status': 'unknown'},
      {
        'mutationId': 1,
        'status': 'applied',
        'entityId': 'id',
        'naturalKey': 'key',
        'serverVersion': null,
      },
      {
        'mutationId': 1,
        'status': 'conflict',
        'entityId': null,
        'naturalKey': 'key',
        'currentState': null,
      },
    ];
    for (final json in invalid) {
      expect(() => SyncMutationResult.fromJson(json), throwsFormatException);
    }
    expect(
      () => SyncPushResponse.fromJson({
        'committedMutationId': 3,
        'results': [
          {'mutationId': 1, 'status': 'duplicate'},
          {'mutationId': 3, 'status': 'duplicate'},
        ],
      }),
      throwsFormatException,
    );
  });

  test('Mutation 深复制并冻结嵌套 JSON，保证调用方不能改变请求内容', () {
    final nested = <String, Object?>{
      'items': <Object?>['original'],
    };
    final mutation = SyncMutation(
      mutationId: 1,
      entityType: 'example',
      naturalKey: 'key',
      action: 'set',
      baseVersion: null,
      data: {'nested': nested},
    );
    nested['items'] = ['changed'];
    expect(mutation.data, {
      'nested': {
        'items': ['original'],
      },
    });
    expect(() => mutation.data['new'] = true, throwsUnsupportedError);
  });

  test('协议编号必须是 JavaScript 安全整数，不能用小数或零 Mutation ID', () {
    for (final id in [0, -1, maxSyncInteger + 1]) {
      expect(
        () => SyncMutation(
          mutationId: id,
          entityType: 'example',
          naturalKey: 'key',
          action: 'set',
          baseVersion: null,
          data: {},
        ),
        throwsFormatException,
      );
    }
    expect(
      () => SyncBootstrapResponse.fromJson({
        'baseCursor': 1.5,
        'items': [],
        'nextPageToken': null,
      }),
      throwsFormatException,
    );
    expect(
      () => SyncBootstrapResponse.fromJson({
        'baseCursor': maxSyncInteger + 1,
        'items': [],
        'nextPageToken': null,
      }),
      throwsFormatException,
    );
  });
}
