import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/memory_scheduler/domain/memory_namespaces.dart';
import 'package:echo_loop/services/backup/backup_manifest.dart';
import 'package:echo_loop/services/backup/backup_service.dart';
import 'package:echo_loop/utils/app_data_dir.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'package:echo_loop/services/app_logger.dart';

class _FakePathProvider extends PathProviderPlatform
    with MockPlatformInterfaceMixin {
  _FakePathProvider(this.rootPath);

  final String rootPath;

  @override
  Future<String?> getApplicationSupportPath() async => rootPath;

  @override
  Future<String?> getTemporaryPath() async => rootPath;
}

final _now = DateTime.utc(2026, 12, 1);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BackupManifest', () {
    test('v4 JSON 往返与大小格式化正确', () {
      final manifest = BackupManifest(
        version: BackupManifest.currentVersion,
        appVersion: '1.2.3',
        schemaVersion: 73,
        createdAt: DateTime.utc(2026, 12, 2),
        platform: 'ios',
        dbSha256: 'abc',
        mediaFileCount: 3,
        totalSizeBytes: 2 * 1024 * 1024,
      );

      final restored = BackupManifest.fromJson(manifest.toJson());

      expect(restored.version, 4);
      expect(restored.createdAt, manifest.createdAt);
      expect(restored.formattedSize, '2.0 MB');
    });

    test('字段类型错误时拒绝解析', () {
      expect(
        () => BackupManifest.fromJson(const {
          'version': '4',
          'appVersion': '1.0.0',
        }),
        throwsFormatException,
      );
    });
  });

  group('BackupService 本地合集备份与恢复', () {
    late Directory root;
    late Directory dataDir;
    late Directory outputDir;
    late AppDatabase database;
    late BackupService service;

    setUp(() async {
      AppLogger.instance.clear();
      root = await Directory.systemTemp.createTemp('backup_service_test_');
      dataDir = Directory(p.join(root.path, 'data'))
        ..createSync(recursive: true);
      outputDir = Directory(p.join(root.path, 'output'))
        ..createSync(recursive: true);
      PathProviderPlatform.instance = _FakePathProvider(root.path);
      SharedPreferences.setMockInitialValues({});
      appDataDirectoryOverride = dataDir;
      database = AppDatabase(
        NativeDatabase(
          File(p.join(dataDir.path, 'echo_loop.db')),
          setup: configureAppDatabaseConnection,
        ),
      );
      await database.customSelect('SELECT 1').get();
      service = BackupService(database);
    });

    tearDown(() async {
      await database.close();
      appDataDirectoryOverride = null;
      if (await root.exists()) await root.delete(recursive: true);
    });

    Future<String> exportBackup() {
      return service.exportData(
        outputDir: outputDir.path,
        appVersion: '1.0.0',
        platform: 'macos',
      );
    }

    test('导出只包含本地合集数据，排除社区、播客、收藏、设置与同步状态', () async {
      await _seedDeviceData(database, dataDir);
      SharedPreferences.setMockInitialValues({'theme_mode': 'dark'});

      final backupPath = await exportBackup();

      final archive = _readArchive(backupPath);
      final fileNames = archive.files
          .where((file) => file.isFile)
          .map((file) => file.name)
          .toList();
      expect(
        fileNames,
        unorderedEquals([
          'manifest.json',
          'database.sqlite',
          'media/audios/a-local.m4a',
          'media/subtitles/a-local.srt',
          'media/collection_covers/local-1.jpg',
        ]),
      );

      final manifest = await service.readManifest(backupPath);
      expect(manifest.version, BackupManifest.currentVersion);
      expect(manifest.schemaVersion, AppDatabase.currentSchemaVersion);
      expect(manifest.mediaFileCount, 3);

      final snapshotPath = _extractEntry(archive, 'database.sqlite', root);
      expect(
        _selectFromFile(snapshotPath, 'SELECT id FROM collections ORDER BY id'),
        ['local-1'],
      );
      expect(
        _selectFromFile(snapshotPath, 'SELECT id FROM audio_items ORDER BY id'),
        ['a-local'],
      );
      expect(_selectFromFile(snapshotPath, 'SELECT id FROM tags'), ['t-1']);
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT audio_item_id FROM playback_states ORDER BY audio_item_id',
        ),
        ['a-local'],
      );
      expect(
        _selectFromFile(snapshotPath, 'SELECT COUNT(*) FROM stage_completions'),
        ['1'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT memory_subject_id FROM bookmarks',
        ),
        ['bm-1'],
      );
      expect(_selectFromFile(snapshotPath, 'SELECT word FROM saved_words'), [
        'hello',
      ]);
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT phrase_text FROM saved_sense_groups',
        ),
        ['a phrase'],
      );
      expect(
        _selectFromFile(snapshotPath, 'SELECT total_study_ms FROM saved_words'),
        ['0'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT total_study_ms FROM saved_sense_groups',
        ),
        ['0'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT id FROM memory_schedules ORDER BY id',
        ),
        ['sch-bm-1', 'sch-sg-1', 'sch-sw-1'],
      );
      expect(
        _selectFromFile(snapshotPath, 'SELECT id FROM memory_review_events'),
        ['ev-1'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT response_time_ms IS NULL FROM memory_review_events',
        ),
        ['1'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT COUNT(*) FROM sync_client_states',
        ),
        ['0'],
      );

      // 导出只读取快照副本，当前数据库的其它合集保持不变。
      expect(
        await _selectStrings(
          database,
          'SELECT total_study_duration_ms FROM learning_progresses',
        ),
        ['5000'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT audio_item_id FROM learning_progresses',
        ),
        ['a-local'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT total_study_duration_ms FROM learning_progresses',
        ),
        ['0'],
      );
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT duration_ms FROM stage_completions',
        ),
        ['0'],
      );
      expect(await _scalarInt(database, 'SELECT COUNT(*) FROM collections'), 3);
      expect(await _scalarInt(database, 'SELECT COUNT(*) FROM bookmarks'), 2);
    });

    test('恢复合并写入：覆盖同 ID 的本地数据，保留其它本机数据与非本地数据', () async {
      await _seedDeviceData(database, dataDir);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('theme_mode', 'dark');
      final backupPath = await exportBackup();

      // 备份之后的本机变化：同 ID 数据被改动，另有备份之外的本地合集。
      await database.customStatement(
        "UPDATE collections SET name = 'Edited' WHERE id = 'local-1'",
      );
      await database.customStatement(
        'UPDATE playback_states SET position_ms = 9999 WHERE audio_item_id = '
        "'a-local'",
      );
      await database.customStatement(
        'UPDATE learning_progresses SET total_study_duration_ms = 9000 '
        "WHERE audio_item_id = 'a-local'",
      );
      await _writeMedia(dataDir, 'audios/a-local.m4a', [9, 9, 9]);
      await _insertCollection(database, id: 'local-2', name: 'Later Local');
      await _insertAudio(
        database,
        id: 'a-later',
        name: 'Later',
        path: 'audios/a-later.m4a',
      );
      await _linkAudio(database, collectionId: 'local-2', audioId: 'a-later');
      await _writeMedia(dataDir, 'audios/a-later.m4a', [8]);
      await prefs.setString('theme_mode', 'light');

      final prepared = await service.prepareImport(zipPath: backupPath);
      addTearDown(prepared.dispose);
      await service.applyPreparedImport(prepared);

      // 备份中的本地合集覆盖本机同 ID 数据，学习进度以备份为准。
      expect(
        await _selectStrings(
          database,
          "SELECT name FROM collections WHERE id = 'local-1'",
        ),
        ['Local Course'],
      );
      expect(
        await _selectStrings(
          database,
          "SELECT position_ms FROM playback_states WHERE audio_item_id = 'a-local'",
        ),
        ['1000'],
      );
      expect(
        await _selectStrings(
          database,
          "SELECT total_study_duration_ms FROM learning_progresses WHERE audio_item_id = 'a-local'",
        ),
        ['9000'],
      );
      expect(
        await _selectStrings(
          database,
          'SELECT COUNT(*) FROM stage_completions',
        ),
        ['1'],
      );
      expect(
        await _selectStrings(database, 'SELECT COUNT(*) FROM saved_words'),
        ['1'],
      );
      expect(
        await _selectStrings(
          database,
          'SELECT COUNT(*) FROM memory_review_events',
        ),
        ['1'],
      );
      expect(
        await _selectStrings(database, 'SELECT COUNT(*) FROM memory_schedules'),
        ['4'],
      );
      expect(await _readBytes(dataDir, 'audios/a-local.m4a'), [1, 2, 3]);
      expect(await _readBytes(dataDir, 'collection_covers/local-1.jpg'), [
        0xFF,
        0xD8,
      ]);

      // 备份之外的本机本地合集、非本地合集、收藏、同步状态与设置保持不变。
      expect(
        await _selectStrings(
          database,
          "SELECT name FROM collections WHERE id = 'local-2'",
        ),
        ['Later Local'],
      );
      expect(await _readBytes(dataDir, 'audios/a-later.m4a'), [8]);
      expect(
        await _selectStrings(
          database,
          'SELECT id FROM collections ORDER BY id',
        ),
        ['community-1', 'local-1', 'local-2', 'podcast-1'],
      );
      expect(
        await _selectStrings(
          database,
          "SELECT position_ms FROM playback_states WHERE audio_item_id = 'a-community'",
        ),
        ['2000'],
      );
      expect(await _scalarInt(database, 'SELECT COUNT(*) FROM bookmarks'), 2);
      expect(
        await _scalarInt(database, 'SELECT COUNT(*) FROM sync_client_states'),
        1,
      );
      expect(prefs.getString('theme_mode'), 'light');
      expect(
        dataDir.listSync().whereType<Directory>().where(
          (dir) => p.basename(dir.path).startsWith('.backup_restore_rollback_'),
        ),
        isEmpty,
      );
    });

    test('视频条目、视频文件与字幕遮罩随本地合集备份并恢复', () async {
      await _insertCollection(
        database,
        id: 'local-video',
        name: 'Video Course',
      );
      await _insertAudio(
        database,
        id: 'v-local',
        name: 'Local Video',
        path: 'videos/v-local.mp4',
      );
      await _linkAudio(
        database,
        collectionId: 'local-video',
        audioId: 'v-local',
      );
      await database
          .into(database.videoSubtitleMasks)
          .insert(
            VideoSubtitleMasksCompanion.insert(
              audioItemId: 'v-local',
              enabled: true,
              rectLeft: 0.1,
              rectTop: 0.8,
              rectWidth: 0.8,
              rectHeight: 0.1,
              updatedAt: _now,
            ),
          );
      await _writeMedia(dataDir, 'videos/v-local.mp4', [
        0x66,
        0x74,
        0x79,
        0x70,
      ]);
      final backupPath = await exportBackup();

      final archive = _readArchive(backupPath);
      expect(archive.findFile('media/videos/v-local.mp4'), isNotNull);
      final snapshotPath = _extractEntry(archive, 'database.sqlite', root);
      expect(
        _selectFromFile(
          snapshotPath,
          'SELECT audio_item_id FROM video_subtitle_masks',
        ),
        ['v-local'],
      );

      await database.customStatement('DELETE FROM video_subtitle_masks');
      await File(p.join(dataDir.path, 'videos/v-local.mp4')).delete();
      final prepared = await service.prepareImport(zipPath: backupPath);
      addTearDown(prepared.dispose);
      await service.applyPreparedImport(prepared);

      expect(await _readBytes(dataDir, 'videos/v-local.mp4'), [
        0x66,
        0x74,
        0x79,
        0x70,
      ]);
      expect(
        await _selectStrings(
          database,
          'SELECT audio_item_id FROM video_subtitle_masks',
        ),
        ['v-local'],
      );
    });

    test('恢复到空设备时还原本地合集、字幕、封面与学习数据', () async {
      await _seedDeviceData(database, dataDir);
      final backupPath = await exportBackup();

      final targetDir = Directory(p.join(root.path, 'target'))
        ..createSync(recursive: true);
      final targetDatabase = AppDatabase(
        NativeDatabase(
          File(p.join(targetDir.path, 'echo_loop.db')),
          setup: configureAppDatabaseConnection,
        ),
      );
      addTearDown(targetDatabase.close);
      appDataDirectoryOverride = targetDir;
      final targetService = BackupService(targetDatabase);

      final prepared = await targetService.prepareImport(zipPath: backupPath);
      addTearDown(prepared.dispose);
      await targetService.applyPreparedImport(prepared);

      expect(
        await _selectStrings(targetDatabase, 'SELECT id FROM collections'),
        ['local-1'],
      );
      expect(
        await _selectStrings(targetDatabase, 'SELECT id FROM audio_items'),
        ['a-local'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT tag_id FROM audio_item_tags',
        ),
        ['t-1'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT COUNT(*) FROM stage_completions',
        ),
        ['1'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT duration_ms FROM stage_completions',
        ),
        ['0'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT total_study_duration_ms FROM learning_progresses',
        ),
        ['0'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT memory_subject_id FROM bookmarks',
        ),
        ['bm-1'],
      );
      expect(
        await _selectStrings(targetDatabase, 'SELECT word FROM saved_words'),
        ['hello'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT total_study_ms FROM saved_words',
        ),
        ['0'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT id FROM memory_schedules ORDER BY id',
        ),
        ['sch-bm-1', 'sch-sg-1', 'sch-sw-1'],
      );
      expect(
        await _selectStrings(
          targetDatabase,
          'SELECT id FROM memory_review_events',
        ),
        ['ev-1'],
      );
      expect(await _readBytes(targetDir, 'audios/a-local.m4a'), [1, 2, 3]);
      expect(await _readBytes(targetDir, 'subtitles/a-local.srt'), [4, 5]);
      expect(await _readBytes(targetDir, 'collection_covers/local-1.jpg'), [
        0xFF,
        0xD8,
      ]);
      expect(
        File(p.join(targetDir.path, 'audios/a-community.m4a')).existsSync(),
        isFalse,
      );
    });

    test('收藏只补入本机没有的，本机已有同一收藏时保留本机版本', () async {
      await _seedDeviceData(database, dataDir);
      final backupPath = await exportBackup();

      await database.customStatement(
        "UPDATE saved_words SET memory_subject_id = 'sw-live', total_study_ms = 9000 WHERE word = 'hello'",
      );
      final prepared = await service.prepareImport(zipPath: backupPath);
      addTearDown(prepared.dispose);
      await service.applyPreparedImport(prepared);

      expect(
        await _selectStrings(
          database,
          "SELECT memory_subject_id FROM saved_words WHERE word = 'hello'",
        ),
        ['sw-live'],
      );
      expect(
        await _selectStrings(
          database,
          "SELECT total_study_ms FROM saved_words WHERE word = 'hello'",
        ),
        ['9000'],
      );
      expect(
        await _selectStrings(database, 'SELECT COUNT(*) FROM saved_words'),
        ['1'],
      );
      // 备份中 hello 的调度属于未补入的收藏，不能留下无主调度。
      expect(
        await _selectStrings(database, 'SELECT COUNT(*) FROM memory_schedules'),
        ['4'],
      );
    });

    test('数据库合并失败时回滚媒体文件并撤销已写入的数据', () async {
      await _seedDeviceData(database, dataDir);
      final backupPath = await exportBackup();

      await database.customStatement(
        "UPDATE collections SET name = 'Edited' WHERE id = 'local-1'",
      );
      await _writeMedia(dataDir, 'audios/a-local.m4a', [9, 9, 9]);
      // 合并时 playback_states 的插入会被拒绝，前面的写入必须一起回滚。
      await database.customStatement('''
        CREATE TRIGGER block_playback_restore BEFORE INSERT ON playback_states
        BEGIN
          SELECT RAISE(ABORT, 'blocked');
        END
      ''');
      await database.customStatement('''
        CREATE TRIGGER block_playback_update BEFORE UPDATE ON playback_states
        BEGIN
          SELECT RAISE(ABORT, 'blocked');
        END
      ''');

      final prepared = await service.prepareImport(zipPath: backupPath);
      addTearDown(prepared.dispose);
      await expectLater(
        service.applyPreparedImport(prepared),
        throwsA(isA<Object>()),
      );

      expect(
        await _selectStrings(
          database,
          "SELECT name FROM collections WHERE id = 'local-1'",
        ),
        ['Edited'],
      );
      expect(await _readBytes(dataDir, 'audios/a-local.m4a'), [9, 9, 9]);
      expect(
        dataDir.listSync().whereType<Directory>().where(
          (dir) => p.basename(dir.path).startsWith('.backup_restore_rollback_'),
        ),
        isEmpty,
      );
    });

    test('媒体文件损坏时回滚已保护的本机文件', () async {
      await _seedDeviceData(database, dataDir);
      final backupPath = await exportBackup();
      _corruptStoredEntry(backupPath, 'media/audios/a-local.m4a');

      await database.customStatement(
        "UPDATE collections SET name = 'Edited' WHERE id = 'local-1'",
      );
      await _writeMedia(dataDir, 'audios/a-local.m4a', [9, 9, 9]);

      final prepared = await service.prepareImport(zipPath: backupPath);
      addTearDown(prepared.dispose);
      await expectLater(
        service.applyPreparedImport(prepared),
        throwsA(
          isA<BackupException>().having(
            (error) => error.code,
            'code',
            BackupFailureCode.corruptedArchive,
          ),
        ),
      );

      expect(await _readBytes(dataDir, 'audios/a-local.m4a'), [9, 9, 9]);
      expect(
        await _selectStrings(
          database,
          "SELECT name FROM collections WHERE id = 'local-1'",
        ),
        ['Edited'],
      );
    });

    test('数据库中的缺失媒体被跳过且不影响导出', () async {
      await _seedDeviceData(database, dataDir);
      await File(p.join(dataDir.path, 'subtitles/a-local.srt')).delete();

      final backupPath = await exportBackup();

      final manifest = await service.readManifest(backupPath);
      expect(manifest.mediaFileCount, 2);
      expect(
        _readArchive(backupPath).findFile('media/subtitles/a-local.srt'),
        isNull,
      );
    });

    test('拒绝 v3 及更早的全库备份', () async {
      final backup = File(p.join(root.path, 'legacy.elbak'));
      _writeBackupZip(backup.path, _manifest(version: 3, dbSha256: 'unused'), [
        0,
      ]);

      await expectLater(
        service.readManifest(backup.path),
        throwsA(_hasBackupCode(BackupFailureCode.unsupportedVersion)),
      );
      await expectLater(
        service.prepareImport(zipPath: backup.path),
        throwsA(_hasBackupCode(BackupFailureCode.unsupportedVersion)),
      );
    });

    test('拒绝数据结构版本不一致的备份', () async {
      final backup = File(p.join(root.path, 'schema.elbak'));
      _writeBackupZip(
        backup.path,
        _manifest(
          version: BackupManifest.currentVersion,
          schemaVersion: AppDatabase.currentSchemaVersion + 1,
          dbSha256: 'unused',
        ),
        [0],
      );

      await expectLater(
        service.prepareImport(zipPath: backup.path),
        throwsA(_hasBackupCode(BackupFailureCode.incompatibleVersion)),
      );
    });

    test('拒绝包含非本地合集的数据库', () async {
      await _seedDeviceData(database, dataDir);
      final snapshot = File(p.join(root.path, 'full_snapshot.sqlite'));
      await database.createBackupSnapshot(snapshot);
      final bytes = await snapshot.readAsBytes();
      final backup = File(p.join(root.path, 'non_local.elbak'));
      _writeBackupZip(
        backup.path,
        _manifest(
          version: BackupManifest.currentVersion,
          dbSha256: sha256.convert(bytes).toString(),
        ),
        bytes,
      );

      await expectLater(
        service.prepareImport(zipPath: backup.path),
        throwsA(_hasBackupCode(BackupFailureCode.invalidArchive)),
      );
    });

    test('数据库哈希不匹配时在写入前拒绝恢复', () async {
      final backup = File(p.join(root.path, 'hash.elbak'));
      _writeBackupZip(
        backup.path,
        _manifest(version: BackupManifest.currentVersion, dbSha256: 'bad'),
        [1, 2, 3],
      );

      await expectLater(
        service.prepareImport(zipPath: backup.path),
        throwsA(_hasBackupCode(BackupFailureCode.corruptedArchive)),
      );
    });

    test('桌面保存通过文件流复制完整备份', () async {
      final source = File(p.join(root.path, 'source.elbak'));
      final handle = await source.open(mode: FileMode.write);
      await handle.writeFrom(List<int>.generate(1024 * 1024, (i) => i % 251));
      await handle.close();
      final target = File(p.join(root.path, 'saved.elbak'));

      await copyBackupFileStreaming(source.path, target.path);

      expect(
        await sha256.bind(source.openRead()).first,
        await sha256.bind(target.openRead()).first,
      );
      expect(await target.length(), await source.length());
    });
  });

  group('BackupService ZIP 安全校验', () {
    late Directory root;
    late AppDatabase database;
    late BackupService service;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('backup_security_test_');
      database = AppDatabase(
        NativeDatabase.memory(setup: configureAppDatabaseConnection),
      );
      service = BackupService(database);
    });

    tearDown(() async {
      await database.close();
      if (await root.exists()) await root.delete(recursive: true);
    });

    for (final unsafePath in [
      '../outside',
      '/absolute/path',
      r'C:\absolute\path',
      'media/../../secret',
    ]) {
      test('拒绝危险路径 $unsafePath', () async {
        final backup = File(p.join(root.path, 'unsafe.elbak'));
        _writeZip(backup.path, [ArchiveFile.string(unsafePath, 'bad')]);

        await expectLater(
          service.readManifest(backup.path),
          throwsA(
            isA<BackupException>().having(
              (error) => error.code,
              'code',
              BackupFailureCode.unsafeArchive,
            ),
          ),
        );
      });
    }

    test('拒绝重复 entry', () async {
      final backup = File(p.join(root.path, 'duplicate.elbak'));
      _writeZip(backup.path, [
        ArchiveFile.string('manifest.json', '{}'),
        ArchiveFile.string('manifest.json', '{}'),
      ]);

      await expectLater(
        service.readManifest(backup.path),
        throwsA(
          isA<BackupException>().having(
            (error) => error.code,
            'code',
            BackupFailureCode.unsafeArchive,
          ),
        ),
      );
    });

    test('拒绝符号链接 entry', () async {
      final backup = File(p.join(root.path, 'symlink.elbak'));
      final symlink = ArchiveFile.string('media/audios/link', '../outside')
        ..mode = 0xa1ff;
      _writeZip(backup.path, [symlink]);

      await expectLater(
        service.readManifest(backup.path),
        throwsA(
          isA<BackupException>().having(
            (error) => error.code,
            'code',
            BackupFailureCode.unsafeArchive,
          ),
        ),
      );
    });

    test('拒绝加密 entry', () async {
      final backup = File(p.join(root.path, 'encrypted.elbak'));
      _writeZip(backup.path, [
        ArchiveFile.string('manifest.json', '{}'),
      ], password: 'secret');

      await expectLater(
        service.readManifest(backup.path),
        throwsA(
          isA<BackupException>().having(
            (error) => error.code,
            'code',
            BackupFailureCode.unsafeArchive,
          ),
        ),
      );
    });
  });
}

