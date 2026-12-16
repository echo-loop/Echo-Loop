import 'dart:io';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v71 → v72 删除旧 TTS 合成缓存表', () async {
    final directory = await Directory.systemTemp.createTemp('db-v72-test-');
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final file = File('${directory.path}/legacy.db');

    final seed = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    await seed.customSelect('SELECT 1').get();
    await seed.close();

    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('''
      CREATE TABLE tts_cache (
        cache_key TEXT PRIMARY KEY NOT NULL,
        file_path TEXT NOT NULL
      )
    ''');
    raw.execute('PRAGMA user_version = 71');
    raw.close();

    final migrated = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    await migrated.customSelect('SELECT 1').get();
    final table = await migrated
        .customSelect(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'tts_cache'",
        )
        .getSingleOrNull();

    expect(table, isNull);
    expect(migrated.schemaVersion, AppDatabase.currentSchemaVersion);
    await migrated.close();
  });
}
