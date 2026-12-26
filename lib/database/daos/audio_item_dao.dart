import 'package:drift/drift.dart';

import '../../services/app_logger.dart';
import '../app_database.dart';
import '../tables/audio_items.dart';

part 'audio_item_dao.g.dart';

/// 音频元数据 DAO
/// 提供音频项的 CRUD 操作
/// 未删除音频的来源信息（名称 + 路径，媒体类型由路径扩展名判定）
typedef ActiveAudioSource = ({String name, String? audioPath});

@DriftAccessor(tables: [AudioItems])
class AudioItemDao extends DatabaseAccessor<AppDatabase>
    with _$AudioItemDaoMixin {
  AudioItemDao(super.db);

  /// 获取所有未删除的音频项
  Future<List<AudioItem>> getAllActive() {
    return (select(audioItems)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPinned),
            (t) => OrderingTerm.desc(t.addedDate),
          ]))
        .get();
  }

  /// 监听所有未删除的音频项
  Stream<List<AudioItem>> watchAllActive() {
    return (select(audioItems)
          ..where((t) => t.deletedAt.isNull())
          ..orderBy([
            (t) => OrderingTerm.desc(t.isPinned),
            (t) => OrderingTerm.desc(t.addedDate),
          ]))
        .watch();
  }

  /// 根据 ID 获取音频项
  Future<AudioItem?> getById(String id) {
    return (select(
      audioItems,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
  }

  /// 批量获取未软删除音频的来源信息（audioItemId → 名称与路径）
  ///
  /// 已删除或不存在的 ID 不在结果中，调用方据此显示「未知来源」。
  /// 媒体类型由调用方按 audioPath 判定，DAO 只返回数据。
  Future<Map<String, ActiveAudioSource>> getActiveSourcesByIds(
    Iterable<String> ids,
  ) async {
    final idList = ids.toList();
    if (idList.isEmpty) return {};
    final rows = await (select(
      audioItems,
    )..where((t) => t.id.isIn(idList) & t.deletedAt.isNull())).get();
    return {
      for (final row in rows)
        row.id: (name: row.name, audioPath: row.audioPath),
    };
  }

  /// 根据社区合集中的 remoteAudioId 反查本地行。
  ///
  /// 同步时用于判断"远端新增音频在本地是否已存在"；忽略软删除行，避免复用
  /// 已从本地移除的条目。
  Future<AudioItem?> getByRemoteAudioId(String remoteAudioId) {
    return (select(audioItems)
          ..where(
            (t) => t.remoteAudioId.equals(remoteAudioId) & t.deletedAt.isNull(),
          )
          ..limit(1))
        .getSingleOrNull();
  }

  /// 插入或更新音频项
  Future<void> upsert(AudioItemsCompanion entry) {
    return into(audioItems).insertOnConflictUpdate(entry);
  }

  /// 批量插入或更新音频项。
  ///
  /// 用 `insertOnConflictUpdate`（INSERT … ON CONFLICT DO UPDATE）语义：已存在行
  /// 只更新 companion 中显式携带的列，**不触碰** companion 未包含的大字段
  /// （`transcript_srt` / `word_timestamps_json`）。
  ///
  /// 不能用 `InsertMode.insertOrReplace`——它在 SQLite 是整行 DELETE+INSERT，会把
  /// 模型层不携带的大字段重置为 NULL，导致"句数词数还在但字幕内容丢失"。
  Future<void> batchInsert(List<AudioItemsCompanion> entries) async {
    await batch((b) {
      for (final entry in entries) {
        b.insert(audioItems, entry, onConflict: DoUpdate((_) => entry));
      }
    });
  }

  /// 彻底删除音频及其全部收藏（句子、单词、意群，含回收站），并归档收藏的复习快照。
  Future<void> hardDeleteManyWithLearningCleanup(Set<String> ids) async {
    if (ids.isEmpty) return;
    final stopwatch = Stopwatch()..start();
    await transaction(() async {
      // 归档依赖收藏行定位复习快照，必须先于删除收藏。
      final archivedAt = DateTime.now().toUtc();
      final reviewDao = attachedDatabase.favoriteReviewDao;
      final schedules =
          await reviewDao.archiveSentenceSchedulesForAudios(
            ids,
            archivedAt: archivedAt,
          ) +
          await reviewDao.archiveVocabularySchedulesForAudios(
            ids,
            archivedAt: archivedAt,
          );
      final words = await attachedDatabase.savedWordDao.deleteForAudios(ids);
      final groups = await attachedDatabase.savedSenseGroupDao.deleteForAudios(
        ids,
      );
      await hardDeleteMany(ids);
      AppLogger.log(
        'AudioItemDao',
        '事务内已执行音频学习数据清理 event=audio_learning_cleanup_applied '
            'targetAudios=${ids.length} words=$words senseGroups=$groups '
            'archivedSchedules=$schedules elapsedMs=${stopwatch.elapsedMilliseconds}',
      );
    });
  }

  /// 批量硬删除音频项。
  ///
  /// 用于 Podcast 退订等大批量清理场景。调用方负责磁盘文件和非 FK
  /// 上下文字段清理；本方法只删除 `audio_items` 行，并交给数据库级联清理子表。
  Future<void> hardDeleteMany(Set<String> ids) {
    if (ids.isEmpty) return Future.value();
    return (delete(audioItems)..where((t) => t.id.isIn(ids))).go();
  }

  /// 软删除音频项
  Future<void> softDelete(String id) {
    final now = DateTime.now();
    return (update(audioItems)..where((t) => t.id.equals(id))).write(
      AudioItemsCompanion(
        deletedAt: Value(now),
        updatedAt: Value(now),
        syncStatus: Value(2), // pendingDelete
      ),
    );
  }

  /// 硬删除音频项（真正从数据库移除）
  Future<void> hardDelete(String id) {
    return hardDeleteMany({id});
  }

  /// 获取指定音频的词级时间戳 JSON
  ///
  /// 独立查询，避免列表加载时读取大 JSON 字段。
  Future<String?> getWordTimestamps(String audioItemId) async {
    final query = select(audioItems)..where((t) => t.id.equals(audioItemId));
    final row = await query.getSingleOrNull();
    return row?.wordTimestampsJson;
  }

  /// 更新词级时间戳（独立更新，不影响其他字段）
  Future<void> updateWordTimestamps(String audioItemId, String? json) {
    return (update(audioItems)..where((t) => t.id.equals(audioItemId))).write(
      AudioItemsCompanion(wordTimestampsJson: Value(json)),
    );
  }

  /// 清除下载态：丢弃本地音频文件对应的派生元数据，把 item 还原为「未下载」。
  ///
  /// 用于社区/播客音频「删除音频」：仅回收本地音频文件占用，item 与字幕保留，
  /// 需要时可重新下载。清空的列都是「由被删音频文件派生、离开文件即失去意义」的：
  /// - [audioPath]：下载就绪的单一真实来源，置空即让列表重现下载按钮
  /// - [audioContentStatus]：文件内容有效性检测结果，重下后由 checkAudioContent 重测
  /// - [originalAudioSha256]：转码前原始文件指纹，文件已删；社区不用、播客/导入重下重算
  ///
  /// [keepAudioSha256] 为 true 时保留 [audioSha256]：社区音频的该指纹由 enroll 写入，
  /// 是重新下载时定位社区文件的稳定标识，清掉会导致重下
  /// 报错；播客/导入音频的指纹由本地文件派生，清空后由重下重算。
  ///
  /// **不触碰字幕 / 学习进度 / 时长**（字幕单独管理；时长在未下载态仍需在列表展示）。
  Future<void> clearDownloadState(
    String audioItemId, {
    required bool keepAudioSha256,
  }) {
    return (update(audioItems)..where((t) => t.id.equals(audioItemId))).write(
      AudioItemsCompanion(
        audioPath: const Value(null),
        audioContentStatus: const Value(null),
        originalAudioSha256: const Value(null),
        audioSha256: keepAudioSha256 ? const Value.absent() : const Value(null),
      ),
    );
  }

  /// 获取指定音频的字幕内容（完整 SRT 文本）。
  ///
  /// 独立查询，避免列表加载时读取大字段。
  Future<String?> getTranscriptSrt(String audioItemId) async {
    final query = select(audioItems)..where((t) => t.id.equals(audioItemId));
    final row = await query.getSingleOrNull();
    return row?.transcriptSrt;
  }

  /// 更新字幕内容（独立更新，不影响其他字段）。
  Future<void> updateTranscriptSrt(String audioItemId, String? srt) {
    return (update(audioItems)..where((t) => t.id.equals(audioItemId))).write(
      AudioItemsCompanion(transcriptSrt: Value(srt)),
    );
  }

  /// 查询需要 backfill 字幕内容的行：有遗留文件路径但 transcript_srt 列为空。
  ///
  /// 启动时全量 backfill 用，从这些行的 [transcriptPath] 文件读入 SRT。
  /// 列填满后返回空，后续启动为 no-op。
  Future<List<AudioItem>> getRowsNeedingSrtBackfill() {
    return (select(audioItems)..where(
          (t) =>
              t.transcriptSrt.isNull() &
              t.transcriptPath.isNotNull() &
              t.transcriptPath.isNotValue(''),
        ))
        .get();
  }

  /// 取所有行（含软删）的音频/字幕文件相对路径集合。
  ///
  /// 用于「清空缓存」时构造孤儿文件清扫的白名单：磁盘上不在此集合中的
  /// 文件即为孤儿。**不过滤 deletedAt**——软删行在硬删前仍持有其文件，
  /// 不能当作孤儿删除。空字符串/null 路径自动忽略。
  Future<Set<String>> getAllReferencedRelPaths() async {
    final rows = await (selectOnly(
      audioItems,
    )..addColumns([audioItems.audioPath, audioItems.transcriptPath])).get();
    final paths = <String>{};
    for (final row in rows) {
      final audioPath = row.read(audioItems.audioPath);
      if (audioPath != null && audioPath.isNotEmpty) paths.add(audioPath);
      final transcriptPath = row.read(audioItems.transcriptPath);
      if (transcriptPath != null && transcriptPath.isNotEmpty) {
        paths.add(transcriptPath);
      }
    }
    return paths;
  }

  /// 原子保存字幕内容：SRT + 词级时间戳，单事务写入两个大字段。
  ///
  /// 供 AI 转录、编辑保存等「字幕内容整体落库」场景使用，避免分两次写入中途崩溃
  /// 出现 SRT 与词级时间戳不一致。[wordTimestampsJson] 为 null 表示同时清空词级
  /// 时间戳（如编辑后无词级数据）。句/词计数、来源、路径等模型列由
  /// `audioLibraryProvider.updateAudioItem` 单独写入（与本方法列不相交）。
  Future<void> saveTranscriptContent(
    String audioItemId, {
    required String srt,
    required String? wordTimestampsJson,
  }) {
    return transaction(() async {
      await (update(audioItems)..where((t) => t.id.equals(audioItemId))).write(
        AudioItemsCompanion(
          transcriptSrt: Value(srt),
          wordTimestampsJson: Value(wordTimestampsJson),
        ),
      );
    });
  }
}