Future<void> _seedDeviceData(AppDatabase db, Directory dataDir) async {
  await _insertCollection(
    db,
    id: 'local-1',
    name: 'Local Course',
    localCoverPath: 'collection_covers/local-1.jpg',
  );
  await _insertAudio(
    db,
    id: 'a-local',
    name: 'Local Audio',
    path: 'audios/a-local.m4a',
    transcriptPath: 'subtitles/a-local.srt',
  );
  await _linkAudio(db, collectionId: 'local-1', audioId: 'a-local');
  await db
      .into(db.tags)
      .insert(
        TagsCompanion.insert(
          id: 't-1',
          name: '听力',
          color: 1,
          createdDate: _now,
          updatedAt: _now,
        ),
      );
  await db
      .into(db.audioItemTags)
      .insert(
        AudioItemTagsCompanion.insert(
          tagId: 't-1',
          audioItemId: 'a-local',
          addedAt: _now,
        ),
      );
  await _insertPlaybackState(db, 'a-local', 1000);
  await db
      .into(db.learningProgresses)
      .insert(
        LearningProgressesCompanion.insert(
          audioItemId: 'a-local',
          updatedAt: _now,
          totalStudyDurationMs: const Value(5000),
        ),
      );
  await db
      .into(db.stageCompletions)
      .insert(
        StageCompletionsCompanion.insert(
          audioItemId: 'a-local',
          stage: 'blindListen',
          subStage: 'listen',
          completedAt: _now,
          durationMs: const Value(3000),
        ),
      );

  // 本地音频上的收藏：句子、单词、意群，以及它们的复习调度与复习记录。
  await db
      .into(db.bookmarks)
      .insert(
        BookmarksCompanion.insert(
          audioItemId: 'a-local',
          sentenceText: 'Hello',
          startTime: 0,
          endTime: 1,
          createdAt: _now,
          updatedAt: _now,
          memorySubjectId: const Value('bm-1'),
        ),
      );
  await db
      .into(db.savedWords)
      .insert(
        SavedWordsCompanion.insert(
          word: 'hello',
          audioItemId: const Value('a-local'),
          memorySubjectId: const Value('sw-1'),
          totalStudyMs: const Value(4000),
          createdAt: _now,
          updatedAt: _now,
        ),
      );
  await db
      .into(db.savedSenseGroups)
      .insert(
        SavedSenseGroupsCompanion.insert(
          phraseText: 'a phrase',
          displayText: 'a phrase',
          audioItemId: const Value('a-local'),
          memorySubjectId: const Value('sg-1'),
          totalStudyMs: const Value(1000),
          createdAt: _now,
          updatedAt: _now,
        ),
      );
  await _insertSchedule(
    db,
    id: 'sch-bm-1',
    namespace: kSavedSentenceNamespace,
    subjectId: 'bm-1',
  );
  await _insertSchedule(
    db,
    id: 'sch-sw-1',
    namespace: kSavedWordOrPhraseNamespace,
    subjectId: 'sw-1',
  );
  await _insertSchedule(
    db,
    id: 'sch-sg-1',
    namespace: kSavedSenseGroupNamespace,
    subjectId: 'sg-1',
  );
  await db
      .into(db.memoryReviewEvents)
      .insert(
        MemoryReviewEventsCompanion.insert(
          id: 'ev-1',
          scheduleId: 'sch-bm-1',
          sequence: 1,
          operationId: 'op-1',
          rating: 'good',
          isLapse: false,
          reviewedAt: _now,
          responseTimeMs: const Value(2500),
          profileId: 'fsrs-default',
          profileVersion: 1,
          modelId: 'fsrs',
          modelStateVersion: 1,
          dueBefore: _now,
          dueAfter: _now,
          scheduleRevisionAfter: 1,
          createdAt: _now,
        ),
      );

  // 社区合集上的收藏：不属于本地合集，备份中不应出现。
  await _insertCollection(
    db,
    id: 'community-1',
    name: 'Shared',
    source: 'community',
    remoteId: 'remote-1',
  );
  await _insertAudio(
    db,
    id: 'a-community',
    name: 'Shared Audio',
    path: 'audios/a-community.m4a',
  );
  await _linkAudio(db, collectionId: 'community-1', audioId: 'a-community');
  await _insertPlaybackState(db, 'a-community', 2000);
  await db
      .into(db.bookmarks)
      .insert(
        BookmarksCompanion.insert(
          audioItemId: 'a-community',
          sentenceText: 'Shared',
          startTime: 0,
          endTime: 1,
          createdAt: _now,
          updatedAt: _now,
          memorySubjectId: const Value('bm-community'),
        ),
      );
  await _insertSchedule(
    db,
    id: 'sch-bm-community',
    namespace: kSavedSentenceNamespace,
    subjectId: 'bm-community',
  );

  await _insertCollection(
    db,
    id: 'podcast-1',
    name: 'Podcast',
    source: 'podcast',
  );
  await _insertAudio(
    db,
    id: 'a-podcast',
    name: 'Episode',
    path: 'audios/a-podcast.m4a',
  );
  await _linkAudio(db, collectionId: 'podcast-1', audioId: 'a-podcast');

  await db
      .into(db.syncClientStates)
      .insert(
        SyncClientStatesCompanion.insert(
          userId: 'user-1',
          clientId: 'client-1',
          updatedAt: _now,
        ),
      );

  await _writeMedia(dataDir, 'audios/a-local.m4a', [1, 2, 3]);
  await _writeMedia(dataDir, 'subtitles/a-local.srt', [4, 5]);
  await _writeMedia(dataDir, 'collection_covers/local-1.jpg', [0xFF, 0xD8]);
  await _writeMedia(dataDir, 'audios/a-community.m4a', [6]);
  await _writeMedia(dataDir, 'audios/a-podcast.m4a', [7]);
}

