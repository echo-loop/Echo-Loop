import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:echo_loop/database/app_database.dart';
import 'package:echo_loop/database/slow_query_interceptor.dart';
import 'package:echo_loop/services/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AppDatabase open(Duration threshold) {
    final database = AppDatabase(
      NativeDatabase.memory(setup: configureAppDatabaseConnection)
          .interceptWith(SlowQueryInterceptor(threshold: threshold)),
    );
    addTearDown(database.close);
    return database;
  }

  List<String> slowLogs() => [
    for (final entry in AppLogger.instance.entries)
      if (entry.tag == 'SlowQuery') entry.message,
  ];

  test('达到阈值时记录 SQL 与事务占用，但不记录参数内容', () async {
    final database = open(Duration.zero);
    await database.customSelect('SELECT 1').get();
    AppLogger.instance.clear();

    await database.transaction(() async {
      await database
          .customSelect(
            'SELECT ? AS value',
            variables: [Variable.withString('private-text')],
          )
          .get();
    });

    final logs = slowLogs();
    expect(
      logs,
      contains(
        allOf(
          contains('op=select'),
          contains('inTransaction=true'),
          contains('rows=1 args=1 sql=SELECT ? AS value'),
        ),
      ),
    );
    expect(
      logs,
      contains(
        allOf(contains('event=slow_transaction'), contains('statements=1')),
      ),
    );
    expect(logs.join(), isNot(contains('private-text')));
  });

  test('未达到阈值时不记录，事务失败仍回滚并抛出原错误', () async {
    final database = open(const Duration(minutes: 1));
    AppLogger.instance.clear();

    await database.customStatement('CREATE TABLE probe (id INTEGER)');
    await expectLater(
      database.transaction(() async {
        await database.customStatement('INSERT INTO probe VALUES (1)');
        throw StateError('abort');
      }),
      throwsStateError,
    );

    expect(await database.customSelect('SELECT * FROM probe').get(), isEmpty);
    expect(slowLogs(), isEmpty);
  });
}
