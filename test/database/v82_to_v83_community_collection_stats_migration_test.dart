import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v82 → v83 补充合集词汇量与难度区间列，已有合集保留', () async {
    final directory = Directory.systemTemp.createTempSync('v82_v83_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/echo_loop.db');
    AppDatabase open() => AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );

    var database = open();
    final now = DateTime.utc(2026, 12, 29);
    await database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: 'collection-1',
        name: 'TPO',
        createdDate: now,
        updatedAt: now,
        source: const Value('community'),
      ),
    );
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    for (final column in [
      'vocabulary_count',
      'difficulty_min',
      'difficulty_max',
    ]) {
      raw.execute('ALTER TABLE collections DROP COLUMN $column');
    }
    raw.execute('PRAGMA user_version = 82');
    raw.close();

    database = open();
    addTearDown(database.close);
    final collection = await database.collectionDao.getById('collection-1');
    expect(collection?.name, 'TPO');
    expect(collection?.vocabularyCount, isNull);
    expect(collection?.difficultyMin, isNull);
    expect(collection?.difficultyMax, isNull);
  });
}
