import 'package:echo_loop/features/user_sync/domain/favorite_review_sync_model.dart';
import 'package:flutter_test/flutter_test.dart';

const _subject = '40ad060f-0437-450a-b148-1a9be31e0684';

FavoriteReviewSnapshot _snapshot({
  int reviewCount = 2,
  int lapseCount = 0,
  DateTime? lastReviewedAt,
  String modelStateJson = '{"stability":3.1}',
  FavoriteReviewSubject? subject,
}) => FavoriteReviewSnapshot(
  subject:
      subject ?? FavoriteReviewSubject(FavoriteReviewKind.sentence, _subject),
  phase: 'review',
  dueAt: DateTime.utc(2026, 12, 5),
  lastReviewedAt: lastReviewedAt ?? DateTime.utc(2026, 12, 1, 8, 0, 0, 120),
  reviewCount: reviewCount,
  lapseCount: lapseCount,
  profileId: 'fsrs-default',
  profileVersion: 1,
  modelId: 'fsrs',
  modelStateVersion: 1,
  modelStateJson: modelStateJson,
  createdAt: DateTime.utc(2026, 11, 30),
  updatedAt: DateTime.utc(2026, 12, 1, 8),
);

FavoriteReviewEventData _event({
  String operationId = 'op-1',
  int? responseTimeMs = 2500,
}) => FavoriteReviewEventData(
  subject: FavoriteReviewSubject(FavoriteReviewKind.word, 'serendipity'),
  operationId: operationId,
  sequence: 3,
  rating: 'good',
  isLapse: false,
  reviewedAt: DateTime.utc(2026, 12, 1, 8),
  responseTimeMs: responseTimeMs,
  profileId: 'fsrs-default',
  profileVersion: 1,
  modelId: 'fsrs',
  modelStateVersion: 1,
  dueBefore: DateTime.utc(2026, 12, 1),
  dueAfter: DateTime.utc(2026, 12, 4),
  createdAt: DateTime.utc(2026, 12, 1, 8),
);

void main() {
  group('收藏 → 复习身份', () {
    test('三类收藏的协议名与收藏实体一一对应，键为 <类别>/<收藏键>', () {
      expect(
        FavoriteReviewKind.ofFavoriteEntityType('favorite_sense_group'),
        FavoriteReviewKind.senseGroup,
      );
      expect(
        FavoriteReviewSubject(
          FavoriteReviewKind.senseGroup,
          'by the way',
        ).naturalKey,
        'sense_group/by the way',
      );
      expect(
        FavoriteReviewSubject(FavoriteReviewKind.word, 'run').naturalKey,
        'word/run',
      );
    });

    test('收藏句的键统一为小写 UUID，非 UUID 被拒绝', () {
      expect(
        FavoriteReviewSubject(
          FavoriteReviewKind.sentence,
          _subject.toUpperCase(),
        ).naturalKey,
        'sentence/$_subject',
      );
      expect(
        () => FavoriteReviewSubject(FavoriteReviewKind.sentence, 'not-uuid'),
        throwsFormatException,
      );
      expect(
        () => FavoriteReviewSubject(FavoriteReviewKind.word, 'x' * 257),
        throwsFormatException,
      );
    });
  });

  group('快照', () {
    test('编解码往返一致，时间为毫秒精度 UTC', () {
      final snapshot = _snapshot();
      final decoded = FavoriteReviewSnapshot.decode(snapshot.toData());
      expect(decoded.toData(), snapshot.toData());
      expect(decoded.naturalKey, 'sentence/$_subject');
      expect(snapshot.toData()['lastReviewedAt'], '2026-12-01T08:00:00.120Z');
    });

    test('排序键：复习次数优先，其次最近复习时间（缺失最小）', () {
      final more = _snapshot(
        reviewCount: 3,
        lastReviewedAt: DateTime.utc(2026),
      );
      final later = _snapshot(lastReviewedAt: DateTime.utc(2026, 12, 2));
      final earlier = _snapshot(lastReviewedAt: DateTime.utc(2026, 12, 1));
      expect(more.order.isNewerThan(later.order), isTrue);
      expect(later.order.isNewerThan(earlier.order), isTrue);
      expect(earlier.order.isNewerThan(later.order), isFalse);
      expect(_snapshot().order.hasSameContent(_snapshot().order), isTrue);
    });

    test('只有复习过的调度可上传', () {
      expect(_snapshot(reviewCount: 0).isUploadable, isFalse);
      expect(_snapshot(reviewCount: 1).isUploadable, isTrue);
    });

    test('字段校验：未知字段、缺失字段、非法枚举与超限状态都失败', () {
      final data = _snapshot().toData();
      expect(
        () => FavoriteReviewSnapshot.decode({...data, 'revision': 3}),
        throwsFormatException,
      );
      expect(
        () => FavoriteReviewSnapshot.decode({...data}..remove('phase')),
        throwsFormatException,
      );
      expect(
        () => FavoriteReviewSnapshot.decode({...data, 'phase': 'done'}),
        throwsFormatException,
      );
      expect(
        () => FavoriteReviewSnapshot.decode({
          ...data,
          'dueAt': '2026-12-05T00:00:00Z',
        }),
        throwsFormatException,
      );
      expect(() => _snapshot(lapseCount: 3), throwsFormatException);
      expect(
        () => _snapshot(modelStateJson: '{"x":"${'a' * (16 * 1024)}"}'),
        throwsFormatException,
      );
      expect(() => _snapshot(modelStateJson: '[1]'), throwsFormatException);
    });

    test('删除记录只携带收藏身份', () {
      final subject = decodeFavoriteReviewDelete({
        'favoriteKind': 'word',
        'favoriteKey': 'run',
      });
      expect(subject.naturalKey, 'word/run');
      expect(
        () => decodeFavoriteReviewDelete({
          'favoriteKind': 'word',
          'favoriteKey': 'run',
          'phase': 'review',
        }),
        throwsFormatException,
      );
    });
  });

  group('评分事件', () {
    test('编解码往返一致，键为 <类别>/<收藏键>/<operationId>', () {
      final event = _event();
      final decoded = FavoriteReviewEventData.decode(event.toData());
      expect(decoded.toData(), event.toData());
      expect(decoded.naturalKey, 'word/serendipity/op-1');
      expect(
        FavoriteReviewEventData.decode(_event(responseTimeMs: null).toData())
            .responseTimeMs,
        isNull,
      );
    });

    test('字段校验：评分、耗时范围与操作 ID 分隔符', () {
      final data = _event().toData();
      expect(
        () => FavoriteReviewEventData.decode({...data, 'rating': 'perfect'}),
        throwsFormatException,
      );
      expect(
        () => FavoriteReviewEventData.decode({...data, 'sequence': 0}),
        throwsFormatException,
      );
      expect(
        () => _event(responseTimeMs: favoriteReviewMaxResponseTimeMs + 1),
        throwsFormatException,
      );
      expect(() => _event(operationId: 'a/b'), throwsFormatException);
      expect(
        () => FavoriteReviewEventData.decode({
          ...data,
          'scheduleRevisionAfter': 2,
        }),
        throwsFormatException,
      );
    });
  });
}
