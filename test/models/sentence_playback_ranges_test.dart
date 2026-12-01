import 'package:echo_loop/models/sentence.dart';
import 'package:echo_loop/models/sentence_playback_ranges.dart';
import 'package:flutter_test/flutter_test.dart';

Sentence _s(int index, int startMs, int endMs) => Sentence(
  index: index,
  text: 'sentence $index',
  startTime: Duration(milliseconds: startMs),
  endTime: Duration(milliseconds: endMs),
);

void main() {
  group('SentencePlaybackRanges.disabled', () {
    test('关闭时每句范围与原始 startTime/endTime 完全一致', () {
      final ranges = SentencePlaybackRanges.disabled();
      final sentence = _s(0, 1000, 2000);

      expect(ranges.isEnabled, isFalse);
      final range = ranges.rangeOf(sentence);
      expect(range.start, sentence.startTime);
      expect(range.end, sentence.endTime);
      expect(ranges.expand(sentence).startTime, sentence.startTime);
      expect(ranges.expand(sentence).endTime, sentence.endTime);
    });

    test('关闭时 contains 与原 [start, end) 判断一致', () {
      final ranges = SentencePlaybackRanges.disabled();
      final sentence = _s(0, 1000, 2000);

      expect(
        ranges.contains(sentence, const Duration(milliseconds: 1000)),
        isTrue,
      );
      expect(
        ranges.contains(sentence, const Duration(milliseconds: 1999)),
        isTrue,
      );
      expect(
        ranges.contains(sentence, const Duration(milliseconds: 2000)),
        isFalse,
      );
      expect(
        ranges.contains(sentence, const Duration(milliseconds: 1500)),
        isTrue,
      );
      expect(
        ranges.contains(sentence, const Duration(milliseconds: 999)),
        isFalse,
      );
    });
  });

  group('SentencePlaybackRanges.build（开启）', () {
    // 句 0 [1s, 2s]，句 1 [4s, 5s]：句间间隔的中点为 3s。
    final sentences = [_s(0, 1000, 2000), _s(1, 4000, 5000)];

    test('第一句从自身 start 开始，到与第二句的中点结束', () {
      final ranges = SentencePlaybackRanges.build(sentences: sentences);
      final first = ranges.rangeOf(sentences[0]);

      expect(ranges.isEnabled, isTrue);
      expect(first.start, const Duration(milliseconds: 1000));
      expect(first.end, const Duration(milliseconds: 3000)); // (2000+4000)/2
    });

    test('最后一句从与前一句的中点开始，到自身 end 结束', () {
      final ranges = SentencePlaybackRanges.build(sentences: sentences);
      final last = ranges.rangeOf(sentences[1]);

      expect(last.start, const Duration(milliseconds: 3000));
      expect(last.end, const Duration(milliseconds: 5000));
    });

    test('中间句两侧都取相邻中点', () {
      final three = [_s(0, 1000, 2000), _s(1, 3000, 4000), _s(2, 6000, 7000)];
      final ranges = SentencePlaybackRanges.build(sentences: three);
      final middle = ranges.rangeOf(three[1]);

      expect(middle.start, const Duration(milliseconds: 2500)); // (2000+3000)/2
      expect(middle.end, const Duration(milliseconds: 5000)); // (4000+6000)/2
    });

    test('相邻句无间隔时范围即原 cue 边界', () {
      final adjacent = [_s(0, 1000, 2000), _s(1, 2000, 3000)];
      final ranges = SentencePlaybackRanges.build(sentences: adjacent);

      expect(
        ranges.rangeOf(adjacent[0]).end,
        const Duration(milliseconds: 2000),
      );
      expect(
        ranges.rangeOf(adjacent[1]).start,
        const Duration(milliseconds: 2000),
      );
    });

    test('字幕重叠时范围仍包含原 cue', () {
      final overlapping = [_s(0, 1000, 3000), _s(1, 2000, 4000)];
      final ranges = SentencePlaybackRanges.build(sentences: overlapping);

      for (final sentence in overlapping) {
        final range = ranges.rangeOf(sentence);
        expect(range.start <= sentence.startTime, isTrue);
        expect(range.end >= sentence.endTime, isTrue);
      }
    });

    test('首句之前与末句之后的内容不属于任何句子范围', () {
      final ranges = SentencePlaybackRanges.build(sentences: sentences);

      expect(
        ranges.contains(sentences[0], const Duration(milliseconds: 500)),
        isFalse,
      );
      expect(
        ranges.contains(sentences[1], const Duration(milliseconds: 5000)),
        isFalse,
      );
    });

    test('contains 在间隙中为真，在右边界处为假', () {
      final ranges = SentencePlaybackRanges.build(sentences: sentences);
      final first = sentences[0];

      // 原 cue 结束后、中点前的间隙
      expect(
        ranges.contains(first, const Duration(milliseconds: 2500)),
        isTrue,
      );
      expect(
        ranges.contains(first, const Duration(milliseconds: 3000)),
        isFalse,
      );
    });

    test('expand 返回范围替换后的句子，保留 index 与文本', () {
      final ranges = SentencePlaybackRanges.build(sentences: sentences);
      final expanded = ranges.expand(sentences[0]);

      expect(expanded.index, sentences[0].index);
      expect(expanded.text, sentences[0].text);
      expect(expanded.startTime, const Duration(milliseconds: 1000));
      expect(expanded.endTime, const Duration(milliseconds: 3000));
    });

    test('输入顺序不影响结果', () {
      final forward = SentencePlaybackRanges.build(sentences: sentences);
      final reversed = SentencePlaybackRanges.build(
        sentences: sentences.reversed.toList(),
      );

      for (final sentence in sentences) {
        expect(
          reversed.rangeOf(sentence).start,
          forward.rangeOf(sentence).start,
        );
        expect(reversed.rangeOf(sentence).end, forward.rangeOf(sentence).end);
      }
    });

    test('邻句只取调用方传入的列表（子集调用方需传完整字幕）', () {
      // 书签子集只含第 2 句；子集里没有前一句，左界退化为本句 start。
      final full = [_s(0, 1000, 2000), _s(1, 4000, 5000), _s(2, 8000, 9000)];
      final subsetRanges = SentencePlaybackRanges.build(sentences: [full[1]]);
      final fullRanges = SentencePlaybackRanges.build(sentences: full);

      expect(
        subsetRanges.rangeOf(full[1]).start,
        const Duration(milliseconds: 4000),
        reason: '子集中没有前一句，左界退化为本句 start',
      );
      expect(
        fullRanges.rangeOf(full[1]).start,
        const Duration(milliseconds: 3000),
      );
    });

    test('不在构建列表中的句子保持原范围', () {
      final ranges = SentencePlaybackRanges.build(sentences: sentences);
      final stranger = _s(99, 500, 900);

      expect(ranges.rangeOf(stranger).start, stranger.startTime);
      expect(ranges.rangeOf(stranger).end, stranger.endTime);
    });

    test('无重叠时相邻范围首尾相接，且每个范围包含原 cue', () {
      final many = [
        _s(0, 500, 1500),
        _s(1, 2000, 3500),
        _s(2, 4200, 5000),
        _s(3, 6000, 6800),
      ];
      final ranges = SentencePlaybackRanges.build(sentences: many);

      expect(ranges.rangeOf(many.first).start, many.first.startTime);
      expect(ranges.rangeOf(many.last).end, many.last.endTime);
      for (var i = 0; i < many.length - 1; i++) {
        expect(
          ranges.rangeOf(many[i]).end,
          ranges.rangeOf(many[i + 1]).start,
          reason: '第 $i 句与下一句应首尾相接',
        );
      }
      for (final sentence in many) {
        final range = ranges.rangeOf(sentence);
        expect(range.start <= sentence.startTime, isTrue);
        expect(range.end >= sentence.endTime, isTrue);
      }
    });
  });
}
