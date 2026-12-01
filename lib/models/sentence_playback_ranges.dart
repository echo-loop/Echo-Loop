import '../models/sentence.dart';

/// 句子的实际播放范围 [start, end)。
class SentenceRange {
  const SentenceRange({required this.start, required this.end});

  final Duration start;
  final Duration end;
}

/// 「播放间隔」开启时的句子播放范围。
///
/// 每句的范围在原 cue [startTime, endTime] 的基础上，向相邻句之间的间隔方向扩展到中点：
/// - 左界：前一句 end 与本句 start 的中点；第一句为本句 start；
/// - 右界：本句 end 与下一句 start 的中点；最后一句为本句 end。
/// 相邻两句的范围首尾相接，句间间隔被完整播放，画面不再在句间跳动。
/// 第一句之前、最后一句之后的内容不属于任何句子，不播放。
///
/// 关闭时 [SentencePlaybackRanges.disabled] 返回原始 cue 边界，调用方无需分支，
/// 关闭路径的行为与未接入本模型时完全一致。
///
/// 调用方必须传入完整字幕列表：相邻句只从传入的列表中取，子集会让边界错误。
class SentencePlaybackRanges {
  const SentencePlaybackRanges._({
    required this.isEnabled,
    required this._rangesByIndex,
    required this.clampedCount,
  });

  /// 关闭状态：所有句子使用原始 cue 边界。
  const SentencePlaybackRanges.disabled()
    : isEnabled = false,
      _rangesByIndex = const {},
      clampedCount = 0;

  /// 开启状态下按完整字幕列表预计算每句范围。
  factory SentencePlaybackRanges.build({required List<Sentence> sentences}) {
    final ordered = [...sentences]
      ..sort((a, b) => a.startTime.compareTo(b.startTime));
    final ranges = <int, SentenceRange>{};
    var clampedCount = 0;

    for (var i = 0; i < ordered.length; i++) {
      final current = ordered[i];
      final previous = i > 0 ? ordered[i - 1] : null;
      final next = i < ordered.length - 1 ? ordered[i + 1] : null;

      var start = previous == null
          ? current.startTime
          : _midpoint(previous.endTime, current.startTime);
      var end = next == null
          ? current.endTime
          : _midpoint(current.endTime, next.startTime);

      // 字幕重叠时中点可能落在原 cue 内部，必须保证范围包含原 cue。
      if (start > current.startTime) {
        start = current.startTime;
        clampedCount++;
      }
      if (end < current.endTime) {
        end = current.endTime;
        clampedCount++;
      }
      ranges[current.index] = SentenceRange(start: start, end: end);
    }

    return SentencePlaybackRanges._(
      isEnabled: true,
      rangesByIndex: ranges,
      clampedCount: clampedCount,
    );
  }

  final bool isEnabled;

  /// 因字幕重叠而被裁剪到原 cue 边界的次数，供日志诊断。
  final int clampedCount;

  final Map<int, SentenceRange> _rangesByIndex;

  /// 句子应播放的范围；不在构建列表中的句子退回原始 cue 边界。
  SentenceRange rangeOf(Sentence sentence) =>
      _rangesByIndex[sentence.index] ??
      SentenceRange(start: sentence.startTime, end: sentence.endTime);

  /// 返回范围替换为扩展范围后的句子副本，供只接收 Sentence 的播放接口使用。
  Sentence expand(Sentence sentence) {
    final range = rangeOf(sentence);
    return sentence.copyWith(startTime: range.start, endTime: range.end);
  }

  /// 位置是否落在句子的播放范围内（左闭右开）。
  bool contains(Sentence sentence, Duration position) {
    final range = rangeOf(sentence);
    return position >= range.start && position < range.end;
  }
}

Duration _midpoint(Duration a, Duration b) {
  final micros = a.inMicroseconds + (b.inMicroseconds - a.inMicroseconds) ~/ 2;
  return Duration(microseconds: micros);
}
