import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../database/app_database.dart';
import '../../../services/app_logger.dart';
import '../../cloud_drive/cloud_item_ref.dart';
import '../domain/favorite_sync_model.dart';
import '../domain/sync_local_state.dart';
import 'cloud_drive_item_resolver.dart';
import 'podcast_subscription_repository.dart';

const _logTag = 'UserSyncFavorites';

/// 投影一条权威收藏的结果。
enum FavoriteProjectionOutcome { applied, unchanged, removed, pending }

/// 一条收藏投影的结果。
///
/// [scheduleChange] 是需要同步记忆调度的变化，只是提示：调用方在同步事务提交之后，
/// 会以本机数据为准重新判断（见 favorite_schedule_sync.dart），因此回滚的事务不会留下调度写入。
class FavoriteProjection {
  const FavoriteProjection({required this.outcome, this.scheduleChange});

  final FavoriteProjectionOutcome outcome;
  final FavoriteScheduleChange? scheduleChange;

  bool get changesLocalData =>
      outcome == FavoriteProjectionOutcome.applied ||
      outcome == FavoriteProjectionOutcome.removed;
}

/// 需要同步记忆调度快照的本机收藏变化。
class FavoriteScheduleChange {
  const FavoriteScheduleChange({
    required this.entityType,
    required this.memorySubjectId,
    required this.active,
  });

  final String entityType;
  final String memorySubjectId;

  /// true 表示应确保调度为 active；false 表示应归档。
  final bool active;
}

/// 本机一条可同步的收藏，用于首次选择与对账。
class FavoriteLocalItem {
  const FavoriteLocalItem({
    required this.entityType,
    required this.naturalKey,
    required this.data,
  });

  final String entityType;
  final String naturalKey;
  final Map<String, Object?> data;
}

/// 收藏同步的本机读写。只访问传入的 [AppDatabase]，不发起网络请求。
///
/// 写入方法在调用方的事务中执行，事务边界由调用方负责。冲突规则（后写入者胜出、待挂载）
/// 在 [projectRecord] 的各分支中显式写出，不在数据映射中隐藏。
class FavoriteSyncRepository {
  FavoriteSyncRepository({
    required AppDatabase database,
    DateTime Function()? now,
    String Function()? createMemorySubjectId,
  }) : _db = database,
       _cloudItems = CloudDriveItemResolver(database),
       _now = now ?? DateTime.now,
       _createMemorySubjectId = createMemorySubjectId ?? const Uuid().v4;

  final AppDatabase _db;
  final CloudDriveItemResolver _cloudItems;
  final DateTime Function() _now;
  final String Function() _createMemorySubjectId;

  /// 单条音频的远端身份。没有稳定身份（如本地导入）时返回 null。
  Future<FavoriteAudioIdentity?> identityOfAudio(String audioItemId) async {
    final identities = await identitiesByAudioId(audioItemId: audioItemId);
    return identities[audioItemId];
  }

  /// 远端身份对应的本机音频 ID；音频尚未到达本机时返回 null（待挂载）。
  Future<String?> localAudioIdOf(FavoriteAudioIdentity identity) {
    return switch (identity) {
      CommunityAudioIdentity(:final remoteAudioId) => _communityAudioId(
        remoteAudioId,
      ),
      PodcastAudioIdentity() => _podcastAudioId(identity),
      CloudDriveAudioIdentity() => _cloudItems.localIdOf(identity),
    };
  }

  /// 补投影待挂载记录时使用：网盘合集已在本机而文件未列出时先写入占位条目。
  ///
  /// 占位条目与该文件的收藏在同一事务写入，避免只留下没有收藏的占位条目。
  Future<String?> ensureLocalAudio(FavoriteAudioIdentity identity) =>
      switch (identity) {
        CloudDriveAudioIdentity() => _cloudItems.ensureItem(identity),
        CommunityAudioIdentity() ||
        PodcastAudioIdentity() => localAudioIdOf(identity),
      };

  /// 来源为这些音频的全部收藏（含回收站）的同步键，按实体类型分组。
  /// 收藏随音频一起删除，删除前据此入队云端删除。
  Future<Map<String, List<String>>> favoriteKeysOfAudios(
    Set<String> audioItemIds,
  ) async {
    if (audioItemIds.isEmpty) return const {};
    final sentences =
        await (_db.select(_db.bookmarks)..where(
              (row) =>
                  row.audioItemId.isIn(audioItemIds) &
                  row.memorySubjectId.isNotNull(),
            ))
            .get();
    final words = await (_db.select(
      _db.savedWords,
    )..where((row) => row.audioItemId.isIn(audioItemIds))).get();
    final senseGroups = await (_db.select(
      _db.savedSenseGroups,
    )..where((row) => row.audioItemId.isIn(audioItemIds))).get();
    return {
      favoriteSentenceEntityType: [
        for (final row in sentences)
          if (row.memorySubjectId case final subjectId?
              when subjectId.isNotEmpty)
            subjectId,
      ],
      favoriteWordEntityType: [for (final row in words) row.word],
      favoriteSenseGroupEntityType: [
        for (final row in senseGroups) row.phraseText,
      ],
    };
  }

