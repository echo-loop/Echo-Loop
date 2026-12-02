import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' show Variable;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import '../../database/app_database.dart';
import '../../features/memory_scheduler/domain/memory_namespaces.dart';
import '../../utils/app_data_dir.dart';
import '../app_logger.dart';
import 'backup_constants.dart';
import 'backup_manifest.dart';
import 'backup_progress.dart';

const _databaseEntry = 'database.sqlite';
const _manifestEntry = 'manifest.json';
const _mediaEntryPrefix = 'media/';
const _manifestSizeLimit = 256 * 1024;
const _ioBufferSize = 1024 * 1024;
const _snapshotSchema = 'backup_snapshot';

/// 备份范围内的表：本地合集、其音频条目、音频条目上的学习记录，以及本地音频上的收藏和记忆调度。
///
/// 社区合集与播客订阅可从后端或 RSS 重新获得；其它收藏、学习统计、查词历史、缓存、
/// 同步状态与设置同样不在范围内。导出时只保留这些表中与本地合集相关的行。
const _localCollectionTables = [
  'collections',
  'collection_audio_items',
  'audio_items',
  'tags',
  'audio_item_tags',
  'learning_progresses',
  'stage_completions',
  'playback_states',
  'video_subtitle_masks',
  'bookmarks',
  'saved_words',
  'saved_sense_groups',
  'memory_schedules',
  'memory_review_events',
];

/// 以主键合并写入的表：备份中的行覆盖同主键的本机行，备份之外的本机行保持不变。
const _mergeByKeyTables = <String, List<String>>{
  'tags': ['id'],
  'collections': ['id'],
  'audio_items': ['id'],
  'collection_audio_items': ['collection_id', 'audio_item_id'],
  'audio_item_tags': ['tag_id', 'audio_item_id'],
  'learning_progresses': ['audio_item_id'],
  'playback_states': ['audio_item_id'],
  'video_subtitle_masks': ['audio_item_id'],
};

/// 学习时长列：不属于本地合集，导出时清零，恢复时既不写入备份值，也不覆盖本机已有值。
const _studyTimeColumns = <String, Set<String>>{
  'learning_progresses': {'total_study_duration_ms'},
};

/// 恢复时只补入归属于已补入收藏的调度，避免本机已有同一收藏时留下无主的调度。
final _favoriteScheduleFilter =
    "(s.namespace = '$kSavedSentenceNamespace' AND s.subject_id IN (SELECT memory_subject_id FROM main.bookmarks)) "
    "OR (s.namespace = '$kSavedWordOrPhraseNamespace' AND s.subject_id IN (SELECT memory_subject_id FROM main.saved_words)) "
    "OR (s.namespace = '$kSavedSenseGroupNamespace' AND s.subject_id IN (SELECT memory_subject_id FROM main.saved_sense_groups))";

/// 导出时在数据库快照副本上执行的裁剪语句。顺序即依赖顺序：先删父行，再删子行。
final _pruneStatements = [
  "DELETE FROM collections WHERE source <> 'local'",
  'DELETE FROM collection_audio_items WHERE collection_id NOT IN (SELECT id FROM collections)',
  'DELETE FROM audio_items WHERE id NOT IN (SELECT audio_item_id FROM collection_audio_items)',
  'DELETE FROM learning_progresses WHERE audio_item_id NOT IN (SELECT id FROM audio_items)',
  'DELETE FROM stage_completions WHERE audio_item_id NOT IN (SELECT id FROM audio_items)',
  'DELETE FROM playback_states WHERE audio_item_id NOT IN (SELECT id FROM audio_items)',
  'DELETE FROM video_subtitle_masks WHERE audio_item_id NOT IN (SELECT id FROM audio_items)',
  'DELETE FROM audio_item_tags WHERE audio_item_id NOT IN (SELECT id FROM audio_items)',
  'DELETE FROM tags WHERE id NOT IN (SELECT tag_id FROM audio_item_tags)',
  'DELETE FROM bookmarks WHERE audio_item_id NOT IN (SELECT id FROM audio_items)',
  'DELETE FROM saved_words WHERE audio_item_id IS NULL OR audio_item_id NOT IN (SELECT id FROM audio_items)',
  'DELETE FROM saved_sense_groups WHERE audio_item_id IS NULL OR audio_item_id NOT IN (SELECT id FROM audio_items)',
  // 只保留本地收藏对应的记忆调度，社区与播客收藏的调度不随备份走。
  """DELETE FROM memory_schedules WHERE NOT (
    (namespace = '$kSavedSentenceNamespace' AND subject_id IN (SELECT memory_subject_id FROM bookmarks WHERE memory_subject_id IS NOT NULL))
    OR (namespace = '$kSavedWordOrPhraseNamespace' AND subject_id IN (SELECT memory_subject_id FROM saved_words WHERE memory_subject_id IS NOT NULL))
    OR (namespace = '$kSavedSenseGroupNamespace' AND subject_id IN (SELECT memory_subject_id FROM saved_sense_groups WHERE memory_subject_id IS NOT NULL)))""",
  'DELETE FROM memory_review_events WHERE schedule_id NOT IN (SELECT id FROM memory_schedules)',
  // 学习时长（包括收藏与复习事件上的耗时）不属于本地合集，导出的快照中清零。
  'UPDATE learning_progresses SET total_study_duration_ms = 0',
  'UPDATE stage_completions SET duration_ms = 0',
  'UPDATE saved_words SET total_study_ms = 0',
  'UPDATE saved_sense_groups SET total_study_ms = 0',
  'UPDATE memory_review_events SET response_time_ms = NULL',
];

/// 将备份文件流式复制到桌面端用户选择的位置。
Future<void> copyBackupFileStreaming(
  String sourcePath,
  String targetPath,
) async {
  if (p.equals(p.normalize(sourcePath), p.normalize(targetPath))) return;
  final output = File(targetPath).openWrite();
  await File(sourcePath).openRead().pipe(output);
}

