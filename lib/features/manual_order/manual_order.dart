/// 手动排序的纯逻辑，合集列表与合集内文件共用。
library;

/// 把 [reordered] 的新顺序合并进 [previous]，返回完整顺序。
///
/// 界面上能拖动的往往只是一部分：资料未补全的订阅不展示，本机合集也不参与多端同步。
/// 因此只在 [reordered] 原先占据的位置之间调整，其余条目留在原位；
/// [previous] 中没有的条目跟随 [reordered] 的相对顺序，剩余的追加到末尾。
List<String> mergeManualOrder({
  required List<String> previous,
  required List<String> reordered,
}) {
  final moved = reordered.toSet();
  final next = moved.iterator;
  final merged = <String>[
    for (final key in previous.toSet())
      if (!moved.contains(key)) key else if (next.moveNext()) next.current,
  ];
  while (next.moveNext()) {
    merged.add(next.current);
  }
  return merged;
}
