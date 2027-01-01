import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/audio_items.dart';
import '../tables/bookmarks.dart';
import '../tables/memory_schedules.dart';
import '../tables/saved_sense_groups.dart';
import '../tables/saved_words.dart';
import '../../features/memory_scheduler/domain/memory_namespaces.dart';

part 'favorite_review_dao.g.dart';

/// 已到期收藏句及其当前调度快照。
final class DueFavoriteSentenceRow {
  const DueFavoriteSentenceRow({
    required this.bookmark,
    required this.audioName,
    required this.schedule,
  });

  final Bookmark bookmark;
  final String audioName;
  final MemorySchedule schedule;
}

/// 已到期收藏词汇及其当前调度快照。
final class DueFavoriteVocabularyRow {
  const DueFavoriteVocabularyRow({
    required this.word,
    required this.senseGroup,
    required this.schedule,
  });

  final SavedWord? word;
  final SavedSenseGroup? senseGroup;
  final MemorySchedule schedule;
}

/// 从活动且到期的调度快照联表读取可复习收藏内容。
@DriftAccessor(
  tables: [
    MemorySchedules,
    Bookmarks,
    AudioItems,
    SavedWords,
    SavedSenseGroups,
  ],
)
class FavoriteReviewDao extends DatabaseAccessor<AppDatabase>
    with _$FavoriteReviewDaoMixin {
  /// 创建收藏复习查询 DAO。
  FavoriteReviewDao(super.db);

  /// 批量归档有效书签的活动快照，保留原有复习历史。
  Future<int> archiveSentenceSchedulesForAudios(
    Set<String> ids, {
    required DateTime archivedAt,
  }) {
    if (ids.isEmpty) return Future.value(0);
    final subjects = selectOnly(bookmarks)
      ..addColumns([bookmarks.memorySubjectId])
      ..where(
        bookmarks.audioItemId.isIn(ids) &
            bookmarks.deletedAt.isNull() &
            bookmarks.memorySubjectId.isNotNull() &
            bookmarks.memorySubjectId.equals('').not(),
      );
    return _archiveActiveSchedules(
      kSavedSentenceNamespace,
      subjects,
      archivedAt,
    );
  }

  /// 批量归档来源为这些音频的收藏单词与意群的活动快照，保留原有复习历史。
  Future<int> archiveVocabularySchedulesForAudios(
    Set<String> ids, {
    required DateTime archivedAt,
  }) async {
    if (ids.isEmpty) return 0;
    final words = selectOnly(savedWords)
      ..addColumns([savedWords.memorySubjectId])
      ..where(
        savedWords.audioItemId.isIn(ids) &
            savedWords.memorySubjectId.isNotNull(),
      );
    final senseGroups = selectOnly(savedSenseGroups)
      ..addColumns([savedSenseGroups.memorySubjectId])
      ..where(
        savedSenseGroups.audioItemId.isIn(ids) &
            savedSenseGroups.memorySubjectId.isNotNull(),
      );
    return await _archiveActiveSchedules(
          kSavedWordOrPhraseNamespace,
          words,
          archivedAt,
        ) +
        await _archiveActiveSchedules(
          kSavedSenseGroupNamespace,
          senseGroups,
          archivedAt,
        );
  }

  Future<int> _archiveActiveSchedules(
    String namespace,
    BaseSelectStatement subjects,
    DateTime archivedAt,
  ) {
    return (update(memorySchedules)..where(
          (row) =>
              row.namespace.equals(namespace) &
              row.status.equals('active') &
              row.subjectId.isInQuery(subjects),
        ))
        .write(
          MemorySchedulesCompanion.custom(
            status: const Constant('archived'),
            archivedAt: Variable(archivedAt),
            updatedAt: Variable(archivedAt),
            revision: memorySchedules.revision + const Constant(1),
          ),
        );
  }

  /// 一条 SQL 查询已到期、有效且来源音频未删除的收藏句。
  ///
  /// 传入 [audioItemId] 时只返回该材料的收藏句。
  Future<List<DueFavoriteSentenceRow>> getDueSentences(
    DateTime dueBeforeOrAt, {
    String? audioItemId,
  }) async {
    final query =
        select(memorySchedules).join([
          innerJoin(
            bookmarks,
            memorySchedules.namespace.equals(kSavedSentenceNamespace) &
                memorySchedules.subjectId.equalsExp(bookmarks.memorySubjectId) &
                bookmarks.deletedAt.isNull(),
          ),
          innerJoin(
            audioItems,
            bookmarks.audioItemId.equalsExp(audioItems.id) &
                audioItems.deletedAt.isNull(),
          ),
        ])..where(
          memorySchedules.namespace.equals(kSavedSentenceNamespace) &
              memorySchedules.status.equals('active') &
              memorySchedules.dueAt.isSmallerOrEqualValue(dueBeforeOrAt),
        );
    if (audioItemId != null) {
      query.where(bookmarks.audioItemId.equals(audioItemId));
    }

    final rows = await query.get();
    return [
      for (final row in rows)
        if (row.readTable(bookmarks).sentenceText.trim().isNotEmpty &&
            row.readTable(bookmarks).endTime >
                row.readTable(bookmarks).startTime)
          DueFavoriteSentenceRow(
            bookmark: row.readTable(bookmarks),
            audioName: row.readTable(audioItems).name,
            schedule: row.readTable(memorySchedules),
          ),
    ];
  }

  /// 一条 SQL 查询已到期且有效的收藏单词与意群。
  Future<List<DueFavoriteVocabularyRow>> getDueVocabulary(
    DateTime dueBeforeOrAt,
  ) async {
    final query =
        select(memorySchedules).join([
          leftOuterJoin(
            savedWords,
            memorySchedules.namespace.equals(kSavedWordOrPhraseNamespace) &
                memorySchedules.subjectId.equalsExp(
                  savedWords.memorySubjectId,
                ) &
                savedWords.deletedAt.isNull(),
          ),
          leftOuterJoin(
            savedSenseGroups,
            memorySchedules.namespace.equals(kSavedSenseGroupNamespace) &
                memorySchedules.subjectId.equalsExp(
                  savedSenseGroups.memorySubjectId,
                ) &
                savedSenseGroups.deletedAt.isNull(),
          ),
        ])..where(
          memorySchedules.status.equals('active') &
              memorySchedules.namespace.isIn([
                kSavedWordOrPhraseNamespace,
                kSavedSenseGroupNamespace,
              ]) &
              memorySchedules.dueAt.isSmallerOrEqualValue(dueBeforeOrAt),
        );

    final rows = await query.get();
    return [
      for (final row in rows)
        if (_isReviewableWord(row.readTableOrNull(savedWords)) ||
            _isReviewableSenseGroup(row.readTableOrNull(savedSenseGroups)))
          DueFavoriteVocabularyRow(
            word: row.readTableOrNull(savedWords),
            senseGroup: row.readTableOrNull(savedSenseGroups),
            schedule: row.readTable(memorySchedules),
          ),
    ];
  }

  bool _isReviewableWord(SavedWord? word) =>
      word != null && word.word.trim().isNotEmpty;

  bool _isReviewableSenseGroup(SavedSenseGroup? group) =>
      group != null && group.displayText.trim().isNotEmpty;
}
