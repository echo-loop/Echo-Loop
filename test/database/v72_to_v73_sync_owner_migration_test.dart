import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/features/user_sync/data/sync_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  test('v72→v73 保留队列和旧订阅，账号归属等待首次选择', () async {
    final dir = Directory.systemTemp.createTempSync('sync-owner-migration');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/test.sqlite');
    var db = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    var repository = SyncRepository(database: db);
    final client = await repository.getOrCreateClient('user-a');
    await repository.enqueue(
      scope: client.scope,
      entityType: 'collection_subscription',
      naturalKey: '11111111-1111-4111-8111-111111111111',
      action: 'subscribe',
      baseVersion: null,
      data: {'collectionId': '11111111-1111-4111-8111-111111111111'},
      writeLocal: (db) async {
        await db.collectionDao.upsert(
          CollectionsCompanion.insert(
            id: 'legacy',
            name: '旧订阅',
            source: const Value('community'),
            createdDate: DateTime.utc(2026),
            updatedAt: DateTime.utc(2026),
          ),
        );
      },
    );
    await db.close();
    final raw = sqlite.sqlite3.open(file.path);
    raw.execute('ALTER TABLE collections DROP COLUMN sync_owner_user_id');
    raw.execute(
      'ALTER TABLE collections DROP COLUMN community_content_pending',
    );
    raw.execute('PRAGMA user_version = 72');
    raw.close();
    db = AppDatabase(
      NativeDatabase(file, setup: configureAppDatabaseConnection),
    );
    addTearDown(db.close);
    repository = SyncRepository(database: db);
    final restored = await repository.getOrCreateClient('user-a');
    expect(restored.scope.clientId, client.scope.clientId);
    expect((await repository.pendingMutations(restored.scope)).length, 1);
    final local = await db.collectionDao.getById('legacy');
    expect(local!.name, '旧订阅');
    expect(local.syncOwnerUserId, isNull);
    expect(local.communityContentPending, isFalse);
    expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
  });
}
