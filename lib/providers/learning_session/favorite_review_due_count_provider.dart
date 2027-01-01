/// 收藏复习入口使用的实际待复习数量。
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../database/providers.dart';
import '../../features/memory_scheduler/domain/memory_namespaces.dart';
import '../../features/memory_scheduler/domain/memory_scheduler_commands.dart';
import '../../features/memory_scheduler/providers/memory_scheduler_providers.dart';
import '../../services/app_logger.dart';

/// 统一使两个收藏复习入口的到期数量失效。
///
/// StatefulShell 会保留学习页与收藏页实例；从其它主 Tab、复习页、统计页或
/// 回收站返回时必须显式刷新，不能依赖 widget 重建。
void refreshFavoriteReviewDueCounts(WidgetRef ref) {
  invalidateFavoriteSentenceDueCounts(ref.invalidate);
  ref.invalidate(favoriteVocabularyDueCountProvider);
}

/// 收藏句增删或调度变化后，总数与各材料的到期数量必须一起失效。
void invalidateFavoriteSentenceDueCounts(
  void Function(ProviderOrFamily provider) invalidate,
) {
  invalidate(favoriteSentenceDueCountProvider);
  invalidate(favoriteSentenceItemDueCountProvider);
}

/// 单个材料中到期的收藏句数量；过滤条件与该材料的复习队列一致。
final favoriteSentenceItemDueCountProvider = FutureProvider.autoDispose
    .family<int, String>((ref, audioItemId) async {
      try {
        final rows = await ref
            .watch(favoriteReviewDaoProvider)
            .getDueSentences(DateTime.now().toUtc(), audioItemId: audioItemId);
        return rows.length;
      } catch (error, stackTrace) {
        // 界面上按钮只会置灰，原因须记录；异常内容可能含收藏原文，只记类型。
        AppLogger.log(
          'FavoriteSentenceReview',
          'item_due_count.error item=$audioItemId '
              'errorType=${error.runtimeType}\n$stackTrace',
        );
        rethrow;
      }
    });

/// 当前收藏句子在调度器和每日目标限制下实际可进入复习的数量。
final favoriteSentenceDueCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  return ref
      .watch(memorySchedulerProvider)
      .getDueCount(
        DueMemoryCountQuery(
          namespaces: {kSavedSentenceNamespace},
          phases: null,
          dueBeforeOrAt: DateTime.now(),
        ),
      );
});

/// 当前收藏词汇（单词 + 意群）实际可进入复习的数量。
final favoriteVocabularyDueCountProvider = FutureProvider.autoDispose<int>((
  ref,
) async {
  return ref
      .watch(memorySchedulerProvider)
      .getDueCount(
        DueMemoryCountQuery(
          namespaces: kSavedWordAndSenseGroupNamespaces.toSet(),
          phases: null,
          dueBeforeOrAt: DateTime.now(),
        ),
      );
});
