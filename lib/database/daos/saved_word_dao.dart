import 'package:collection/collection.dart';
import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../models/sentence.dart';
import '../../services/source_sentence_anchor.dart';
import '../app_database.dart';
import '../tables/saved_words.dart';
import 'bookmark_dao.dart' show RecycleBinSortMode;

part 'saved_word_dao.g.dart';

/// 收藏单词的展示口径。
extension SavedWordDisplay on SavedWord {
  /// 展示、朗读和查词使用的文本：用户编辑过则用编辑后的文本，否则为词形本身。
  String get effectiveDisplayText => displayText ?? word;
}

/// 收藏单词 DAO
///
/// 提供收藏单词的 CRUD 操作，支持流式监听。
@DriftAccessor(tables: [SavedWords])
class SavedWordDao extends DatabaseAccessor<AppDatabase>
    with _$SavedWordDaoMixin {
  SavedWordDao(super.db);

  /// 监听所有未删除的收藏单词（按收藏时间倒序）
  Stream<List<SavedWord>> watchAll() {
    return (select(savedWords)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .watch();
  }

  /// 获取所有未删除的收藏单词
  Future<List<SavedWord>> getAll() {
    return (select(savedWords)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
  }

  /// 按唯一词形查询收藏记录，包含回收站中的软删除记录。
  ///
  /// 收藏—调度生命周期需要先读取稳定的 [SavedWord.memorySubjectId]，
  /// 才能对同一张记忆调度快照执行归档或恢复。
  Future<SavedWord?> getByWord(String word) =>
      (select(savedWords)..where((t) => t.word.equals(word))).getSingleOrNull();

  /// 获取指定音频关联的未删除收藏单词（按来源句时间升序）
  ///
  /// 用于学习材料导出 PDF 时将收藏词归到所属句子。
  /// audioItemId 指向「最新一次收藏来源」（MVP 单来源设计），
  /// 即导出的是当前归属该音频的收藏词。
  Future<List<SavedWord>> getByAudioId(String audioItemId) {
    return (select(savedWords)
          ..where(
            (t) => t.audioItemId.equals(audioItemId) & t.deletedAt.isNull(),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.sentenceStartMs)]))
        .get();
  }

  /// 保存单词（冲突时更新来源信息和更新时间）
  ///
  /// [word] 必须是小写 lemmatized 形式。
  /// [audioItemId]、[sentenceText] 与来源句起止时间为可选来源信息。
  Future<void> saveWord({
    required String word,
    String? audioItemId,
    String? sentenceText,
    int? sentenceStartMs,
    int? sentenceEndMs,
  }) {
    final now = DateTime.now();
    return into(savedWords).insert(
      SavedWordsCompanion(
        word: Value(word),
        memorySubjectId: Value(const Uuid().v4()),
        audioItemId: Value(audioItemId),
        sentenceText: Value(sentenceText),
        sentenceStartMs: Value(sentenceStartMs),
        sentenceEndMs: Value(sentenceEndMs),
        createdAt: Value(now),
        updatedAt: Value(now),
      ),
      onConflict: DoUpdate(
        (old) => SavedWordsCompanion(
          audioItemId: Value(audioItemId),
          sentenceText: Value(sentenceText),
          sentenceStartMs: Value(sentenceStartMs),
          sentenceEndMs: Value(sentenceEndMs),
          updatedAt: Value(now),
          deletedAt: const Value(null),
        ),
        target: [savedWords.word],
      ),
    );
  }

  /// 更新显示文本；唯一键 [word] 不变，正文标记、去重与复习进度不受影响。
  Future<void> updateDisplayText(String word, String displayText) =>
      (update(savedWords)..where((t) => t.word.equals(word))).write(
        SavedWordsCompanion(
          displayText: Value(displayText),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// 移除收藏单词（软删除，设置 deletedAt）
  Future<void> removeWord(String word) {
    return (update(savedWords)..where((t) => t.word.equals(word))).write(
      SavedWordsCompanion(deletedAt: Value(DateTime.now())),
    );
  }

  /// 查询单词是否已收藏
  Future<bool> isWordSaved(String word) async {
    final row =
        await (select(savedWords)
              ..where((t) => t.word.equals(word) & t.deletedAt.isNull())
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  /// 清除指定音频关联的上下文信息（音频删除时调用）
  ///
  /// 将 sentenceText 置 NULL，保留单词本身。
  /// audioItemId 由 FK SET NULL 自动处理，此方法处理非外键字段。
  /// 注意：sentenceStartMs/sentenceEndMs 保留不清除，确保删除字幕后仍可播放。
  Future<void> clearContextForAudio(String audioItemId) {
    return clearContextForAudios({audioItemId});
  }

  /// 批量清除多个音频关联的上下文信息。
  ///
  /// 必须在删除 `audio_items` 前执行；否则 FK SET NULL 后将无法再按
  /// audioItemId 定位这些冗余上下文字段。
  Future<int> clearContextForAudios(Set<String> audioItemIds) {
    if (audioItemIds.isEmpty) return Future.value(0);
    return (update(savedWords)..where((t) => t.audioItemId.isIn(audioItemIds)))
        .write(const SavedWordsCompanion(sentenceText: Value(null)));
  }

  /// 字幕替换后，把来源为该音频的收藏词（含回收站）的来源句改写为当前字幕中
  /// 对应那一句的文字与区间；定位不到（来源句已删除）的保持原样。
  ///
  /// 只依据收藏自身的来源句区间，重复执行结果不变。返回改写的条数。
  Future<int> relinkSourceSentences(
    String audioItemId,
    List<Sentence> sentences,
  ) async {
    final rows = await (select(
      savedWords,
    )..where((t) => t.audioItemId.equals(audioItemId))).get();
    final now = DateTime.now();
    var relinked = 0;
    await batch((batch) {
      for (final row in rows) {
        final index = resolveVocabularySourceSentenceIndex(
          SourceSentenceAnchor.fromMilliseconds(
            startMs: row.sentenceStartMs,
            endMs: row.sentenceEndMs,
          ),
          sentences,
          row.word,
        );
        if (index == null) continue;
        final target = sentences[index];
        final startMs = target.startTime.inMilliseconds;
        final endMs = target.endTime.inMilliseconds;
        if (row.sentenceText == target.text &&
            row.sentenceStartMs == startMs &&
            row.sentenceEndMs == endMs) {
          continue;
        }
        batch.update(
          savedWords,
          SavedWordsCompanion(
            sentenceText: Value(target.text),
            sentenceStartMs: Value(startMs),
            sentenceEndMs: Value(endMs),
            updatedAt: Value(now),
          ),
          where: (t) => t.id.equals(row.id),
        );
        relinked++;
      }
    });
    return relinked;
  }

  /// 更新 Flashcard 练习统计
  ///
  /// 每次翻转到背面时调用：practiceCount +1，totalStudyMs 累加，
  /// viewedBack 置 true，更新 lastPracticedAt。
  /// [studyMs] 会被截断到 60000ms 防止挂机污染。
  Future<void> updatePracticeStats({
    required String word,
    required int studyMs,
  }) async {
    final clampedMs = studyMs.clamp(0, 60000);
    await customStatement(
      '''
      UPDATE saved_words
      SET practice_count = practice_count + 1,
          total_study_ms = total_study_ms + ?,
          viewed_back = 1,
          last_practiced_at = ?,
          updated_at = ?
      WHERE word = ? AND deleted_at IS NULL
    ''',
      [
        clampedMs,
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        word,
      ],
    );
    // customStatement 不会自动通知 stream watcher，手动触发
    attachedDatabase.notifyUpdates({
      TableUpdate.onTable(savedWords, kind: UpdateKind.update),
    });
  }

  /// 监听所有未删除的收藏单词（按指定排序）
  ///
  /// 用于 Flashcard 功能，支持多种排序方式。
  Stream<List<SavedWord>> watchAllSorted({required OrderingMode timeOrder}) {
    return (select(savedWords)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm(expression: t.createdAt, mode: timeOrder),
          ]))
        .watch();
  }

  /// 监听所有已收藏单词的 key 集合（用于正文收藏词标记）
  ///
  /// key 即 `word` 字段（小写 lemma 形式，可能含多词词组）。
  /// 只查 word 一列（Set 无序，不需 orderBy）；内容级去重——练习统计等
  /// 与 key 无关的表写入不会向下游重发相同集合。
  Stream<Set<String>> watchSavedWordTexts() {
    final query = selectOnly(savedWords)
      ..addColumns([savedWords.word])
      ..where(savedWords.deletedAt.isNull());
    return query
        .watch()
        .map(
          (rows) => rows
              .map((r) => r.read(savedWords.word))
              .whereType<String>()
              .toSet(),
        )
        .distinct(const SetEquality<String>().equals);
  }

  /// 流式监听单词的未删除收藏行（含来源句信息），未收藏时为 null。
  Stream<SavedWord?> watchActiveByWord(String word) {
    return (select(savedWords)
          ..where((t) => t.word.equals(word) & t.deletedAt.isNull())
          ..limit(1))
        .watchSingleOrNull();
  }

  /// 流式监听单词是否已收藏
  Stream<bool> watchIsWordSaved(String word) {
    return (select(savedWords)
          ..where((t) => t.word.equals(word) & t.deletedAt.isNull())
          ..limit(1))
        .watchSingleOrNull()
        .map((row) => row != null);
  }

  /// 获取所有已软删除的单词
  ///
  /// 用于回收站弹窗展示。
  Future<List<SavedWord>> getDeletedWords({
    required RecycleBinSortMode sortMode,
  }) {
    return (select(savedWords)
          ..where((t) => t.deletedAt.isNotNull())
          ..orderBy([
            (t) => _buildDeletedOrdering(t, sortMode),
            (t) => OrderingTerm.desc(t.id),
          ]))
        .get();
  }

  /// 恢复已软删除的单词（清除 deletedAt）
  Future<void> restoreWord(String word) {
    return (update(savedWords)..where((t) => t.word.equals(word))).write(
      SavedWordsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// 永久删除单个已软删除的单词
  Future<void> permanentlyDeleteWord(String word) {
    return (delete(
      savedWords,
    )..where((t) => t.word.equals(word) & t.deletedAt.isNotNull())).go();
  }

  /// 永久删除所有已软删除的单词（清空回收站）
  Future<void> permanentlyDeleteAllDeleted() {
    return (delete(savedWords)..where((t) => t.deletedAt.isNotNull())).go();
  }

  /// 构建回收站排序条件
  OrderingTerm _buildDeletedOrdering(
    $SavedWordsTable t,
    RecycleBinSortMode sortMode,
  ) {
    return switch (sortMode) {
      RecycleBinSortMode.timeDesc => OrderingTerm.desc(t.deletedAt),
      RecycleBinSortMode.timeAsc => OrderingTerm.asc(t.deletedAt),
      RecycleBinSortMode.alphaAsc => OrderingTerm.asc(t.word),
      RecycleBinSortMode.alphaDesc => OrderingTerm.desc(t.word),
    };
  }
}
