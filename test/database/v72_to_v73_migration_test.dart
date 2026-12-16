import 'dart:io';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v72 → v73 新增网盘字段，保留播客和本地合集', () async {
    final dir = await Directory.systemTemp.createTemp('cloud-v72-');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}/legacy.db');
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('''
      CREATE TABLE collections (id TEXT PRIMARY KEY,source TEXT,podcast_feed_url TEXT);
      INSERT INTO collections VALUES
        ('podcast','podcast','https://example.org/feed'),
        ('local','local',NULL);
      PRAGMA user_version = 72;
    ''');
    raw.close();
    final db = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(db.close);
    final rows = await db.customSelect('''
      SELECT id, podcast_feed_url, cloud_provider, cloud_account_id, cloud_folder_path
      FROM collections ORDER BY id
    ''').get();
    expect(rows.map((row) => row.read<String>('id')), ['local', 'podcast']);
    expect(rows.first.data['podcast_feed_url'], isNull);
    expect(rows.last.data['podcast_feed_url'], 'https://example.org/feed');
    for (final row in rows) {
      expect(row.data['cloud_provider'], isNull);
      expect(row.data['cloud_account_id'], isNull);
      expect(row.data['cloud_folder_path'], isNull);
    }
  });
}