Future<void> _insertSchedule(
  AppDatabase db, {
  required String id,
  required String namespace,
  required String subjectId,
}) async {
  await db
      .into(db.memorySchedules)
      .insert(
        MemorySchedulesCompanion.insert(
          id: id,
          namespace: namespace,
          subjectId: subjectId,
          profileId: 'fsrs-default',
          profileVersion: 1,
          modelId: 'fsrs',
          modelStateVersion: 1,
          phase: 'review',
          status: 'active',
          dueAt: _now,
          createdAt: _now,
          updatedAt: _now,
        ),
      );
}

Future<void> _insertCollection(
  AppDatabase db, {
  required String id,
  required String name,
  String source = 'local',
  String? remoteId,
  String? localCoverPath,
}) async {
  await db
      .into(db.collections)
      .insert(
        CollectionsCompanion.insert(
          id: id,
          name: name,
          createdDate: _now,
          updatedAt: _now,
          source: Value(source),
          remoteId: Value(remoteId),
          localCoverPath: Value(localCoverPath),
        ),
      );
}

Future<void> _insertAudio(
  AppDatabase db, {
  required String id,
  required String name,
  required String path,
  String? transcriptPath,
}) async {
  await db
      .into(db.audioItems)
      .insert(
        AudioItemsCompanion.insert(
          id: id,
          name: name,
          addedDate: _now,
          updatedAt: _now,
          audioPath: Value(path),
          transcriptPath: Value(transcriptPath),
        ),
      );
}

