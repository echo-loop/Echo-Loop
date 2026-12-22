import 'dart:io';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v78 → v79 补充文件排序来源列，已有合集保持自动排序', () async {
    final directory = Directory.systemTemp.createTempSync('v78_v79_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/echo_loop.db');

    var database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    await database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: 'c1',
        name: '合集',
        createdDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
      ),
    );
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('ALTER TABLE collections DROP COLUMN item_order_mode');
    raw.execute('PRAGMA user_version = 78');
    raw.close();

    database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(database.close);

    final row = (await database.collectionDao.getAllVisible()).single;
    expect(row.name, '合集');
    expect(row.itemOrderMode, 'automatic');
  });
}
