/// 练习断点的有效期判断，各练习任务共用。
library;

/// 断点是否有效（距今 ≤3 天）。
bool isBreakpointValid(DateTime? savedAt) {
  if (savedAt == null) return false;
  return DateTime.now().difference(savedAt).inDays <= 3;
}