/// 数据备份与恢复服务。
///
/// 备份只包含本地合集（`source = 'local'`）及其音频条目、媒体文件与本地学习数据。
/// 社区合集、播客订阅可从后端或 RSS 重新获得，不进入备份；收藏、学习统计、设置与同步
/// 状态同样不在范围内。恢复采用合并写入：备份中同 id 的行覆盖本机，备份之外的数据保持
/// 不变，因此恢复不会触碰同步身份或云端相关的本机状态。
///
/// ZIP 的文件内容始终通过磁盘流处理；内存中仅保留 manifest、路径和 ZIP 中央目录元数据。
class BackupService {
  BackupService(this._database);

  final AppDatabase _database;

  /// 导出备份到 [outputDir]，返回页面会话持有的临时 `.elbak` 路径。
  ///
  /// 数据库先通过 `VACUUM INTO` 复制为快照，再在快照副本上裁剪为本地合集数据；
  /// 原数据库不做任何修改。
  Future<String> exportData({
    required String outputDir,
    required String appVersion,
    required String platform,
    void Function(BackupProgress)? onProgress,
  }) async {
    final stopwatch = Stopwatch()..start();
    final dataDir = await getAppDataDirectory();
    final scratchDir = await _createTempDir('echoloop_export');
    final timestamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(RegExp('[-:.]'), '')
        .replaceFirst('Z', '');
    final outputDirectory = Directory(outputDir);
    await outputDirectory.create(recursive: true);
    final finalFile = File(
      p.join(
        outputDirectory.path,
        'echoloop_backup_$timestamp.$backupFileExtension',
      ),
    );
    final partialFile = File('${finalFile.path}.part');
    _log(
      'export_start outputDir=${outputDirectory.path} '
      'scratchDir=${scratchDir.path} finalPath=${finalFile.path}',
    );

    try {
      onProgress?.call(const BackupProgress(stage: 'exportingDatabase'));
      final snapshot = File(p.join(scratchDir.path, _databaseEntry));
      await _database.createBackupSnapshot(snapshot);
      final snapshotPath = snapshot.path;
      final mediaPaths = await Isolate.run(
        () => _pruneSnapshotToLocalCollectionsSync(snapshotPath),
      );
      _log(
        'export_database_done path=${snapshot.path} '
        'bytes=${await snapshot.length()} mediaReferences=${mediaPaths.length}',
      );

      onProgress?.call(const BackupProgress(stage: 'exportingMedia'));
      final mediaSources = await _collectMediaSources(dataDir, mediaPaths);
      _log('export_media_collected count=${mediaSources.length}');

      final dbSha256 = await sha256.bind(snapshot.openRead()).first;
      final databaseSize = await snapshot.length();
      final mediaSize = mediaSources.fold<int>(
        0,
        (total, source) => total + source.size,
      );
      final manifest = BackupManifest(
        version: BackupManifest.currentVersion,
        appVersion: appVersion,
        schemaVersion: _database.schemaVersion,
        createdAt: DateTime.now().toUtc(),
        platform: platform,
        dbSha256: dbSha256.toString(),
        mediaFileCount: mediaSources.length,
        totalSizeBytes: databaseSize + mediaSize,
      );

      final sources = <_ArchiveSource>[
        _ArchiveSource(_databaseEntry, snapshot.path, databaseSize),
        ...mediaSources,
      ];

      onProgress?.call(const BackupProgress(stage: 'exportingPacking'));
      final partialPath = partialFile.path;
      final manifestJson = jsonEncode(manifest.toJson());
      await Isolate.run(
        () => _createStreamingZipSync(partialPath, manifestJson, sources),
      );
      await partialFile.rename(finalFile.path);
      _log(
        'export_success path=${finalFile.path} '
        'bytes=${await finalFile.length()} durationMs=${stopwatch.elapsedMilliseconds}',
      );
      return finalFile.path;
    } catch (error, stackTrace) {
      _logFailure('export_failed path=${finalFile.path}', error, stackTrace);
      await _deleteFileIfExists(partialFile);
      await _deleteFileIfExists(finalFile);
      rethrow;
    } finally {
      await _deleteDirectoryIfExists(scratchDir);
    }
  }

  /// 只读取受限大小的 manifest，供恢复确认弹窗预览。
  Future<BackupManifest> readManifest(String backupPath) {
    _log('manifest_read_start path=$backupPath');
    return Isolate.run(() => _readManifestSync(backupPath)).then(
      (manifest) {
        _log(
          'manifest_read_success path=$backupPath version=${manifest.version} '
          'schema=${manifest.schemaVersion}',
        );
        return manifest;
      },
      onError: (Object error, StackTrace stackTrace) {
        _logFailure('manifest_read_failed path=$backupPath', error, stackTrace);
        Error.throwWithStackTrace(error, stackTrace);
      },
    );
  }

  /// 在不修改当前数据的前提下完成恢复前的全部只读校验。
  ///
  /// 数据库快照会流式写入临时目录；媒体内容在此阶段不会解压。
  Future<PreparedBackupImport> prepareImport({
    required String zipPath,
    void Function(BackupProgress)? onProgress,
  }) async {
    final stopwatch = Stopwatch()..start();
    onProgress?.call(const BackupProgress(stage: 'importingExtracting'));
    final tempDir = await _createTempDir('echoloop_import');
    _log('prepare_import_start zipPath=$zipPath tempDir=${tempDir.path}');
    try {
      final tempPath = tempDir.path;
      final preparedData = await Isolate.run(
        () => _prepareArchiveSync(
          zipPath,
          tempPath,
          AppDatabase.currentSchemaVersion,
        ),
      );
      final prepared = PreparedBackupImport._(
        manifest: preparedData.manifest,
        zipPath: zipPath,
        tempDirectory: tempDir,
        databaseSnapshot: File(preparedData.databasePath),
        archiveMediaPaths: preparedData.archiveMediaPaths,
      );
      _log(
        'prepare_import_success zipPath=$zipPath '
        'version=${prepared.manifest.version} schema=${prepared.manifest.schemaVersion} '
        'media=${prepared.archiveMediaPaths.length} durationMs=${stopwatch.elapsedMilliseconds}',
      );
      return prepared;
    } catch (error, stackTrace) {
      _logFailure('prepare_import_failed zipPath=$zipPath', error, stackTrace);
      await _deleteDirectoryIfExists(tempDir);
      rethrow;
    }
  }

