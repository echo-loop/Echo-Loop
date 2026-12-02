import 'package:echo_loop/features/user_sync/domain/sync_snapshot_order.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SyncSnapshotOrder order(
    int primary, {
    String? secondary,
    Map<String, Object?> payload = const {'value': 'a'},
  }) => SyncSnapshotOrder(
    primary: primary,
    secondary: secondary,
    payload: payload,
  );

  test('主排序键优先，次排序键缺失视为最小，最后比较规范化 JSON', () {
    expect(order(2).isNewerThan(order(1, secondary: 'z')), isTrue);
    expect(
      order(1, secondary: '2026-12-01T00:00:00.000Z').isNewerThan(order(1)),
      isTrue,
    );
    expect(
      order(
        1,
        secondary: '2026-12-02T00:00:00.000Z',
      ).isNewerThan(order(1, secondary: '2026-12-01T00:00:00.000Z')),
      isTrue,
    );
    final b = order(1, payload: const {'value': 'b'});
    final a = order(1, payload: const {'value': 'a'});
    expect(b.isNewerThan(a), isTrue);
    expect(a.isNewerThan(b), isFalse);
    expect(a.isNewerThan(order(1)), isFalse);
    expect(a.hasSameContent(order(1)), isTrue);
  });

  test('规范化 JSON 与字段顺序无关，结果确定', () {
    const first = {'b': 1, 'a': 'x', 'c': null, 'd': true};
    const second = {'d': true, 'c': null, 'a': 'x', 'b': 1};
    expect(canonicalSyncJson(first), canonicalSyncJson(second));
    expect(canonicalSyncJson(first), '{"a":"x","b":1,"c":null,"d":true}');
    expect(
      () => canonicalSyncJson({'nested': <String, Object?>{}}),
      throwsFormatException,
    );
    expect(() => canonicalSyncJson({'ratio': 0.5}), throwsFormatException);
  });

  test('协议时间点为毫秒精度 UTC，非规范格式被拒绝', () {
    final value = DateTime.utc(2026, 12, 3, 1, 2, 3, 456, 789);
    expect(syncTimestamp(value), '2026-12-03T01:02:03.456Z');
    expect(syncTimestamp(DateTime.utc(2026)), '2026-01-01T00:00:00.000Z');
    expect(
      parseSyncTimestamp('2026-12-03T01:02:03.456Z'),
      DateTime.utc(2026, 12, 3, 1, 2, 3, 456),
    );
    for (final invalid in [
      '2026-12-03T01:02:03Z',
      '2026-12-03T01:02:03.456+08:00',
      '2026-12-03T01:02:03.456789Z',
      '2026-13-03T01:02:03.456Z',
      123,
    ]) {
      expect(() => parseSyncTimestamp(invalid), throwsFormatException);
    }
  });
}