  Future<Bookmark?> bookmarkByMemorySubjectId(String memorySubjectId) =>
      (_db.select(_db.bookmarks)
            ..where((row) => row.memorySubjectId.equals(memorySubjectId))
            ..limit(1))
          .getSingleOrNull();

  Future<SavedWord?> savedWordByKey(String word) => (_db.select(
    _db.savedWords,
  )..where((row) => row.word.equals(word))).getSingleOrNull();

  Future<SavedSenseGroup?> senseGroupByKey(String phraseText) => (_db.select(
    _db.savedSenseGroups,
  )..where((row) => row.phraseText.equals(phraseText))).getSingleOrNull();

  /// 收藏句的同步数据；缺少记忆主体或音频身份时返回 null（仅本机）。数据无效时抛出 [FormatException]。
  Future<FavoriteSentenceData?> sentenceDataOf(Bookmark row) async =>
      _sentenceDataFrom(row, await identityOfAudio(row.audioItemId));

  /// 收藏词的同步数据。词本身总是可同步；句子上下文只在来源音频可同步时上传。
  /// 收藏词的同步数据。没有可同步的音频来源（本地导入或无来源）时返回 null，收藏只留本机。
  Future<FavoriteWordData?> wordDataOf(SavedWord row) async {
    final audioItemId = row.audioItemId;
    if (audioItemId == null) {
      return null;
    }
    final identity = await identityOfAudio(audioItemId);
    return identity == null ? null : _wordDataFrom(row, identity);
  }

  /// 收藏意群的同步数据，规则同收藏词。
  /// 收藏意群的同步数据，规则同收藏词。
  Future<FavoriteSenseGroupData?> senseGroupDataOf(SavedSenseGroup row) async {
    final audioItemId = row.audioItemId;
    if (audioItemId == null) {
      return null;
    }
    final identity = await identityOfAudio(audioItemId);
    return identity == null ? null : _senseGroupDataFrom(row, identity);
  }

  /// 投影一条权威收藏。音频尚未到达时返回 [FavoriteProjectionOutcome.pending]。
  Future<FavoriteProjection> projectRecord(
    SyncAuthoritativeRecord record,
  ) async {
    return switch (record.entityType) {
      favoriteSentenceEntityType =>
        record.deleted
            ? _removeSentence(record.naturalKey)
            : _applySentence(FavoriteSentenceData.decode(record.data)),
      favoriteWordEntityType =>
        record.deleted
            ? _removeWord(record.naturalKey)
            : _applyWord(FavoriteWordData.decode(record.data)),
      favoriteSenseGroupEntityType =>
        record.deleted
            ? _removeSenseGroup(record.naturalKey)
            : _applySenseGroup(FavoriteSenseGroupData.decode(record.data)),
      _ => throw const FormatException('未知收藏实体类型'),
    };
  }

  /// 批量投影权威收藏，返回与输入一一对应的结果。
  Future<List<FavoriteProjection>> projectRecords(
    List<SyncAuthoritativeRecord> records,
  ) async {
    final projections = <FavoriteProjection>[];
    for (final record in records) {
      projections.add(await projectRecord(record));
    }
    return projections;
  }

  /// 音频到达后补投影：云端有效、本机行缺失且音频已可用的收藏（待挂载）在这里投影。
  ///
  /// 收藏可能先于音频到达，投影时只能挂起；音频到达后由同步循环调用本方法补投影。
  Future<List<FavoriteProjection>> reprojectPending(
    List<SyncAuthoritativeRecord> records,
  ) async {
    final projections = <FavoriteProjection>[];
    for (final record in records) {
      if (record.deleted || await hasLocalRow(record)) {
        continue;
      }
      if (await ensureLocalAudio(_audioOf(record)) == null) {
        continue;
      }
      projections.add(await projectRecord(record));
    }
    return projections;
  }

