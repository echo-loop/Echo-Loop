import 'package:echo_loop/services/app_logger.dart';
import 'package:flutter_test/flutter_test.dart';

/// 一条带 `event=` 的结构化同步日志。
class SyncLogEvent {
  SyncLogEvent(this.tag, this.message)
    : name = RegExp(r'event=(\w+)').firstMatch(message)!.group(1)!,
      fields = {
        for (final match in RegExp(r'(\w+)=(\S*)').allMatches(message))
          match.group(1)!: match.group(2)!,
      };

  final String tag;
  final String message;
  final String name;
  final Map<String, String> fields;

  bool matches(String event, Map<String, String> where) =>
      name == event &&
      where.entries.every((entry) => fields[entry.key] == entry.value);

  @override
  String toString() => '[$tag] $message';
}

/// 记录同步相关的结构化日志，用于核对事件是否发生及先后顺序。
///
/// 通过 [AppLogger] 监听逐条收集，不受内存环形缓冲 500 条上限影响。
class SyncLogRecorder {
  SyncLogRecorder() {
    AppLogger.instance.addListener(_onLog);
  }

  static const _tags = {
    'UserSync',
    'UserSyncStore',
    'UserSyncSession',
    'UserSyncProgress',
    'UserSyncFavorites',
    'CommunityCollectionRepo',
    'Backup',
  };

  final List<SyncLogEvent> events = [];

  void _onLog() {
    final entries = AppLogger.instance.entries;
    if (entries.isEmpty) return;
    final entry = entries.last;
    if (!_tags.contains(entry.tag) || !entry.message.contains('event=')) {
      return;
    }
    events.add(SyncLogEvent(entry.tag, entry.message));
  }

  /// 当前事件数，用作后续断言的起点。
  int get mark => events.length;

  List<SyncLogEvent> since(int mark) => events.sublist(mark);

  Iterable<SyncLogEvent> where(
    String event, {
    Map<String, String> where = const {},
    int from = 0,
  }) => events.skip(from).where((item) => item.matches(event, where));

  int count(
    String event, {
    Map<String, String> where = const {},
    int from = 0,
  }) => this.where(event, where: where, from: from).length;

  /// 第一个匹配的事件；未出现时返回 null。
  SyncLogEvent? first(
    String event, {
    Map<String, String> where = const {},
    int from = 0,
  }) => this.where(event, where: where, from: from).firstOrNull;

  String describe({int from = 0}) =>
      events.skip(from).map((event) => '  $event').join('\n');

  /// 断言事件按给定顺序出现（允许中间穿插其它事件）。
  void expectInOrder(
    List<(String, Map<String, String>)> expected, {
    int from = 0,
  }) {
    var index = from;
    for (final (event, where) in expected) {
      final found = events
          .skip(index)
          .toList()
          .indexWhere((item) => item.matches(event, where));
      if (found < 0) {
        throw TestFailure(
          '未按顺序找到同步日志: $event $where\n从第 $index 条起的事件:\n${describe(from: index)}',
        );
      }
      index += found + 1;
    }
  }

  void dispose() => AppLogger.instance.removeListener(_onLog);
}