  /// 把已校验的备份合并写入当前数据库与媒体目录。
  ///
  /// 媒体文件先写入，数据库合并在单个事务内完成。任一步失败都会还原媒体文件，
  /// 事务同时回滚，因此失败后本机数据与恢复前一致。成功返回后，调用方应重新加载
  /// 依赖本地合集数据的 Provider。
  Future<void> applyPreparedImport(
    PreparedBackupImport prepared, {
    void Function(BackupProgress)? onProgress,
  }) async {
    final dataDir = await getAppDataDirectory();
    final rollback = _MediaRollback(dataDir, prepared.archiveMediaPaths);
    _log(
      'apply_import_start zipPath=${prepared.zipPath} dataDir=${dataDir.path}',
    );
    try {
      await rollback.protectExisting();
      onProgress?.call(const BackupProgress(stage: 'importingMedia'));
      await rollback.extractFrom(prepared.zipPath);
      _log(
        'apply_import_media_done media=${prepared.archiveMediaPaths.length}',
      );

      onProgress?.call(const BackupProgress(stage: 'importingDatabase'));
      await _mergeSnapshotIntoDatabase(prepared.databaseSnapshot);
      await rollback.discard();
      _log('apply_import_success zipPath=${prepared.zipPath}');
    } catch (error, stackTrace) {
      _logFailure(
        'apply_import_failed zipPath=${prepared.zipPath}',
        error,
        stackTrace,
      );
      try {
        await rollback.restore();
        _log('apply_import_rollback_success');
      } catch (rollbackError, rollbackStackTrace) {
        _logFailure(
          'apply_import_rollback_failed',
          rollbackError,
          rollbackStackTrace,
        );
      }
      rethrow;
    }
  }

  /// 把快照中的本地合集数据合并进当前数据库，整体在一个事务内完成。
  Future<void> _mergeSnapshotIntoDatabase(File snapshot) async {
    // ATTACH / DETACH 不能在事务内执行，因此包围事务单独进行。
    await _database.customStatement('ATTACH DATABASE ? AS $_snapshotSchema', [
      snapshot.path,
    ]);
    try {
      await _database.transaction(() async {
        for (final entry in _mergeByKeyTables.entries) {
          await _mergeRowsByKey(entry.key, entry.value);
        }
        await _insertMissingRows(
          'stage_completions',
          omitColumns: {'id'},
          match:
              'm.audio_item_id = s.audio_item_id AND m.stage = s.stage '
              'AND m.sub_stage = s.sub_stage AND m.completed_at = s.completed_at',
        );
        await _insertMissingRows(
          'bookmarks',
          omitColumns: {'id'},
          match:
              'm.audio_item_id = s.audio_item_id AND m.start_time = s.start_time '
              'AND m.end_time = s.end_time',
        );
        await _insertMissingRows(
          'saved_words',
          omitColumns: {'id'},
          match: 'm.word = s.word',
        );
        await _insertMissingRows(
          'saved_sense_groups',
          omitColumns: {'id'},
          match: 'm.phrase_text = s.phrase_text',
        );
        await _insertMissingRows(
          'memory_schedules',
          match: 'm.id = s.id OR (m.namespace = s.namespace AND m.subject_id = s.subject_id)',
          filter: _favoriteScheduleFilter,
        );
        await _insertMissingRows(
          'memory_review_events',
          match: 'm.id = s.id OR (m.schedule_id = s.schedule_id AND m.sequence = s.sequence)',
          filter: 's.schedule_id IN (SELECT id FROM main.memory_schedules)',
        );
      });
    } finally {
      await _database.customStatement('DETACH DATABASE $_snapshotSchema');
    }
  }

  Future<void> _mergeRowsByKey(String table, List<String> keyColumns) async {
    final studyTimeColumns = _studyTimeColumns[table] ?? const <String>{};
    final columns = (await _tableColumns(table))
        .where((column) => !studyTimeColumns.contains(column))
        .toList();
    final valueColumns = columns
        .where((column) => !keyColumns.contains(column))
        .toList();
    final conflictAction = valueColumns.isEmpty
        ? 'DO NOTHING'
        : 'DO UPDATE SET ${valueColumns.map((column) => '$column = excluded.$column').join(', ')}';
    final columnList = columns.join(', ');
    // WHERE 1 用于消除 INSERT ... SELECT 与 ON CONFLICT 的语法歧义。
    await _database.customStatement(
      'INSERT INTO main.$table ($columnList) '
      'SELECT $columnList FROM $_snapshotSchema.$table WHERE 1 '
      'ON CONFLICT (${keyColumns.join(', ')}) $conflictAction',
    );
  }