Future<void> _linkAudio(
  AppDatabase db, {
  required String collectionId,
  required String audioId,
}) async {
  await db
      .into(db.collectionAudioItems)
      .insert(
        CollectionAudioItemsCompanion.insert(
          collectionId: collectionId,
          audioItemId: audioId,
          addedAt: _now,
        ),
      );
}

Future<void> _insertPlaybackState(
  AppDatabase db,
  String audioId,
  int positionMs,
) async {
  await db
      .into(db.playbackStates)
      .insert(
        PlaybackStatesCompanion.insert(
          audioItemId: audioId,
          positionMs: positionMs,
          savedAt: _now,
        ),
      );
}

Future<void> _writeMedia(
  Directory dataDir,
  String relativePath,
  List<int> bytes,
) async {
  final file = File(p.join(dataDir.path, relativePath));
  await file.parent.create(recursive: true);
  await file.writeAsBytes(bytes);
}

Future<List<int>> _readBytes(Directory dataDir, String relativePath) {
  return File(p.join(dataDir.path, relativePath)).readAsBytes();
}

Future<List<String>> _selectStrings(AppDatabase db, String sql) async {
  final rows = await db.customSelect(sql).get();
  return [for (final row in rows) row.data.values.first.toString()];
}

Future<int> _scalarInt(AppDatabase db, String sql) async {
  final row = await db.customSelect(sql).getSingle();
  return row.data.values.first as int;
}