  /// 从本地字幕补全收藏的句子文字。云端不保存文字，文字由本机按时间区间取得。
  ///
  /// 只改本机行，不产生同步变更；返回改动的行数。
  Future<int> backfillTexts() async {
    final audioItemIds = <String>{};
    final bookmarks =
        await (_db.select(_db.bookmarks)..where(
              (row) => row.deletedAt.isNull() & row.sentenceText.equals(''),
            ))
            .get();
    audioItemIds.addAll(bookmarks.map((row) => row.audioItemId));
    final words =
        await (_db.select(_db.savedWords)..where(
              (row) =>
                  row.deletedAt.isNull() &
                  row.sentenceText.isNull() &
                  row.audioItemId.isNotNull() &
                  row.sentenceStartMs.isNotNull(),
            ))
            .get();
    audioItemIds.addAll(
      words.map((row) => row.audioItemId).whereType<String>(),
    );
    final senses =
        await (_db.select(_db.savedSenseGroups)..where(
              (row) =>
                  row.deletedAt.isNull() &
                  row.sentenceText.isNull() &
                  row.audioItemId.isNotNull() &
                  row.sentenceStartMs.isNotNull(),
            ))
            .get();
    audioItemIds.addAll(
      senses.map((row) => row.audioItemId).whereType<String>(),
    );

    var changed = 0;
    for (final audioItemId in audioItemIds) {
      final sentences = await _db.bookmarkDao.loadCurrentSentences(audioItemId);
      if (sentences.isEmpty) {
        continue;
      }
      // 复用字幕换算的定位规则：按时间区间找到对应句子，并写入文字与区间。
      changed += await _db.bookmarkDao.relinkToSentences(
        audioItemId,
        sentences,
      );
      changed += await _db.savedWordDao.relinkSourceSentences(
        audioItemId,
        sentences,
      );
      changed += await _db.savedSenseGroupDao.relinkSourceSentences(
        audioItemId,
        sentences,
      );
    }
    return changed;
  }

  /// 本机是否有该收藏的行，包括回收站中的。没有行说明尚未投影到本机，不代表用户取消了收藏。
  Future<bool> hasLocalRow(SyncAuthoritativeRecord record) async {
    return switch (record.entityType) {
      favoriteSentenceEntityType =>
        await bookmarkByMemorySubjectId(record.naturalKey) != null,
      favoriteWordEntityType => await savedWordByKey(record.naturalKey) != null,
      favoriteSenseGroupEntityType =>
        await senseGroupByKey(record.naturalKey) != null,
      _ => throw const FormatException('未知收藏实体类型'),
    };
  }

  /// 本机是否把该收藏放进了回收站（软删除）。
  Future<bool> isSoftDeleted(SyncAuthoritativeRecord record) async {
    final key = record.naturalKey;
    final deletedAt = switch (record.entityType) {
      favoriteSentenceEntityType => (await bookmarkByMemorySubjectId(
        key,
      ))?.deletedAt,
      favoriteWordEntityType => (await savedWordByKey(key))?.deletedAt,
      favoriteSenseGroupEntityType => (await senseGroupByKey(key))?.deletedAt,
      _ => throw const FormatException('未知收藏实体类型'),
    };
    return deletedAt != null;
  }

  /// 本机删除未生效（云端仍有效）时恢复本机行。
  Future<FavoriteProjection> restoreLocal(
    String entityType,
    String naturalKey,
  ) {
    return switch (entityType) {
      favoriteSentenceEntityType => _restoreSentence(naturalKey),
      favoriteWordEntityType => _restoreWord(naturalKey),
      favoriteSenseGroupEntityType => _restoreSenseGroup(naturalKey),
      _ => throw const FormatException('未知收藏实体类型'),
    };
  }

  /// 本机是否存在该收藏且未删除。调度同步以此为准，而不是信任同步事务中记录的提示。
  Future<bool> isLiveLocally(String entityType, String memorySubjectId) async {
    switch (entityType) {
      case favoriteSentenceEntityType:
        {
          final row = await bookmarkByMemorySubjectId(memorySubjectId);
          return row != null && row.deletedAt == null;
        }
      case favoriteWordEntityType:
        {
          final row =
              await (_db.select(_db.savedWords)
                    ..where((r) => r.memorySubjectId.equals(memorySubjectId)))
                  .getSingleOrNull();
          return row != null && row.deletedAt == null;
        }
      case favoriteSenseGroupEntityType:
        {
          final row =
              await (_db.select(_db.savedSenseGroups)
                    ..where((r) => r.memorySubjectId.equals(memorySubjectId)))
                  .getSingleOrNull();
          return row != null && row.deletedAt == null;
        }
      default:
        throw const FormatException('未知收藏实体类型');
    }
  }

