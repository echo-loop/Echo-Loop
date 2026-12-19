import 'dart:io';

import 'package:drift/drift.dart' show Value, Variable;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v76 缺少网盘订阅列时补列并保留合集数据', () async {
    final directory = Directory.systemTemp.createTempSync('v76_v77_cloud_');
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
    final file = File('${directory.path}/echo_loop.db');

    var database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    await database.collectionDao.upsert(
      CollectionsCompanion.insert(
        id: 'cloud-folder',
        name: '网盘合集',
        createdDate: DateTime.utc(2026),
        updatedAt: DateTime.utc(2026),
        cloudProvider: const Value('baidu'),
        cloudAccountId: const Value('account-1'),
        cloudFolderPath: const Value('/English'),
      ),
    );
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    try {
      raw.execute('ALTER TABLE collections DROP COLUMN cloud_provider');
      raw.execute('ALTER TABLE collections DROP COLUMN cloud_account_id');
      raw.execute('ALTER TABLE collections DROP COLUMN cloud_folder_path');
      raw.execute('PRAGMA user_version = 76');
    } finally {
      raw.close();
    }

    database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(database.close);

    final collection = await database
        .customSelect(
          'SELECT id, name, cloud_provider, cloud_account_id, cloud_folder_path '
          'FROM collections WHERE id = ?',
          variables: [const Variable<String>('cloud-folder')],
        )
        .getSingle();
    expect(collection.data['name'], '网盘合集');
    expect(collection.data['cloud_provider'], isNull);
    expect(collection.data['cloud_account_id'], isNull);
    expect(collection.data['cloud_folder_path'], isNull);

    final version = await database
        .customSelect('PRAGMA user_version')
        .getSingle();
    expect(version.read<int>('user_version'), AppDatabase.currentSchemaVersion);
  });

  test('v77 数据库仍缺少网盘订阅列时启动自愈补列', () async {
    final directory = Directory.systemTemp.createTempSync('v77_cloud_repair_');
    addTearDown(() {
      if (directory.existsSync()) directory.deleteSync(recursive: true);
    });
    final file = File('${directory.path}/echo_loop.db');

    var database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    await database.customSelect('SELECT 1 FROM collections LIMIT 1').get();
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    try {
      raw.execute('ALTER TABLE collections DROP COLUMN cloud_provider');
      raw.execute('ALTER TABLE collections DROP COLUMN cloud_account_id');
      raw.execute('ALTER TABLE collections DROP COLUMN cloud_folder_path');
      raw.execute('PRAGMA user_version = 77');
    } finally {
      raw.close();
    }

    database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(database.close);
    final columns = await database
        .customSelect('PRAGMA table_info(collections)')
        .get();
    final names = columns.map((row) => row.data['name']).toSet();
    expect(
      names,
      containsAll(['cloud_provider', 'cloud_account_id', 'cloud_folder_path']),
    );
  });
}
