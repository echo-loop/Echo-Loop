import 'dart:io';

import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/daos/saved_word_dao.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v80 → v81 补充单词显示文本列，已有收藏仍显示词形本身', () async {
    final directory = Directory.systemTemp.createTempSync('v80_v81_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/echo_loop.db');

    var database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    await database.savedWordDao.saveWord(word: 'hold on to');
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('ALTER TABLE saved_words DROP COLUMN display_text');
    raw.execute('PRAGMA user_version = 80');
    raw.close();

    database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(database.close);

    final word = (await database.savedWordDao.getAll()).single;
    expect(word.displayText, isNull);
    expect(word.effectiveDisplayText, 'hold on to');
  });
}