List<String> _selectFromFile(String path, String sql) {
  final database = sqlite.sqlite3.open(path, mode: sqlite.OpenMode.readOnly);
  try {
    return [
      for (final row in database.select(sql)) row.values.first.toString(),
    ];
  } finally {
    database.close();
  }
}

Archive _readArchive(String backupPath) {
  return ZipDecoder().decodeBytes(File(backupPath).readAsBytesSync());
}

String _extractEntry(Archive archive, String name, Directory dir) {
  final file = File(p.join(dir.path, 'extracted_$name'));
  file.writeAsBytesSync(archive.findFile(name)!.content as List<int>);
  return file.path;
}

Matcher _hasBackupCode(BackupFailureCode code) {
  return isA<BackupException>().having((error) => error.code, 'code', code);
}

BackupManifest _manifest({
  required int version,
  int? schemaVersion,
  required String dbSha256,
}) {
  return BackupManifest(
    version: version,
    appVersion: '1.0.0',
    schemaVersion: schemaVersion ?? AppDatabase.currentSchemaVersion,
    createdAt: DateTime.utc(2026, 12, 2),
    platform: 'test',
    dbSha256: dbSha256,
    mediaFileCount: 0,
    totalSizeBytes: 1,
  );
}

void _writeBackupZip(String path, BackupManifest manifest, List<int> database) {
  _writeZip(path, [
    ArchiveFile.string('manifest.json', jsonEncode(manifest.toJson()))
      ..compression = CompressionType.none,
    ArchiveFile.bytes('database.sqlite', database)
      ..compression = CompressionType.none,
  ]);
}

void _writeZip(String path, List<ArchiveFile> entries, {String? password}) {
  final output = OutputFileStream(path);
  final encoder = ZipEncoder(password: password)..startEncode(output);
  for (final entry in entries) {
    encoder.add(entry);
  }
  encoder.endEncode();
  output.closeSync();
}

void _corruptStoredEntry(String path, String entryName) {
  final bytes = File(path).readAsBytesSync();
  final input = InputMemoryStream(bytes);
  final directory = ZipDirectory()..read(input);
  final header = directory.fileHeaders.firstWhere(
    (candidate) => candidate.filename == entryName,
  );
  final localHeader = InputMemoryStream(bytes)
    ..setPosition(header.localHeaderOffset + 26);
  final filenameLength = localHeader.readUint16();
  final extraLength = localHeader.readUint16();
  final payloadOffset =
      header.localHeaderOffset + 30 + filenameLength + extraLength;
  bytes[payloadOffset] ^= 0xff;
  File(path).writeAsBytesSync(bytes);
}