  /// 只补入本机不存在的行，本机已有的行保持不变。
  ///
  /// [match] 描述快照行 s 与本机行 m 是否为同一条记录；[filter] 进一步限制可补入的快照行；
  /// [omitColumns] 为不写入的列，自增主键由本机重新分配。
  Future<void> _insertMissingRows(
    String table, {
    required String match,
    String? filter,
    Set<String> omitColumns = const {},
  }) async {
    final columnList = (await _tableColumns(table))
        .where((column) => !omitColumns.contains(column))
        .join(', ');
    final filterClause = filter == null ? '' : ' AND ($filter)';
    await _database.customStatement(
      'INSERT INTO main.$table ($columnList) '
      'SELECT DISTINCT $columnList FROM $_snapshotSchema.$table AS s '
      'WHERE NOT EXISTS (SELECT 1 FROM main.$table AS m WHERE ($match))$filterClause',
    );
  }

  /// 读取本机表的列名。备份与当前 schema 版本一致，因此快照与本机列完全相同。
  Future<List<String>> _tableColumns(String table) async {
    final rows = await _database
        .customSelect(
          'SELECT name FROM pragma_table_info(?)',
          variables: [Variable.withString(table)],
        )
        .get();
    return [for (final row in rows) row.read<String>('name')];
  }

  Future<List<_ArchiveSource>> _collectMediaSources(
    Directory dataDir,
    Set<String> relativePaths,
  ) async {
    final sources = <_ArchiveSource>[];
    final resolvedRoot = await dataDir.resolveSymbolicLinks();
    for (final relativePath in relativePaths.toList()..sort()) {
      final file = File(_joinRelative(dataDir.path, relativePath));
      final type = await FileSystemEntity.type(file.path, followLinks: false);
      if (type != FileSystemEntityType.file) continue;
      final resolvedFile = await file.resolveSymbolicLinks();
      if (!p.isWithin(resolvedRoot, resolvedFile)) continue;
      sources.add(
        _ArchiveSource(
          '$_mediaEntryPrefix$relativePath',
          file.path,
          await file.length(),
        ),
      );
    }
    return sources;
  }
}

/// 恢复媒体文件前的回滚记录。
///
/// 只保护备份将覆盖的同路径文件，备份之外的本机媒体保持不动。失败时删除本次写入的
/// 文件，并把保护的原文件放回原位。
class _MediaRollback {
  _MediaRollback(this._dataDirectory, this._mediaPaths)
    : _directory = Directory(
        p.join(
          _dataDirectory.path,
          '.backup_restore_rollback_${DateTime.now().microsecondsSinceEpoch}',
        ),
      );

  final Directory _dataDirectory;
  final Set<String> _mediaPaths;
  final Directory _directory;
  final List<String> _protectedPaths = [];
  bool _extractionStarted = false;

  List<String> get _sortedMediaPaths => _mediaPaths.toList()..sort();

  /// 把将被覆盖的现有文件移入回滚目录。
  Future<void> protectExisting() async {
    await _directory.create(recursive: true);
    for (final relativePath in _sortedMediaPaths) {
      await _ensureNoSymlinkAncestors(_dataDirectory.path, relativePath);
      final target = File(_joinRelative(_dataDirectory.path, relativePath));
      final type = await FileSystemEntity.type(target.path, followLinks: false);
      if (type == FileSystemEntityType.notFound) continue;
      if (type != FileSystemEntityType.file) {
        throw BackupException(
          'Invalid media destination: $relativePath',
          code: BackupFailureCode.unsafeArchive,
        );
      }
      final saved = File(_joinRelative(_directory.path, relativePath));
      await saved.parent.create(recursive: true);
      await target.rename(saved.path);
      _protectedPaths.add(relativePath);
    }
    _log('current_media_protected count=${_protectedPaths.length}');
  }

  /// 从备份解压媒体文件。解压开始后，回滚会删除这些路径上的文件。
  Future<void> extractFrom(String backupPath) async {
    _extractionStarted = true;
    final dataDirPath = _dataDirectory.path;
    final mediaPaths = _sortedMediaPaths;
    await Isolate.run(
      () => _extractMediaSync(backupPath, dataDirPath, mediaPaths),
    );
  }

  /// 删除本次写入的媒体，并把保护的原文件放回原位。
  Future<void> restore() async {
    if (_extractionStarted) {
      for (final relativePath in _mediaPaths) {
        final target = File(_joinRelative(_dataDirectory.path, relativePath));
        await _deleteFileIfExists(target);
        // 解压先写 .restore.part 临时文件，失败时一并清理。
        await _deleteFileIfExists(File('${target.path}.restore.part'));
      }
    }
    for (final relativePath in _protectedPaths.reversed) {
      final saved = File(_joinRelative(_directory.path, relativePath));
      final target = File(_joinRelative(_dataDirectory.path, relativePath));
      await target.parent.create(recursive: true);
      await saved.rename(target.path);
    }
    await _deleteDirectoryIfExists(_directory);
  }

  /// 恢复成功后删除回滚目录，原文件不再需要。
  Future<void> discard() => _deleteDirectoryIfExists(_directory);
}

/// 已通过完整只读校验、等待写入的备份数据。
class PreparedBackupImport {
  PreparedBackupImport._({
    required this.manifest,
    required this.zipPath,
    required this.tempDirectory,
    required this.databaseSnapshot,
    required this.archiveMediaPaths,
  });

  final BackupManifest manifest;
  final String zipPath;
  final Directory tempDirectory;
  final File databaseSnapshot;
  final Set<String> archiveMediaPaths;

  /// 清理数据库快照和校验临时目录。
  Future<void> dispose() => _deleteDirectoryIfExists(tempDirectory);
}

void _log(String message) => AppLogger.log('Backup', message);

void _logFailure(String operation, Object error, StackTrace stackTrace) {
  _log('$operation error=$error');
  _log('$operation stackTrace=$stackTrace');
}

