import 'package:flutter_test/flutter_test.dart';
import 'package:echo_loop/models/word_timestamp.dart';
import 'package:echo_loop/utils/word_highlight.dart';

WordTimestamp _word(String word, int startMs, int endMs) {
  return WordTimestamp(
    word: word,
    startTime: Duration(milliseconds: startMs),
    endTime: Duration(milliseconds: endMs),
  );
}

void main() {
  final timestamps = [
    WordTimestamp(
      word: 'hello',
      startTime: const Duration(milliseconds: 100),
      endTime: const Duration(milliseconds: 300),
    ),
    WordTimestamp(
      word: 'world',
      startTime: const Duration(milliseconds: 400),
      endTime: const Duration(milliseconds: 600),
    ),
  ];

  group('resolveActiveWordIndex', () {
    test('按播放位置返回句内词序号并忽略标点', () {
      expect(
        resolveActiveWordIndex(
          text: 'Hello, world!',
          timestamps: timestamps,
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(seconds: 1),
          position: const Duration(milliseconds: 250),
        ),
        0,
      );
      expect(
        resolveActiveWordIndex(
          text: 'Hello, world!',
          timestamps: timestamps,
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(seconds: 1),
          position: const Duration(milliseconds: 450),
        ),
        1,
      );
    });

    test('词时间范围含起点、不含终点，词间空隙不高亮', () {
      int? resolve(int milliseconds) => resolveActiveWordIndex(
        text: 'hello world',
        timestamps: timestamps,
        sentenceStart: Duration.zero,
        sentenceEnd: const Duration(seconds: 1),
        position: Duration(milliseconds: milliseconds),
      );

      expect(resolve(100), 0);
      expect(resolve(300), isNull);
      expect(resolve(400), 1);
      expect(resolve(600), isNull);
    });

    test('时间戳词语与句子不完全匹配时整句回退为普通文本', () {
      expect(
        resolveActiveWordIndex(
          text: 'hello brave world',
          timestamps: timestamps,
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(seconds: 1),
          position: const Duration(milliseconds: 450),
        ),
        isNull,
      );
    });

    test('只采用中点属于当前句子的时间戳', () {
      final adjoiningSentences = [
        WordTimestamp(
          word: 'old',
          startTime: Duration.zero,
          endTime: const Duration(milliseconds: 100),
        ),
        timestamps.first,
        timestamps.last,
      ];

      expect(
        resolveActiveWordIndex(
          text: 'hello world',
          timestamps: adjoiningSentences,
          sentenceStart: const Duration(milliseconds: 100),
          sentenceEnd: const Duration(milliseconds: 700),
          position: const Duration(milliseconds: 450),
        ),
        1,
      );
    });

    test('无效句子区间和无效时间戳不触发高亮', () {
      final invalidTimestamp = WordTimestamp(
        word: 'hello',
        startTime: const Duration(milliseconds: 200),
        endTime: const Duration(milliseconds: 100),
      );

      expect(
        resolveActiveWordIndex(
          text: 'hello',
          timestamps: [invalidTimestamp],
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(seconds: 1),
          position: const Duration(milliseconds: 250),
        ),
        isNull,
      );
      expect(
        resolveActiveWordIndex(
          text: 'hello',
          timestamps: timestamps,
          sentenceStart: const Duration(seconds: 1),
          sentenceEnd: const Duration(seconds: 1),
          position: const Duration(milliseconds: 250),
        ),
        isNull,
      );
    });
  });

  group('缩写被拆成多个时间戳词', () {
    // 强制对齐会把 let's 拆成 let / ' / s 三段，而字幕仍按空白切成一个词。
    final contractionTimestamps = [
      _word('all', 5830, 6450),
      _word('right,', 6450, 6810),
      _word('let', 6810, 6890),
      _word("'", 6890, 6950),
      _word('s', 6950, 7010),
      _word('get', 7010, 7250),
      _word('started.', 7250, 8410),
    ];

    int? resolveContraction(int milliseconds) => resolveActiveWordIndex(
      text: "all right, let's get started.",
      timestamps: contractionTimestamps,
      sentenceStart: const Duration(milliseconds: 5830),
      sentenceEnd: const Duration(milliseconds: 8410),
      position: Duration(milliseconds: milliseconds),
    );

    test('拆分出的多段时间戳都对应同一个字幕词', () {
      expect(resolveContraction(6000), 0);
      expect(resolveContraction(6500), 1);
      expect(resolveContraction(6850), 2);
      expect(resolveContraction(6920), 2);
      expect(resolveContraction(6980), 2);
      expect(resolveContraction(7100), 3);
      expect(resolveContraction(8000), 4);
    });

    test('拆分后词序仍不一致时整句不高亮', () {
      expect(
        resolveActiveWordIndex(
          text: "let's get started.",
          timestamps: [
            _word('let', 0, 100),
            _word("'", 100, 150),
            _word('s', 150, 200),
            _word('started.', 200, 400),
          ],
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(milliseconds: 400),
          position: const Duration(milliseconds: 250),
        ),
        isNull,
      );
    });

    test('句中 don\'t 的拆分片段不影响后续词高亮', () {
      final timestamps = [
        _word('who', 25250, 25410),
        _word('don', 25410, 25490),
        _word("'", 25490, 25610),
        _word('t', 25610, 25730),
        _word('belong', 25730, 26050),
        _word('here.', 26050, 26870),
      ];

      int? resolveDon(int milliseconds) => resolveActiveWordIndex(
        text: "who don't belong here.",
        timestamps: timestamps,
        sentenceStart: const Duration(milliseconds: 25250),
        sentenceEnd: const Duration(milliseconds: 26870),
        position: Duration(milliseconds: milliseconds),
      );

      expect(resolveDon(25300), 0);
      expect(resolveDon(25550), 1);
      expect(resolveDon(25800), 2);
      expect(resolveDon(26500), 3);
    });
  });

  group('拆分与标点归属的边界情况', () {
    test('词后紧跟的纯标点时间戳归入前一词', () {
      final timestamps = [
        _word('hello', 0, 100),
        _word('—', 100, 150),
        _word('world.', 150, 300),
        _word('!', 300, 350),
      ];

      int? resolve(int milliseconds) => resolveActiveWordIndex(
        text: 'hello — world!',
        timestamps: timestamps,
        sentenceStart: Duration.zero,
        sentenceEnd: const Duration(milliseconds: 350),
        position: Duration(milliseconds: milliseconds),
      );

      expect(resolve(120), 0);
      expect(resolve(200), 1);
      expect(resolve(330), 1);
    });

    test('所有格、弯撇号和连字符拆分后仍按字幕词对齐', () {
      final possessive = [
        _word('Dogs', 0, 100),
        _word("'", 100, 150),
        _word('toys', 150, 300),
      ];
      final hyphenated = [
        _word('well', 0, 100),
        _word('-', 100, 150),
        _word('known', 150, 300),
      ];

      expect(
        resolveActiveWordIndex(
          text: 'Dogs’ toys',
          timestamps: possessive,
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(milliseconds: 300),
          position: const Duration(milliseconds: 120),
        ),
        0,
      );
      expect(
        resolveActiveWordIndex(
          text: 'Dogs’ toys',
          timestamps: possessive,
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(milliseconds: 300),
          position: const Duration(milliseconds: 200),
        ),
        1,
      );
      expect(
        resolveActiveWordIndex(
          text: 'well-known',
          timestamps: hyphenated,
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(milliseconds: 300),
          position: const Duration(milliseconds: 200),
        ),
        0,
      );
    });

    test('时间戳未按时间升序排列时整句不高亮', () {
      expect(
        resolveActiveWordIndex(
          text: 'hello world',
          timestamps: [_word('hello', 300, 600), _word('world', 100, 300)],
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(milliseconds: 600),
          position: const Duration(milliseconds: 150),
        ),
        isNull,
      );
    });

    test('句末词与字幕不一致时整句不高亮，不因前面的词命中而部分高亮', () {
      expect(
        resolveActiveWordIndex(
          text: 'hello world brave',
          timestamps: [
            _word('hello', 100, 300),
            _word('world', 300, 600),
            _word('bye', 600, 900),
          ],
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(seconds: 1),
          position: const Duration(milliseconds: 150),
        ),
        isNull,
      );
    });
  });
}
