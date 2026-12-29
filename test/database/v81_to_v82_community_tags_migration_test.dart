import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v81 → v82 补充社区标签与关键词汇列，已有素材保留', () async {
    final directory = Directory.systemTemp.createTempSync('v81_v82_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/echo_loop.db');
    AppDatabase open() => AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );

    var database = open();
    final now = DateTime.utc(2026, 12, 29);
    await database.audioItemDao.upsert(
      AudioItemsCompanion.insert(
        id: 'audio-1',
        name: 'Lesson',
        addedDate: now,
        updatedAt: now,
        difficulty: const Value('B2'),
      ),
    );
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('ALTER TABLE audio_items DROP COLUMN community_tags_json');
    raw.execute('ALTER TABLE audio_items DROP COLUMN key_vocabulary_json');
    raw.execute('PRAGMA user_version = 81');
    raw.close();

    database = open();
    addTearDown(database.close);
    final item = await database.audioItemDao.getById('audio-1');
    expect(item?.difficulty, 'B2');
    expect(item?.communityTagsJson, isNull);
    expect(item?.keyVocabularyJson, isNull);
  });
}