void _createStreamingZipSync(
  String outputPath,
  String manifestJson,
  List<_ArchiveSource> sources,
) {
  final output = OutputFileStream(outputPath, bufferSize: _ioBufferSize);
  final encoder = ZipEncoder()..startEncode(output, level: 0);
  try {
    final manifest = ArchiveFile.string(_manifestEntry, manifestJson)
      ..compression = CompressionType.none;
    encoder.add(manifest);
    for (final directory in ['media/']) {
      final entry = ArchiveFile.directory(directory)
        ..compression = CompressionType.none;
      encoder.add(entry);
    }
    for (final source in sources) {
      final input = InputFileStream(source.filePath, bufferSize: _ioBufferSize);
      final entry = ArchiveFile.stream(source.archivePath, input)
        ..compression = CompressionType.none;
      encoder.add(entry);
    }
    encoder.endEncode();
    output.closeSync();
  } catch (_) {
    output.closeSync();
    rethrow;
  }
}

BackupManifest _readManifestSync(String backupPath) {
  final headers = _validateZipHeaders(backupPath);
  return _withDecodedArchive(backupPath, (archive) {
    final manifest = _readManifestEntry(archive);
    _validateArchiveEntries(headers);
    return manifest;
  });
}

/// 读取 manifest 并校验格式版本。v3 及更早的全库备份不再支持恢复。
BackupManifest _readManifestEntry(Archive archive) {
  final entry = archive.findFile(_manifestEntry);
  if (entry == null || !entry.isFile) {
    throw const BackupException(
      'Invalid backup: manifest.json not found',
      code: BackupFailureCode.invalidArchive,
    );
  }
  final manifest = _decodeManifest(_readSmallEntry(entry, _manifestSizeLimit));
  if (manifest.version != BackupManifest.currentVersion) {
    throw BackupException(
      'Unsupported backup version: ${manifest.version}',
      code: BackupFailureCode.unsupportedVersion,
    );
  }
  return manifest;
}

_PreparedArchiveData _prepareArchiveSync(
  String backupPath,
  String tempDirectory,
  int currentSchemaVersion,
) {
  final headers = _validateZipHeaders(backupPath);
  return _withDecodedArchive(backupPath, (archive) {
    final manifest = _readManifestEntry(archive);
    _validateArchiveEntries(headers);
    // 合并写入依赖列结构完全一致，结构不同的备份无法安全写入，直接拒绝。
    if (manifest.schemaVersion != currentSchemaVersion) {
      throw BackupException(
        'Backup schema ${manifest.schemaVersion} does not match $currentSchemaVersion',
        code: BackupFailureCode.incompatibleVersion,
      );
    }
    final databaseEntry = archive.findFile(_databaseEntry);
    if (databaseEntry == null || !databaseEntry.isFile) {
      throw const BackupException(
        'Invalid backup: database file not found',
        code: BackupFailureCode.invalidArchive,
      );
    }

    final databasePath = p.join(tempDirectory, _databaseEntry);
    _writeEntryToFileVerified(databaseEntry, databasePath);
    final databaseHash = _computeFileSha256Sync(databasePath);
    if (databaseHash.toLowerCase() != manifest.dbSha256.toLowerCase()) {
      throw const BackupException(
        'Database file corrupted (SHA256 mismatch)',
        code: BackupFailureCode.corruptedArchive,
      );
    }

    final mediaPaths = _validateDatabaseSnapshot(
      databasePath,
      manifest.schemaVersion,
    );
    final archiveMediaPaths = <String>{};
    for (final header in headers) {
      final name = _canonicalArchivePath(header.filename);
      if (!name.startsWith(_mediaEntryPrefix) || name.endsWith('/')) continue;
      final relative = name.substring(_mediaEntryPrefix.length);
      if (!mediaPaths.contains(relative)) {
        throw BackupException(
          'Media entry is not referenced by database: $name',
          code: BackupFailureCode.unsafeArchive,
        );
      }
      archiveMediaPaths.add(relative);
    }
    return _PreparedArchiveData(
      manifest: manifest,
      databasePath: databasePath,
      archiveMediaPaths: archiveMediaPaths,
    );
  });
}

/// 只解压备份中被数据库引用的媒体文件。
void _extractMediaSync(
  String backupPath,
  String dataDirectory,
  List<String> expectedMediaPaths,
) {
  final headers = _validateZipHeaders(backupPath);
  _validateArchiveEntries(headers);
  final expectedMedia = expectedMediaPaths.toSet();
  _withDecodedArchive<void>(backupPath, (archive) {
    for (final entry in archive) {
      final name = _canonicalArchivePath(entry.name);
      if (!entry.isFile || !name.startsWith(_mediaEntryPrefix)) continue;
      final relative = name.substring(_mediaEntryPrefix.length);
      if (!expectedMedia.contains(relative)) {
        throw BackupException(
          'Unexpected media entry: $name',
          code: BackupFailureCode.unsafeArchive,
        );
      }
      _writeEntryAtomically(entry, _joinRelative(dataDirectory, relative));
    }
  });
}

