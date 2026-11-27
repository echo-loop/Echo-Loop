import 'dart:async';

/// 资料加载失败的社区合集本地 ID，仅保存在内存中。
///
/// 写入方只有 [CommunitySyncService]：每次同步尝试后记录结果。UI 只读取 [ids] 或订阅 [changes]，
/// 不依赖同步服务本身，因此读取状态不需要拉起数据库或网络相关的依赖。
class CommunityContentFailureStore {
  Set<String> _ids = const <String>{};
  final _changes = StreamController<Set<String>>.broadcast();

  Set<String> get ids => _ids;
  Stream<Set<String>> get changes => _changes.stream;

  /// 记录一次同步尝试的结果：失败则加入，成功或下架则移出。结果不变时不通知。
  void recordAttempt(String localId, {required bool failed}) {
    if (_ids.contains(localId) == failed) return;
    _replace(failed ? {..._ids, localId} : ({..._ids}..remove(localId)));
  }

  /// 全量同步开始时丢弃已不在订阅中的合集（取消订阅或被删除）的记录。
  void retainOnly(Set<String> activeLocalIds) {
    final next = _ids.intersection(activeLocalIds);
    if (next.length != _ids.length) _replace(next);
  }

  void dispose() {
    _changes.close();
  }

  void _replace(Set<String> next) {
    _ids = next;
    _changes.add(next);
  }
}
