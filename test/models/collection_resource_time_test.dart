import 'package:echo_loop/models/collection_resource_time.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/shared/test_fixtures.dart';

void main() {
  group('latestCollectionResourceTime', () {
    final addedDate = DateTime(2026, 1, 31, 12);

    test('在合集成员中取 originalDate 优先、addedDate 兜底后的最新时间', () {
      final audioItemsById = {
        'published-old': createTestAudioItem(
          id: 'published-old',
          addedDate: addedDate,
        ).copyWith(originalDate: DateTime(2026, 1, 10)),
        'published-new': createTestAudioItem(
          id: 'published-new',
          addedDate: addedDate,
        ).copyWith(originalDate: DateTime(2026, 1, 25)),
        'missing-publication-date': createTestAudioItem(
          id: 'missing-publication-date',
          addedDate: DateTime(2026, 1, 30),
        ),
        'outside-collection': createTestAudioItem(
          id: 'outside-collection',
          addedDate: DateTime(2026, 1, 31, 11),
        ).copyWith(originalDate: DateTime(2026, 1, 31, 11)),
      };

      final latest = latestCollectionResourceTime(
        resourceIds: [
          'published-old',
          'published-new',
          'missing-publication-date',
          'missing-audio-row',
        ],
        audioItemsById: audioItemsById,
      );

      expect(latest, isNotNull);
      expect(latest!.date, DateTime(2026, 1, 30));
      expect(latest.usesOriginalDate, isFalse);
      expect(latest.resourceCount, 4);
      expect(latest.matchedResourceCount, 3);
      expect(latest.originalDateCount, 2);
      expect(latest.addedDateFallbackCount, 1);
    });

    test('没有成员或成员音频尚未加载时返回 null', () {
      expect(
        latestCollectionResourceTime(
          resourceIds: const [],
          audioItemsById: const {},
        ),
        isNull,
      );
      expect(
        latestCollectionResourceTime(
          resourceIds: const ['missing-audio-row'],
          audioItemsById: const {},
        ),
        isNull,
      );
    });
  });
}