List<ZipFileHeader> _validateZipHeaders(String backupPath) {
  final file = File(backupPath);
  if (!file.existsSync()) {
    throw const BackupException(
      'Backup file does not exist',
      code: BackupFailureCode.invalidArchive,
    );
  }
  final input = InputFileStream(backupPath, bufferSize: _ioBufferSize);
  try {
    final directory = ZipDirectory()..read(input);
    if (directory.numberOfThisDisk != 0 ||
        directory.diskWithTheStartOfTheCentralDirectory != 0 ||
        directory.fileHeaders.length !=
            directory.totalCentralDirectoryEntries ||
        directory.fileHeaders.isEmpty) {
      throw const BackupException(
        'Invalid or multi-part ZIP archive',
        code: BackupFailureCode.invalidArchive,
      );
    }
    final exactPaths = <String>{};
    final foldedPaths = <String>{};
    for (final header in directory.fileHeaders) {
      final name = _canonicalArchivePath(header.filename);
      if (!exactPaths.add(name) || !foldedPaths.add(name.toLowerCase())) {
        throw BackupException(
          'Duplicate archive entry: $name',
          code: BackupFailureCode.unsafeArchive,
        );
      }
      if ((header.generalPurposeBitFlag & 0x1) != 0) {
        throw BackupException(
          'Encrypted archive entry is not supported: $name',
          code: BackupFailureCode.unsafeArchive,
        );
      }
      if (header.compressionMethod != ZipFile.zipCompressionStore &&
          header.compressionMethod != ZipFile.zipCompressionDeflate) {
        throw BackupException(
          'Unsupported ZIP compression method: ${header.compressionMethod}',
          code: BackupFailureCode.invalidArchive,
        );
      }
      final fileType = (header.externalFileAttributes >> 16) & 0xf000;
      if (fileType == 0xa000 ||
          (fileType != 0 && fileType != 0x4000 && fileType != 0x8000)) {
        throw BackupException(
          'Unsupported archive entry type: $name',
          code: BackupFailureCode.unsafeArchive,
        );
      }
    }
    return List<ZipFileHeader>.unmodifiable(directory.fileHeaders);
  } on BackupException {
    rethrow;
  } catch (error) {
    throw BackupException(
      'Invalid ZIP archive: $error',
      code: BackupFailureCode.invalidArchive,
    );
  } finally {
    input.closeSync();
  }
}

/// 只允许 manifest、数据库快照与媒体目录。所有文件条目必须以 Store 方式存储，便于流式读取。
void _validateArchiveEntries(List<ZipFileHeader> headers) {
  var hasManifest = false;
  var hasDatabase = false;
  for (final header in headers) {
    final name = _canonicalArchivePath(header.filename);
    final isDirectory = name.endsWith('/');
    final isManifest = name == _manifestEntry;
    final isDatabase = name == _databaseEntry;
    final isMedia =
        name == _mediaEntryPrefix || name.startsWith(_mediaEntryPrefix);
    if (!isManifest && !isDatabase && !isMedia) {
      throw BackupException(
        'Unexpected archive entry: $name',
        code: BackupFailureCode.unsafeArchive,
      );
    }
    if (!isDirectory &&
        header.compressionMethod != ZipFile.zipCompressionStore) {
      throw BackupException(
        'Archive entry must use Store mode: $name',
        code: BackupFailureCode.invalidArchive,
      );
    }
    hasManifest |= isManifest;
    hasDatabase |= isDatabase;
  }
  if (!hasManifest || !hasDatabase) {
    throw const BackupException(
      'Backup is missing required entries',
      code: BackupFailureCode.invalidArchive,
    );
  }
}

T _withDecodedArchive<T>(
  String backupPath,
  T Function(Archive archive) action,
) {
  final input = InputFileStream(backupPath, bufferSize: _ioBufferSize);
  Archive? archive;
  try {
    archive = ZipDecoder().decodeStream(input);
    return action(archive);
  } on BackupException {
    rethrow;
  } catch (error) {
    throw BackupException(
      'Corrupted ZIP archive: $error',
      code: BackupFailureCode.corruptedArchive,
    );
  } finally {
    archive?.clearSync();
    input.closeSync();
  }
}

String _canonicalArchivePath(String rawName) {
  if (rawName.isEmpty ||
      rawName.length > 1024 ||
      rawName.contains('\u0000') ||
      rawName.contains('\\') ||
      p.posix.isAbsolute(rawName) ||
      p.windows.isAbsolute(rawName)) {
    throw BackupException(
      'Invalid archive path: $rawName',
      code: BackupFailureCode.unsafeArchive,
    );
  }
  final isDirectory = rawName.endsWith('/');
  final pathWithoutSlash = isDirectory
      ? rawName.substring(0, rawName.length - 1)
      : rawName;
  if (pathWithoutSlash.isEmpty) {
    throw const BackupException(
      'Invalid empty archive path',
      code: BackupFailureCode.unsafeArchive,
    );
  }
  final normalized = p.posix.normalize(pathWithoutSlash);
  final segments = p.posix.split(pathWithoutSlash);
  if (normalized != pathWithoutSlash ||
      normalized == '.' ||
      normalized == '..' ||
      segments.any((segment) => segment.isEmpty || segment == '..')) {
    throw BackupException(
      'Invalid archive path: $rawName',
      code: BackupFailureCode.unsafeArchive,
    );
  }
  return isDirectory ? '$normalized/' : normalized;
}

String? _tryNormalizeDataPath(String rawPath) {
  if (rawPath.isEmpty ||
      rawPath.contains('\u0000') ||
      rawPath.contains('\\') ||
      p.posix.isAbsolute(rawPath) ||
      p.windows.isAbsolute(rawPath)) {
    return null;
  }
  final normalized = p.posix.normalize(rawPath);
  final segments = p.posix.split(rawPath);
  if (normalized != rawPath ||
      normalized == '.' ||
      normalized == '..' ||
      segments.any((segment) => segment.isEmpty || segment == '..')) {
    return null;
  }
  const reservedRoots = {
    'echo_loop.db',
    'echo_loop.db-wal',
    'echo_loop.db-shm',
    'echo_loop_demo.db',
    'dictionary',
    'tmp',
    'cache',
    'logs',
    'asr-models',
    'tts-models',
    'official_catalog',
  };
  if (reservedRoots.contains(segments.first) ||
      segments.first.startsWith('.backup_restore_')) {
    return null;
  }
  return normalized;
}

/// 数据库中引用应用数据目录内文件的列：导出按这些列收集文件，恢复按这些列校验路径。
const _mediaPathColumns = <String, List<String>>{
  'audio_items': ['audio_path', 'transcript_path'],
  // v69 起本地合集的自定义封面。
  'collections': ['local_cover_path'],
};

