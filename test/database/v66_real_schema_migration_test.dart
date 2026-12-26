import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

/// 各表的列名，用于比较升级后与全新安装的结构。
Map<String, Set<String>> _columnsByTable(File file) {
  final raw = sqlite.sqlite3.open(file.path);
  try {
    return {
      for (final table in raw.select(
        "SELECT name FROM sqlite_master WHERE type = 'table' "
        "AND name NOT LIKE 'sqlite_%'",
      ))
        table['name'] as String: {
          for (final column in raw.select(
            'PRAGMA table_info("${table['name']}")',
          ))
            column['name'] as String,
        },
    };
  } finally {
    raw.close();
  }
}

AppDatabase _open(File file) =>
    AppDatabase(NativeDatabase(file, setup: configureAppDatabaseConnection));

/// 直接使用 1.0.47 发布版的真实表结构，不从当前结构倒推，避免新加的列被误带入旧库。
void main() {
  test('1.0.47（v66）直接升级到最新版：收藏与学习进度保留，表结构与全新安装一致', () async {
    final directory = Directory.systemTemp.createTempSync('fluency_v66_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/echo_loop.db');
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute(
      File('test/database/fixtures/v66_app_1_0_47.sql').readAsStringSync(),
    );
    raw.execute('''
      INSERT INTO audio_items (id, name, audio_path, added_date, updated_at)
      VALUES ('audio-1', 'Audio', 'audio.mp3', 0, 0);
      INSERT INTO learning_progresses
        (audio_item_id, blind_listen_pass_count, updated_at)
      VALUES ('audio-1', 3, 0);
      INSERT INTO bookmarks (memory_subject_id, audio_item_id, sentence_index,
        sentence_text, start_time, end_time, created_at, updated_at, deleted_at)
      VALUES ('s-1', 'audio-1', 0, 'Hello.', 1.0, 2.0, 0, 0, NULL),
             ('s-2', 'audio-1', 1, 'Bye.', 2.0, 3.0, 0, 0, 5);
      INSERT INTO saved_words (word, memory_subject_id, audio_item_id,
        sentence_index, sentence_text, sentence_start_ms, sentence_end_ms,
        practice_count, created_at, updated_at)
      VALUES ('hold on to', 'w-1', 'audio-1', 0, 'Hello.', 1000, 2000, 4, 0, 0);
      INSERT INTO saved_sense_groups (phrase_text, memory_subject_id,
        display_text, audio_item_id, sentence_index, created_at, updated_at)
      VALUES ('as a result', 'g-1', 'As a result,', 'audio-1', 0, 0, 0);
      PRAGMA user_version = 66;
    ''');
    raw.close();

    final database = _open(file);
    final bookmarks = {
      for (final row in await database.select(database.bookmarks).get())
        row.memorySubjectId: row.deletedAt != null,
    };
    expect(bookmarks, {'s-1': false, 's-2': true});
    final word = (await database.savedWordDao.getAll()).single;
    expect(word.word, 'hold on to');
    expect(word.memorySubjectId, 'w-1');
    expect(word.sentenceStartMs, 1000);
    expect(word.practiceCount, 4);
    expect(word.displayText, isNull);
    final group = (await database.savedSenseGroupDao.getAll()).single;
    expect(group.displayText, 'As a result,');
    expect(group.memorySubjectId, 'g-1');
    final progress = await database
        .select(database.learningProgresses)
        .getSingle();
    expect(progress.blindListenPassCount, 3);

    // 升级后的库可正常写入新列。
    await (database.update(database.savedWords))
        .write(const SavedWordsCompanion(displayText: Value('hold on to ...')));
    await database.close();

    final freshFile = File('${directory.path}/fresh.db');
    final fresh = _open(freshFile);
    await fresh.customSelect('SELECT 1').get();
    await fresh.close();
    expect(_columnsByTable(file), _columnsByTable(freshFile));
  });
}
