import 'audio_item.dart';

/// 合集中最新资源时间的来源与诊断信息。
class CollectionResourceTime {
  final DateTime date;
  final bool usesOriginalDate;
  final int resourceCount;
  final int matchedResourceCount;
  final int originalDateCount;
  final int addedDateFallbackCount;

  const CollectionResourceTime({
    required this.date,
    required this.usesOriginalDate,
    required this.resourceCount,
    required this.matchedResourceCount,
    required this.originalDateCount,
    required this.addedDateFallbackCount,
  });
}

/// 从合集成员中取最新资源时间；来源日期缺失时使用本机添加时间。
CollectionResourceTime? latestCollectionResourceTime({
  required Iterable<String> resourceIds,
  required Map<String, AudioItem> audioItemsById,
}) {
  final ids = resourceIds.toList(growable: false);
  DateTime? latestDate;
  var latestUsesOriginalDate = false;
  var matchedResourceCount = 0;
  var originalDateCount = 0;
  var addedDateFallbackCount = 0;

  for (final id in ids) {
    final item = audioItemsById[id];
    if (item == null) continue;

    matchedResourceCount++;
    final originalDate = item.originalDate;
    final resourceDate = originalDate ?? item.addedDate;
    if (originalDate == null) {
      addedDateFallbackCount++;
    } else {
      originalDateCount++;
    }

    final usesOriginalDate = originalDate != null;
    if (latestDate == null ||
        resourceDate.isAfter(latestDate) ||
        (resourceDate.isAtSameMomentAs(latestDate) &&
            usesOriginalDate &&
            !latestUsesOriginalDate)) {
      latestDate = resourceDate;
      latestUsesOriginalDate = usesOriginalDate;
    }
  }

  if (latestDate == null) return null;
  return CollectionResourceTime(
    date: latestDate,
    usesOriginalDate: latestUsesOriginalDate,
    resourceCount: ids.length,
    matchedResourceCount: matchedResourceCount,
    originalDateCount: originalDateCount,
    addedDateFallbackCount: addedDateFallbackCount,
  );
}