/// 在导出用的数据库快照副本上只保留本地合集数据，并返回这些数据引用的媒体相对路径。
///
/// 副本由 `VACUUM INTO` 生成，裁剪只作用于副本，不影响当前数据库。
/// 在 Isolate 中同步执行；失败时由调用方删除整个导出目录。
Set<String> _pruneSnapshotToLocalCollectionsSync(String snapshotPath) {
  final database = sqlite3.open(snapshotPath);
  try {
    // 逐条删除时不依赖外键级联，顺序由 _pruneStatements 保证。
    database.execute('PRAGMA foreign_keys = OFF');
    database.execute('BEGIN IMMEDIATE');
    try {
      for (final statement in _pruneStatements) {
        database.execute(statement);
      }
      final scopeList = _localCollectionTables
          .map((table) => "'$table'")
          .join(', ');
      final otherTables = database.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%' AND name NOT IN ($scopeList)",
      );
      for (final row in otherTables) {
        database.execute('DELETE FROM "${row['name']}"');
      }
      database.execute('COMMIT');
    } catch (_) {
      database.execute('ROLLBACK');
      rethrow;
    }
    database.execute('VACUUM');
    return _collectMediaPaths(database);
  } finally {
    database.close();
  }
}

/// 收集快照中仍被引用的媒体路径；不合法的路径不会被导出。
Set<String> _collectMediaPaths(Database database) {
  final paths = <String>{};
  for (final MapEntry(key: table, value: columns)
      in _mediaPathColumns.entries) {
    final rows = database.select('SELECT ${columns.join(', ')} FROM $table');
    for (final row in rows) {
      for (final column in columns) {
        final value = row[column];
        if (value is! String || value.isEmpty) continue;
        final safePath = _tryNormalizeDataPath(value);
        if (safePath != null) paths.add(safePath);
      }
    }
  }
  return paths;
}

/// 校验快照的完整性、结构版本与合集范围，返回其引用的媒体相对路径。
Set<String> _validateDatabaseSnapshot(
  String databasePath,
  int expectedSchemaVersion,
) {
  Database? database;
  try {
    database = sqlite3.open(databasePath, mode: OpenMode.readOnly);
    final integrityRows = database.select('PRAGMA integrity_check');
    final integrity = integrityRows.isEmpty
        ? null
        : integrityRows.first.values.first;
    if (integrity != 'ok') {
      throw const BackupException(
        'Database integrity check failed',
        code: BackupFailureCode.corruptedArchive,
      );
    }
    final versionRows = database.select('PRAGMA user_version');
    final version = versionRows.isEmpty ? null : versionRows.first.values.first;
    if (version != expectedSchemaVersion) {
      throw const BackupException(
        'Database schema does not match manifest',
        code: BackupFailureCode.corruptedArchive,
      );
    }
    // 备份只能包含本地合集；出现其它合集说明文件不是由本应用的导出流程生成。
    final nonLocalCount =
        database
                .select(
                  "SELECT COUNT(*) AS total FROM collections WHERE source <> 'local'",
                )
                .single['total']
            as int;
    if (nonLocalCount > 0) {
      throw const BackupException(
        'Backup contains non-local collections',
        code: BackupFailureCode.invalidArchive,
      );
    }

    final paths = <String>{};
    for (final MapEntry(key: table, value: columns)
        in _mediaPathColumns.entries) {
      final rows = database.select('SELECT ${columns.join(', ')} FROM $table');
      for (final row in rows) {
        for (final column in columns) {
          final value = row[column];
          if (value == null || value == '') continue;
          if (value is! String) {
            throw const BackupException(
              'Invalid media path in database',
              code: BackupFailureCode.corruptedArchive,
            );
          }
          final normalized = _tryNormalizeDataPath(value);
          if (normalized == null) {
            throw BackupException(
              'Unsafe media path in database: $value',
              code: BackupFailureCode.unsafeArchive,
            );
          }
          paths.add(normalized);
        }
      }
    }
    return paths;
  } on BackupException {
    rethrow;
  } catch (error) {
    throw BackupException(
      'Invalid SQLite database: $error',
      code: BackupFailureCode.corruptedArchive,
    );
  } finally {
    database?.close();
  }
}

BackupManifest _decodeManifest(Uint8List bytes) {
  try {
    return BackupManifest.fromJson(_decodeJsonObject(bytes));
  } catch (error) {
    throw BackupException(
      'Invalid backup manifest: $error',
      code: BackupFailureCode.invalidArchive,
    );
  }
}

Map<String, Object?> _decodeJsonObject(Uint8List bytes) {
  final decoded = jsonDecode(utf8.decode(bytes));
  if (decoded is! Map) {
    throw const FormatException('Expected a JSON object');
  }
  final result = <String, Object?>{};
  for (final entry in decoded.entries) {
    final key = entry.key;
    if (key is! String) {
      throw const FormatException('JSON object key must be a string');
    }
    result[key] = entry.value;
  }
  return result;
}

Uint8List _readSmallEntry(ArchiveFile entry, int limit) {
  if (entry.size < 0 || entry.size > limit) {
    throw BackupException(
      'Archive entry is too large: ${entry.name}',
      code: BackupFailureCode.invalidArchive,
    );
  }
  final output = OutputMemoryStream(size: entry.size);
  _writeEntryVerified(entry, output, sizeLimit: limit);
  return output.getBytes();
}

void _writeEntryToFileVerified(ArchiveFile entry, String outputPath) {
  final file = File(outputPath);
  file.parent.createSync(recursive: true);
  final output = OutputFileStream(outputPath, bufferSize: _ioBufferSize);
  try {
    _writeEntryVerified(entry, output);
    output.closeSync();
  } catch (_) {
    output.closeSync();
    if (file.existsSync()) file.deleteSync();
    rethrow;
  }
}

