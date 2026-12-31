/// 逐句练习模式。
library;

/// 单句练习时用户需要完成的动作。
///
/// 枚举名会写入持久化与同步数据，重命名会让已保存的选择失效。
enum SentencePracticeMode {
  /// 盲听：只听，可偷看字幕。
  blindListening,

  /// 整句听写：输入整句。
  fullDictation,

  /// 填空听写：在挖空处输入单词。
  typedCloze,

  /// 选词听写：从候选词中选词填入挖空处。
  wordBankCloze;

  /// 是否需要用户作答。作答期间播放流程不能自动切到下一句。
  bool get isDictation => this != blindListening;

  /// 是否需要挖空，即挖空比例设置是否生效。
  bool get usesBlanks => this == typedCloze || this == wordBankCloze;

  /// 解析持久化的枚举名；非法值返回 null，由调用方决定默认值。
  static SentencePracticeMode? tryParse(Object? raw) =>
      values.where((mode) => mode.name == raw).firstOrNull;
}

/// 挖空比例的可选档位（百分比）。
const List<int> kBlankRatioPercentOptions = [20, 30, 40, 50, 60, 70, 80];

/// 默认挖空比例（百分比）。
const int kDefaultBlankRatioPercent = 40;

/// 每句最多挖空数量，避免长句题量过大。
const int kMaxBlanksPerSentence = 10;

/// 解析持久化的挖空比例；不在档位内时返回 null。
int? tryParseBlankRatioPercent(Object? raw) =>
    raw is int && kBlankRatioPercentOptions.contains(raw) ? raw : null;