  /// 本机所有可同步的有效收藏。数据无效的收藏被跳过，并记录原因。
  Future<List<FavoriteLocalItem>> syncableLocalItems() async {
    final identities = await identitiesByAudioId();
    final items = <FavoriteLocalItem>[];

    final bookmarks = await (_db.select(
      _db.bookmarks,
    )..where((row) => row.deletedAt.isNull())).get();
    for (final row in bookmarks) {
      final data = _tryBuild<FavoriteSentenceData>(
        favoriteSentenceEntityType,
        () => _sentenceDataFrom(row, identities[row.audioItemId]),
      );
      if (data != null) {
        items.add(
          FavoriteLocalItem(
            entityType: favoriteSentenceEntityType,
            naturalKey: data.naturalKey,
            data: data.toData(),
          ),
        );
      }
    }

    final words = await (_db.select(
      _db.savedWords,
    )..where((row) => row.deletedAt.isNull())).get();
    for (final row in words) {
      final identity = _identityFor(identities, row.audioItemId);
      if (identity == null) {
        continue; // 没有可同步的音频来源，只留本机。
      }
      final data = _tryBuild<FavoriteWordData>(
        favoriteWordEntityType,
        () => _wordDataFrom(row, identity),
      );
      if (data != null) {
        items.add(
          FavoriteLocalItem(
            entityType: favoriteWordEntityType,
            naturalKey: data.naturalKey,
            data: data.toData(),
          ),
        );
      }
    }

    final senses = await (_db.select(
      _db.savedSenseGroups,
    )..where((row) => row.deletedAt.isNull())).get();
    for (final row in senses) {
      final identity = _identityFor(identities, row.audioItemId);
      if (identity == null) {
        continue; // 没有可同步的音频来源，只留本机。
      }
      final data = _tryBuild<FavoriteSenseGroupData>(
        favoriteSenseGroupEntityType,
        () => _senseGroupDataFrom(row, identity),
      );
      if (data != null) {
        items.add(
          FavoriteLocalItem(
            entityType: favoriteSenseGroupEntityType,
            naturalKey: data.naturalKey,
            data: data.toData(),
          ),
        );
      }
    }
    return items;
  }

  /// 权威收藏的音频是否尚未到达本机（待挂载，而不是本机删除）。
  Future<bool> isPendingAudio(SyncAuthoritativeRecord record) async =>
      await localAudioIdOf(_audioOf(record)) == null;

  static FavoriteAudioIdentity _audioOf(SyncAuthoritativeRecord record) =>
      switch (record.entityType) {
        favoriteSentenceEntityType => FavoriteSentenceData.decode(
          record.data,
        ).audio,
        favoriteWordEntityType => FavoriteWordData.decode(record.data).audio,
        favoriteSenseGroupEntityType => FavoriteSenseGroupData.decode(
          record.data,
        ).audio,
        _ => throw const FormatException('未知收藏实体类型'),
      };

  Future<FavoriteProjection> _applySentence(FavoriteSentenceData data) async {
    final audioItemId = await localAudioIdOf(data.audio);
    if (audioItemId == null) {
      return _pending;
    }
    final now = _now();
    final existing = await bookmarkByMemorySubjectId(data.memorySubjectId);
    if (existing == null) {
      await _db
          .into(_db.bookmarks)
          .insert(
            BookmarksCompanion(
              audioItemId: Value(audioItemId),
              memorySubjectId: Value(data.memorySubjectId),
              sentenceText: Value(data.sentenceText ?? ''),
              startTime: Value(data.startMs / 1000),
              endTime: Value(data.endMs / 1000),
              createdAt: Value(now),
              updatedAt: Value(now),
            ),
          );
    } else {
      // 每轮 Pull 都投影完整基线；内容未变的收藏不写库，避免刷新修改时间和收藏列表。
      final contentChanged =
          existing.audioItemId != audioItemId ||
          existing.startTime != data.startMs / 1000 ||
          existing.endTime != data.endMs / 1000 ||
          (data.sentenceText != null &&
              existing.sentenceText != data.sentenceText);
      if (existing.deletedAt == null && !contentChanged) {
        return _unchanged;
      }
      await (_db.update(
        _db.bookmarks,
      )..where((row) => row.id.equals(existing.id))).write(
        BookmarksCompanion(
          audioItemId: Value(audioItemId),
          startTime: Value(data.startMs / 1000),
          endTime: Value(data.endMs / 1000),
          updatedAt: Value(now),
          deletedAt: const Value(null),
          sentenceText: data.sentenceText == null
              ? const Value.absent()
              : Value(data.sentenceText!),
        ),
      );
    }
    return _stateChanged(
      favoriteSentenceEntityType,
      data.memorySubjectId,
      deleted: false,
    );
  }

