import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v79 → v80 只清除导入与设备转录字幕的推算词级时间戳', () async {
    final directory = Directory.systemTemp.createTempSync('v79_v80_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final file = File('${directory.path}/echo_loop.db');
    const srt = '1\n00:00:00,000 --> 00:00:01,000\nHi\n';
    const words = '[{"word":"Hi","startTime":0.0,"endTime":1.0}]';

    var database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    // 0 本地导入、1 AI 转录、2 设备转录、null 来源未知。
    for (final source in [0, 1, 2, null]) {
      await database
          .into(database.audioItems)
          .insert(
            AudioItemsCompanion.insert(
              id: '$source',
              name: '$source',
              addedDate: DateTime.utc(2026),
              updatedAt: DateTime.utc(2026),
              transcriptSource: Value(source),
              transcriptSrt: const Value(srt),
              wordTimestampsJson: const Value(words),
            ),
          );
    }
    await database.close();

    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('PRAGMA user_version = 79');
    raw.close();

    database = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(database.close);

    final rows = await database.select(database.audioItems).get();
    expect(
      {for (final row in rows) row.id: row.wordTimestampsJson},
      {'0': null, '1': words, '2': null, 'null': words},
    );
    expect(rows.map((row) => row.transcriptSrt), everyElement(srt));
  });
}