void _writeEntryAtomically(ArchiveFile entry, String outputPath) {
  final target = File(outputPath);
  target.parent.createSync(recursive: true);
  final partial = File('$outputPath.restore.part');
  if (partial.existsSync()) partial.deleteSync();
  try {
    _writeEntryToFileVerified(entry, partial.path);
    if (target.existsSync()) target.deleteSync();
    partial.renameSync(target.path);
  } catch (_) {
    if (partial.existsSync()) partial.deleteSync();
    rethrow;
  }
}

void _writeEntryVerified(
  ArchiveFile entry,
  OutputStream output, {
  int? sizeLimit,
}) {
  final verified = _VerifyingOutputStream(output, sizeLimit: sizeLimit);
  entry.writeContent(verified, freeMemory: false);
  verified.flush();
  if (verified.length != entry.size ||
      (entry.crc32 != null && verified.crc32 != entry.crc32)) {
    throw BackupException(
      'Archive entry is truncated or corrupted: ${entry.name}',
      code: BackupFailureCode.corruptedArchive,
    );
  }
}

String _computeFileSha256Sync(String path) {
  final input = InputFileStream(path, bufferSize: _ioBufferSize);
  final collector = _SingleValueSink<Digest>();
  final digestSink = sha256.startChunkedConversion(collector);
  try {
    while (!input.isEOS) {
      final size = input.length > _ioBufferSize ? _ioBufferSize : input.length;
      if (size <= 0) break;
      digestSink.add(input.readBytes(size).toUint8List());
    }
    digestSink.close();
    final digest = collector.value;
    if (digest == null) {
      throw StateError('SHA-256 digest was not produced');
    }
    return digest.toString();
  } finally {
    input.closeSync();
  }
}

String _joinRelative(String root, String relativePath) {
  return p.joinAll([root, ...p.posix.split(relativePath)]);
}

Future<void> _ensureNoSymlinkAncestors(String root, String relativePath) async {
  var current = root;
  final segments = p.posix.split(relativePath);
  for (final segment in segments.take(segments.length - 1)) {
    current = p.join(current, segment);
    final type = await FileSystemEntity.type(current, followLinks: false);
    if (type == FileSystemEntityType.link) {
      throw BackupException(
        'Symbolic link in media destination: $relativePath',
        code: BackupFailureCode.unsafeArchive,
      );
    }
  }
}

Future<Directory> _createTempDir(String prefix) async {
  final systemTemp = await getTemporaryDirectory();
  return systemTemp.createTemp('${prefix}_');
}

Future<void> _deleteFileIfExists(File file) async {
  try {
    if (await file.exists()) await file.delete();
  } catch (error, stackTrace) {
    _logFailure('cleanup_file_failed path=${file.path}', error, stackTrace);
  }
}

Future<void> _deleteDirectoryIfExists(Directory directory) async {
  try {
    if (await directory.exists()) await directory.delete(recursive: true);
  } catch (error, stackTrace) {
    _logFailure(
      'cleanup_directory_failed path=${directory.path}',
      error,
      stackTrace,
    );
  }
}

class _ArchiveSource {
  const _ArchiveSource(this.archivePath, this.filePath, this.size);

  final String archivePath;
  final String filePath;
  final int size;
}

class _PreparedArchiveData {
  const _PreparedArchiveData({
    required this.manifest,
    required this.databasePath,
    required this.archiveMediaPaths,
  });

  final BackupManifest manifest;
  final String databasePath;
  final Set<String> archiveMediaPaths;
}

/// 转发输出的同时计算实际大小与 CRC32，并实施可选大小上限。
class _VerifyingOutputStream extends OutputStream {
  _VerifyingOutputStream(this._target, {this.sizeLimit})
    : super(byteOrder: _target.byteOrder);

  final OutputStream _target;
  final int? sizeLimit;
  int _length = 0;
  int crc32 = 0;

  @override
  int get length => _length;

  @override
  bool get isOpen => _target.isOpen;

  @override
  void clear() => _target.clear();

  @override
  Future<void> close() => _target.close();

  @override
  void closeSync() => _target.closeSync();

  @override
  void flush() => _target.flush();

  @override
  void writeByte(int value) => writeBytes([value]);

  @override
  void writeBytes(List<int> bytes, {int? length}) {
    final writeLength = length ?? bytes.length;
    final nextLength = _length + writeLength;
    if (sizeLimit != null && nextLength > sizeLimit!) {
      throw const BackupException(
        'Archive entry exceeds size limit',
        code: BackupFailureCode.invalidArchive,
      );
    }
    final checksumBytes = writeLength == bytes.length
        ? bytes
        : bytes.sublist(0, writeLength);
    crc32 = getCrc32(checksumBytes, crc32);
    _target.writeBytes(bytes, length: writeLength);
    _length = nextLength;
  }

  @override
  void writeStream(InputStream stream) {
    while (!stream.isEOS) {
      final size = stream.length > _ioBufferSize
          ? _ioBufferSize
          : stream.length;
      if (size <= 0) break;
      writeBytes(stream.readBytes(size).toUint8List());
    }
  }

  @override
  Uint8List subset(int start, [int? end]) => _target.subset(start, end);
}

class _SingleValueSink<T> implements Sink<T> {
  T? value;

  @override
  void add(T data) => value = data;

  @override
  void close() {}
}

/// 备份失败分类，供 UI 映射稳定的本地化提示。
enum BackupFailureCode {
  invalidArchive,
  corruptedArchive,
  unsafeArchive,
  unsupportedVersion,
  incompatibleVersion,
}

/// 备份操作异常。
class BackupException implements Exception {
  const BackupException(
    this.message, {
    this.code = BackupFailureCode.invalidArchive,
  });

  final String message;
  final BackupFailureCode code;

  @override
  String toString() => 'BackupException: $message';
}
