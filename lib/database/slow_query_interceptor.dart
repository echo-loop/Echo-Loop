/// 数据库慢操作日志。
library;

import 'package:drift/drift.dart';

import '../services/app_logger.dart';

/// 记录耗时达到 [threshold] 的 SQL 与事务，用于定位谁长时间占用数据库。
///
/// 数据库逐条执行操作，后来的要排队。`activeMs` 从上一个操作完成时算起，近似
/// 实际执行耗时；`waitMs` 是在此之前的排队时间。只记 SQL 文本与参数个数，参数可能
/// 含用户内容，不写入日志。
class SlowQueryInterceptor extends QueryInterceptor {
  SlowQueryInterceptor({this.threshold = const Duration(milliseconds: 200)});

  final Duration threshold;

  static const _maxSqlLength = 300;

  final Stopwatch _clock = Stopwatch()..start();
  Duration _lastCompletedAt = Duration.zero;
  final Expando<_TransactionTrace> _transactions = Expando();

  Future<T> _trace<T>(
    QueryExecutor executor,
    String operation,
    String sql,
    Future<T> Function() run, {
    int argCount = 0,
  }) async {
    final startedAt = _clock.elapsed;
    final transaction = _transactions[executor];
    transaction?.statementCount++;
    T? result;
    try {
      return result = await run();
    } finally {
      final completedAt = _clock.elapsed;
      final activeFrom = _lastCompletedAt > startedAt
          ? _lastCompletedAt
          : startedAt;
      _lastCompletedAt = completedAt;
      if (completedAt - startedAt >= threshold) {
        final text = sql.replaceAll(RegExp(r'\s+'), ' ').trim();
        AppLogger.log(
          'SlowQuery',
          'event=slow_query op=$operation '
              'totalMs=${(completedAt - startedAt).inMilliseconds} '
              'waitMs=${(activeFrom - startedAt).inMilliseconds} '
              'activeMs=${(completedAt - activeFrom).inMilliseconds} '
              'inTransaction=${transaction != null} '
              'rows=${result is List ? result.length : '-'} args=$argCount '
              'sql=${text.length > _maxSqlLength ? '${text.substring(0, _maxSqlLength)}…' : text}',
        );
      }
    }
  }

  @override
  Future<bool> ensureOpen(
    QueryExecutor executor,
    QueryExecutorUser user,
  ) async {
    final isOpen = await executor.ensureOpen(user);
    // 事务拿到数据库后才开始计时，排队时间不算占用。
    if (executor is TransactionExecutor) {
      _transactions[executor] ??= _TransactionTrace(_clock.elapsed);
    }
    return isOpen;
  }

  Future<void> _endTransaction(
    TransactionExecutor inner,
    String outcome,
    Future<void> Function() end,
  ) async {
    try {
      await end();
    } finally {
      final trace = _transactions[inner];
      if (trace != null) {
        _lastCompletedAt = _clock.elapsed;
        final held = _lastCompletedAt - trace.startedAt;
        if (held >= threshold) {
          AppLogger.log(
            'SlowQuery',
            'event=slow_transaction outcome=$outcome '
                'heldMs=${held.inMilliseconds} '
                'statements=${trace.statementCount}',
          );
        }
      }
    }
  }

  @override
  Future<void> commitTransaction(TransactionExecutor inner) =>
      _endTransaction(inner, 'commit', inner.send);

  @override
  Future<void> rollbackTransaction(TransactionExecutor inner) =>
      _endTransaction(inner, 'rollback', inner.rollback);

  @override
  Future<void> runBatched(
    QueryExecutor executor,
    BatchedStatements statements,
  ) => _trace(
    executor,
    'batch',
    statements.statements.firstOrNull ?? '',
    () => executor.runBatched(statements),
    argCount: statements.arguments.length,
  );

  @override
  Future<void> runCustom(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _trace(
    executor,
    'custom',
    statement,
    () => executor.runCustom(statement, args),
    argCount: args.length,
  );

  @override
  Future<int> runInsert(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _trace(
    executor,
    'insert',
    statement,
    () => executor.runInsert(statement, args),
    argCount: args.length,
  );

  @override
  Future<int> runDelete(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _trace(
    executor,
    'delete',
    statement,
    () => executor.runDelete(statement, args),
    argCount: args.length,
  );

  @override
  Future<int> runUpdate(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _trace(
    executor,
    'update',
    statement,
    () => executor.runUpdate(statement, args),
    argCount: args.length,
  );

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) => _trace(
    executor,
    'select',
    statement,
    () => executor.runSelect(statement, args),
    argCount: args.length,
  );
}

class _TransactionTrace {
  _TransactionTrace(this.startedAt);

  final Duration startedAt;
  int statementCount = 0;
}
