/// 难句跟读与补练共用的停顿、遍数计算。
library;

/// 跟读模式停顿计算：clamp(1s + 0.6×句长, 2s, 20s)
///
/// 与精听 smart 模式统一公式。
Duration listenAndRepeatPauseCalculator(Duration sentenceDuration) {
  final ms = 1000 + (sentenceDuration.inMilliseconds * 0.6).round();
  return Duration(milliseconds: ms.clamp(2000, 20000));
}

/// 根据难度等级返回目标播放遍数
///
/// 当前所有难度统一返回 3 遍（难句跟读默认三遍）。保留按难度入参的 switch
/// 结构，便于以后再按难度差异化调整遍数，无需改动调用方。
int targetPlayCountForDifficulty(int difficultyValue) {
  return switch (difficultyValue) {
    0 => 3, // veryEasy
    1 => 3, // easy
    2 => 3, // medium
    3 => 3, // hard
    4 => 3, // veryHard
    _ => 3, // 默认
  };
}