  Future<FavoriteProjection> _applyWord(FavoriteWordData data) async {
    final audioItemId = await localAudioIdOf(data.audio);
    if (audioItemId == null) {
      return _pending;
    }
    final existing = await savedWordByKey(data.word);
    if (existing != null) {
      // 后写入者胜出：云端的来源覆盖本机来源，回收站中的记录同时恢复。
      final sourceChanged =
          existing.audioItemId != audioItemId ||
          existing.sentenceStartMs != data.context.startMs ||
          existing.sentenceEndMs != data.context.endMs;
      // 云端没有显示文本表示尚未收到编辑，保留本机文本，由对账补传。
      final displayTextChanged =
          data.displayText != null && existing.displayText != data.displayText;
      if (existing.deletedAt == null &&
          !sourceChanged &&
          !displayTextChanged &&
          !_canFillText(existing.sentenceText, data.sentenceText)) {
        return _unchanged;
      }
      await (_db.update(
        _db.savedWords,
      )..where((r) => r.word.equals(data.word))).write(
        SavedWordsCompanion(
          displayText: Value.absentIfNull(data.displayText),
          audioItemId: Value(audioItemId),
          sentenceStartMs: Value(data.context.startMs),
          sentenceEndMs: Value(data.context.endMs),
          // 来源变化后句子文字失效，由本机字幕重新补全（backfillTexts）。
          sentenceText: _sentenceTextUpdate(data.sentenceText, sourceChanged),
          deletedAt: const Value(null),
          updatedAt: Value(_now()),
        ),
      );
      if (displayTextChanged) {
        _logRemoteDisplayText(favoriteWordEntityType, existing.memorySubjectId);
      }
      return _stateChanged(
        favoriteWordEntityType,
        existing.memorySubjectId,
        deleted: false,
      );
    }
    final memorySubjectId = _createMemorySubjectId();
    final now = _now();
    await _db
        .into(_db.savedWords)
        .insert(
          SavedWordsCompanion(
            word: Value(data.word),
            displayText: Value(data.displayText),
            memorySubjectId: Value(memorySubjectId),
            audioItemId: Value(audioItemId),
            sentenceText: Value(data.sentenceText),
            sentenceStartMs: Value(data.context.startMs),
            sentenceEndMs: Value(data.context.endMs),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    return _stateChanged(
      favoriteWordEntityType,
      memorySubjectId,
      deleted: false,
    );
  }

  Future<FavoriteProjection> _applySenseGroup(
    FavoriteSenseGroupData data,
  ) async {
    final audioItemId = await localAudioIdOf(data.audio);
    if (audioItemId == null) {
      return _pending;
    }
    final existing = await senseGroupByKey(data.phraseText);
    if (existing != null) {
      // 后写入者胜出：云端的内容覆盖本机，回收站中的记录同时恢复。
      final sourceChanged =
          existing.audioItemId != audioItemId ||
          existing.sentenceStartMs != data.context.startMs ||
          existing.sentenceEndMs != data.context.endMs;
      final displayTextChanged = existing.displayText != data.displayText;
      final contentChanged =
          sourceChanged ||
          displayTextChanged ||
          existing.groupStartMs != data.groupStartMs ||
          existing.groupEndMs != data.groupEndMs ||
          _canFillText(existing.sentenceText, data.sentenceText);
      if (existing.deletedAt == null && !contentChanged) {
        return _unchanged;
      }
      await (_db.update(
        _db.savedSenseGroups,
      )..where((r) => r.phraseText.equals(data.phraseText))).write(
        SavedSenseGroupsCompanion(
          displayText: Value(data.displayText),
          audioItemId: Value(audioItemId),
          sentenceStartMs: Value(data.context.startMs),
          sentenceEndMs: Value(data.context.endMs),
          groupStartMs: Value(data.groupStartMs),
          groupEndMs: Value(data.groupEndMs),
          sentenceText: _sentenceTextUpdate(data.sentenceText, sourceChanged),
          deletedAt: const Value(null),
          updatedAt: Value(_now()),
        ),
      );
      if (displayTextChanged) {
        _logRemoteDisplayText(
          favoriteSenseGroupEntityType,
          existing.memorySubjectId,
        );
      }
      return _stateChanged(
        favoriteSenseGroupEntityType,
        existing.memorySubjectId,
        deleted: false,
      );
    }
    final memorySubjectId = _createMemorySubjectId();
    final now = _now();
    await _db
        .into(_db.savedSenseGroups)
        .insert(
          SavedSenseGroupsCompanion(
            phraseText: Value(data.phraseText),
            memorySubjectId: Value(memorySubjectId),
            displayText: Value(data.displayText),
            audioItemId: Value(audioItemId),
            sentenceText: Value(data.sentenceText),
            sentenceStartMs: Value(data.context.startMs),
            sentenceEndMs: Value(data.context.endMs),
            groupStartMs: Value(data.groupStartMs),
            groupEndMs: Value(data.groupEndMs),
            createdAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    return _stateChanged(
      favoriteSenseGroupEntityType,
      memorySubjectId,
      deleted: false,
    );
  }

  /// 远端删除是云端的最终结果：本机仍有效的收藏硬删除（不进入回收箱），并归档记忆调度。
  ///
  /// 两类本机收藏保留：
  /// - 已在回收箱：本机取消收藏上传后，同一删除会随基线投影回来；回收箱由用户自行清空。
  /// - 仅本机（来源不可同步）：重新收藏后不上传，基线里仍是之前的删除，与它无关。
  Future<FavoriteProjection> _removeSentence(String memorySubjectId) async {
    final row = await bookmarkByMemorySubjectId(memorySubjectId);
    if (row == null ||
        row.deletedAt != null ||
        await _isUnsyncableAudio(row.audioItemId)) {
      return _unchanged;
    }
    await (_db.delete(_db.bookmarks)..where((r) => r.id.equals(row.id))).go();
    _logRemoteRemoval(favoriteSentenceEntityType, row.memorySubjectId);
    return _stateChanged(
      favoriteSentenceEntityType,
      memorySubjectId,
      deleted: true,
    );
  }

  Future<FavoriteProjection> _removeWord(String word) async {
    final row = await savedWordByKey(word);
    if (row == null ||
        row.deletedAt != null ||
        _isSavedWithoutSource(row) ||
        await _isUnsyncableAudio(row.audioItemId)) {
      return _unchanged;
    }
    await (_db.delete(_db.savedWords)..where((r) => r.word.equals(word))).go();
    _logRemoteRemoval(favoriteWordEntityType, row.memorySubjectId);
    return _stateChanged(
      favoriteWordEntityType,
      row.memorySubjectId,
      deleted: true,
    );
  }

  Future<FavoriteProjection> _removeSenseGroup(String phraseText) async {
    final row = await senseGroupByKey(phraseText);
    if (row == null ||
        row.deletedAt != null ||
        await _isUnsyncableAudio(row.audioItemId)) {
      return _unchanged;
    }
    await (_db.delete(
      _db.savedSenseGroups,
    )..where((r) => r.phraseText.equals(phraseText))).go();
    _logRemoteRemoval(favoriteSenseGroupEntityType, row.memorySubjectId);
    return _stateChanged(
      favoriteSenseGroupEntityType,
      row.memorySubjectId,
      deleted: true,
    );
  }

  /// 来源音频仍在本机，但没有同步身份（如本地导入）。
  ///
  /// 来源音频已删除（ID 为空，旧版本删除素材时留下）的词汇不算：云端记录仍与它对应，
  /// 继续跟随其它设备取消收藏。
  Future<bool> _isUnsyncableAudio(String? audioItemId) async =>
      audioItemId != null && await identityOfAudio(audioItemId) == null;

  /// 单词收藏时就没有来源（词典页）。来源音频被删除的单词会保留来源句区间，据此区分；
  /// 意群收藏时必须有来源音频，不存在这种情况。
  bool _isSavedWithoutSource(SavedWord row) =>
      row.audioItemId == null && row.sentenceStartMs == null;

  /// 只记录主体编号，不记录用户编辑的文本。
  void _logRemoteDisplayText(String entityType, String? memorySubjectId) {
    AppLogger.log(
      _logTag,
      '已应用远端显示文本 event=favorite_display_text_applied '
      'entityType=$entityType subjectId=$memorySubjectId',
    );
  }

  void _logRemoteRemoval(String entityType, String? memorySubjectId) {
    AppLogger.log(
      _logTag,
      '远端删除已移除本机收藏 event=favorite_removed_by_remote '
      'entityType=$entityType subjectId=$memorySubjectId',
    );
  }

  /// 恢复本机回收箱中的收藏（本机删除未生效或云端重新收藏时使用）。
  Future<FavoriteProjection> _restoreSentence(String memorySubjectId) async {
    final row = await bookmarkByMemorySubjectId(memorySubjectId);
    if (row == null || row.deletedAt == null) {
      return _unchanged;
    }
    await (_db.update(_db.bookmarks)..where((r) => r.id.equals(row.id))).write(
      BookmarksCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(_now()),
      ),
    );
    return _stateChanged(
      favoriteSentenceEntityType,
      memorySubjectId,
      deleted: false,
    );
  }

  Future<FavoriteProjection> _restoreWord(String word) async {
    final row = await savedWordByKey(word);
    if (row == null || row.deletedAt == null) {
      return _unchanged;
    }
    await (_db.update(_db.savedWords)..where((r) => r.word.equals(word))).write(
      SavedWordsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(_now()),
      ),
    );
    return _stateChanged(
      favoriteWordEntityType,
      row.memorySubjectId,
      deleted: false,
    );
  }

  Future<FavoriteProjection> _restoreSenseGroup(String phraseText) async {
    final row = await senseGroupByKey(phraseText);
    if (row == null || row.deletedAt == null) {
      return _unchanged;
    }
    await (_db.update(
      _db.savedSenseGroups,
    )..where((r) => r.phraseText.equals(phraseText))).write(
      SavedSenseGroupsCompanion(
        deletedAt: const Value(null),
        updatedAt: Value(_now()),
      ),
    );
    return _stateChanged(
      favoriteSenseGroupEntityType,
      row.memorySubjectId,
      deleted: false,
    );
  }

  Future<String?> _communityAudioId(String remoteAudioId) async {
    final row =
        await (_db.select(_db.audioItems)
              ..where((row) => row.remoteAudioId.equals(remoteAudioId))
              ..limit(1))
            .getSingleOrNull();
    return row?.id;
  }

  Future<String?> _podcastAudioId(PodcastAudioIdentity identity) async {
    final candidates =
        await (_db.select(_db.audioItems)..where(
              (row) => row.podcastEpisodeGuid.equals(identity.episodeGuid),
            ))
            .get();
    for (final candidate in candidates) {
      final candidateIdentity = (await identitiesByAudioId(
        audioItemId: candidate.id,
      ))[candidate.id];
      if (candidateIdentity == identity) {
        return candidate.id;
      }
    }
    return null;
  }

  /// 本机音频的远端身份，按音频 ID 索引。只包含有稳定身份的音频。
  Future<Map<String, FavoriteAudioIdentity>> identitiesByAudioId({
    String? audioItemId,
  }) async {
    final audios = _db.audioItems;
    Expression<bool> condition =
        audios.remoteAudioId.isNotNull() |
        audios.podcastEpisodeGuid.isNotNull();
    if (audioItemId != null) {
      condition = condition & audios.id.equals(audioItemId);
    }
    final rows = await (_db.select(audios)..where((_) => condition)).get();
    final podcastKeys = await _podcastKeysByAudioId(audioItemId: audioItemId);
    final cloudKeys = await _cloudItems.folderKeysByAudioId(
      audioItemId: audioItemId,
    );
    final identities = <String, FavoriteAudioIdentity>{};
    for (final row in rows) {
      final identity = _identityOf(
        row,
        podcastKey: podcastKeys[row.id],
        cloudFolderKey: cloudKeys[row.id],
      );
      if (identity != null) {
        identities[row.id] = identity;
      }
    }
    return identities;
  }

  /// 播客单集所在合集的同步键，按音频 ID 索引；同一音频取第一个有效合集。
  Future<Map<String, String>> _podcastKeysByAudioId({
    String? audioItemId,
  }) async {
    final query = _db.select(_db.collectionAudioItems).join([
      innerJoin(
        _db.collections,
        _db.collections.id.equalsExp(_db.collectionAudioItems.collectionId),
      ),
    ]);
    Expression<bool> condition = _db.collections.source.equals('podcast');
    if (audioItemId != null) {
      condition =
          condition & _db.collectionAudioItems.audioItemId.equals(audioItemId);
    }
    query.where(condition);
    final keys = <String, String>{};
    for (final row in await query.get()) {
      final key = PodcastSubscriptionRepository.keyOf(
        row.readTable(_db.collections),
      )?.value;
      final audioId = row.readTable(_db.collectionAudioItems).audioItemId;
      if (key != null) {
        keys.putIfAbsent(audioId, () => key);
      }
    }
    return keys;
  }

  /// 身份无效（如播客键超过长度上限）时按仅本机处理，并记录原因，而不是静默忽略。
  FavoriteAudioIdentity? _identityOf(
    AudioItem row, {
    required String? podcastKey,
    required String? cloudFolderKey,
  }) {
    final remoteAudioId = row.remoteAudioId;
    final episodeGuid = row.podcastEpisodeGuid;
    try {
      if (remoteAudioId != null) {
        return CommunityAudioIdentity(remoteAudioId);
      }
      if (episodeGuid != null && podcastKey != null) {
        return PodcastAudioIdentity(
          podcastKey: podcastKey,
          episodeGuid: episodeGuid,
        );
      }
      final cloudItem = CloudItemRef.tryParse(episodeGuid);
      if (cloudItem != null && cloudFolderKey != null) {
        return CloudDriveAudioIdentity(
          folderKey: cloudFolderKey,
          fileId: cloudItem.fileId,
          fileName: row.name,
        );
      }
      return null;
    } on FormatException catch (error) {
      AppLogger.log(
        _logTag,
        'event=favorite_local_only reason=invalid-audio-identity errorType=${error.runtimeType}',
      );
      return null;
    }
  }

  FavoriteAudioIdentity? _identityFor(
    Map<String, FavoriteAudioIdentity> identities,
    String? audioItemId,
  ) => audioItemId == null ? null : identities[audioItemId];

  FavoriteSentenceData? _sentenceDataFrom(
    Bookmark row,
    FavoriteAudioIdentity? identity,
  ) {
    final memorySubjectId = row.memorySubjectId;
    if (memorySubjectId == null || identity == null) {
      return null;
    }
    return FavoriteSentenceData(
      memorySubjectId: memorySubjectId,
      audio: identity,
      startMs: _toMilliseconds(row.startTime),
      endMs: _toMilliseconds(row.endTime),
      sentenceText: _sourceText(row.sentenceText, identity),
    );
  }

  FavoriteWordData _wordDataFrom(
    SavedWord row,
    FavoriteAudioIdentity identity,
  ) => FavoriteWordData(
    word: row.word,
    displayText: row.displayText,
    audio: identity,
    context: FavoriteSourceContext(
      startMs: row.sentenceStartMs,
      endMs: row.sentenceEndMs,
    ),
    sentenceText: _sourceText(row.sentenceText, identity),
  );

  /// 句子文字只随社区音频上传；播客与网盘暂不上传，文字留在本机。
  String? _sourceText(String? text, FavoriteAudioIdentity identity) =>
      identity is CommunityAudioIdentity && text != null && text.isNotEmpty
      ? text
      : null;

  /// 本机缺少来源句文字而云端有。只补缺失，已有文字不因两端不同而改写。
  bool _canFillText(String? localText, String? cloudText) =>
      (localText == null || localText.isEmpty) &&
      cloudText != null &&
      cloudText.isNotEmpty;

  /// 云端带文字时采用云端文字；否则来源变化时文字失效，等待本机字幕补全。
  Value<String?> _sentenceTextUpdate(String? text, bool sourceChanged) {
    if (text != null) return Value(text);
    return sourceChanged ? const Value(null) : const Value.absent();
  }

  FavoriteSenseGroupData _senseGroupDataFrom(
    SavedSenseGroup row,
    FavoriteAudioIdentity identity,
  ) => FavoriteSenseGroupData(
    phraseText: row.phraseText,
    displayText: row.displayText,
    audio: identity,
    context: FavoriteSourceContext(
      startMs: row.sentenceStartMs,
      endMs: row.sentenceEndMs,
    ),
    groupStartMs: row.groupStartMs,
    groupEndMs: row.groupEndMs,
    sentenceText: _sourceText(row.sentenceText, identity),
  );

  /// 构建失败（数据无效）时记录原因并返回 null，由调用方决定跳过哪一条。
  T? _tryBuild<T>(String entityType, T? Function() build) {
    try {
      return build();
    } on FormatException catch (error) {
      AppLogger.log(
        _logTag,
        'event=favorite_local_only entityType=$entityType reason=invalid errorType=${error.runtimeType}',
      );
      return null;
    }
  }

  FavoriteProjection _stateChanged(
    String entityType,
    String? memorySubjectId, {
    required bool deleted,
  }) => FavoriteProjection(
    outcome: deleted
        ? FavoriteProjectionOutcome.removed
        : FavoriteProjectionOutcome.applied,
    scheduleChange: memorySubjectId == null
        ? null
        : FavoriteScheduleChange(
            entityType: entityType,
            memorySubjectId: memorySubjectId,
            active: !deleted,
          ),
  );

  int _toMilliseconds(double seconds) => (seconds * 1000).round();

  static const _pending = FavoriteProjection(
    outcome: FavoriteProjectionOutcome.pending,
  );

  static const _unchanged = FavoriteProjection(
    outcome: FavoriteProjectionOutcome.unchanged,
  );
}
