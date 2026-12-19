import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // 正式版 v72 没有同步表，升级到 v77 后仍可能缺失。
  for (final version in [72, 77]) {
    test('v$version 缺少同步表时升级后可初始化同步并读取队列和基线', () async {
      final db = AppDatabase(
        NativeDatabase.memory(
          setup: (raw) {
            configureAppDatabaseConnection(raw);
            raw.execute('CREATE TABLE collections (id TEXT PRIMARY KEY)');
            raw.execute('PRAGMA user_version = $version');
          },
        ),
      );
      addTearDown(db.close);
      final repository = SyncRepository(database: db);
      final client = await repository.getOrCreateClient('user-a');
      expect(await repository.pendingMutations(client.scope), isEmpty);
      expect(await repository.authoritativeRecords(client.scope), isEmpty);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    });
  }
}
