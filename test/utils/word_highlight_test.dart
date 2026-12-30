import 'dart:math';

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

    test('零时长词自身不高亮，同句其他词照常高亮', () {
      // 来自真机数据：to 的起止时间相同，且与前后词之间没有空隙。
      int? resolve(int milliseconds) => resolveActiveWordIndex(
        text: 'going to find,',
        timestamps: [
          _word('going', 10880, 11040),
          _word('to', 11040, 11040),
          _word('find,', 11040, 11700),
        ],
        sentenceStart: const Duration(milliseconds: 7600),
        sentenceEnd: const Duration(milliseconds: 13120),
        position: Duration(milliseconds: milliseconds),
      );

      expect(resolve(10880), 0);
      expect(resolve(11040), 2);
    });

    test('缺失或多余的词只影响自身，后续词序号不错位', () {
      int? resolve(String text, int milliseconds) => resolveActiveWordIndex(
        text: text,
        timestamps: timestamps,
        sentenceStart: Duration.zero,
        sentenceEnd: const Duration(seconds: 1),
        position: Duration(milliseconds: milliseconds),
      );

      expect(resolve('hello brave world', 150), 0);
      expect(resolve('hello brave world', 450), 2);
      expect(resolve('world', 150), isNull);
      expect(resolve('world', 450), 0);
    });

    test('重复词缺少一个时间戳且无法判断归属时不猜测', () {
      int? resolve(int milliseconds) => resolveActiveWordIndex(
        text: 'very very good',
        timestamps: [_word('very', 0, 100), _word('good', 200, 300)],
        sentenceStart: Duration.zero,
        sentenceEnd: const Duration(seconds: 1),
        position: Duration(milliseconds: milliseconds),
      );

      expect(resolve(50), isNull);
      expect(resolve(250), 2);
    });

    test('个别词时间倒序时只停用相关的词', () {
      int? resolve(int milliseconds) => resolveActiveWordIndex(
        text: 'one two three four',
        timestamps: [
          _word('one', 100, 200),
          _word('two', 800, 900),
          _word('three', 300, 400),
          _word('four', 400, 500),
        ],
        sentenceStart: Duration.zero,
        sentenceEnd: const Duration(seconds: 1),
        position: Duration(milliseconds: milliseconds),
      );

      expect(resolve(150), 0);
      expect(resolve(850), isNull);
      expect(resolve(350), isNull);
      expect(resolve(450), 3);
    });

    test('结束时间过长的词不遮盖后续词', () {
      expect(
        resolveActiveWordIndex(
          text: 'hello world',
          timestamps: [_word('hello', 100, 900), _word('world', 400, 600)],
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(seconds: 1),
          position: const Duration(milliseconds: 450),
        ),
        1,
      );
    });

    // 以下场景旧实现能正常高亮（无效时间戳被直接过滤），不允许回退。
    int? resolveNoisy(String text, List<WordTimestamp> words, int ms) =>
        resolveActiveWordIndex(
          text: text,
          timestamps: words,
          sentenceStart: Duration.zero,
          sentenceEnd: const Duration(seconds: 1),
          position: Duration(milliseconds: ms),
        );

    test('多余的零时长重复词不让真实词变得有歧义', () {
      final head = [_word('i', 0, 0), _word('i', 0, 100)];
      final tail = [_word('go', 0, 100), _word('go', 100, 100)];

      expect(resolveNoisy('i', head, 50), 0);
      expect(resolveNoisy('go', tail, 50), 0);
    });

    test('缩写中间夹杂零时长词时缩写仍然高亮', () {
      final words = [
        _word('let', 0, 100),
        _word('uh', 100, 100),
        _word("'", 100, 200),
        _word('s', 200, 300),
      ];

      expect(resolveNoisy("let's", words, 50), 0);
      expect(resolveNoisy("let's", words, 250), 0);
    });

    test('零时长词的开始时间异常不影响相邻词', () {
      final words = [
        _word('one', 100, 200),
        _word('two', 50, 50),
        _word('three', 300, 400),
      ];

      expect(resolveNoisy('one two three', words, 150), 0);
      expect(resolveNoisy('one two three', words, 350), 2);
    });

    test('句首的纯标点时间戳归入第一个词', () {
      final words = [_word('"', 0, 100), _word('hello', 100, 200)];

      expect(resolveNoisy('"hello', words, 50), 0);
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

  test('漏词、多词、错词、乱序时高亮不倒退且文字与时间戳一致', () {
    const vocabulary = ['a', 'the', 'we', 'go', 'to'];
    for (var seed = 0; seed < 500; seed++) {
      final random = Random(seed);
      String pick() => vocabulary[random.nextInt(vocabulary.length)];
      final textWords = [for (var i = 0; i < 8; i++) pick()];
      final spoken = [...textWords]
        ..removeAt(random.nextInt(textWords.length))
        ..insert(random.nextInt(textWords.length), pick())
        ..[random.nextInt(textWords.length)] = pick();
      final a = random.nextInt(spoken.length);
      final b = random.nextInt(spoken.length);
      final swapped = spoken[a];
      spoken[a] = spoken[b];
      spoken[b] = swapped;
      final words = [
        for (var i = 0; i < spoken.length; i++)
          _word(spoken[i], i * 100, (i + 1) * 100),
      ];

      var previous = 0;
      for (var i = 0; i < words.length; i++) {
        final index = resolveActiveWordIndex(
          text: textWords.join(' '),
          timestamps: words,
          sentenceStart: Duration.zero,
          sentenceEnd: Duration(milliseconds: words.length * 100),
          position: Duration(milliseconds: i * 100 + 50),
        );
        if (index == null) continue;
        expect(textWords[index], spoken[i], reason: 'seed=$seed');
        expect(index, greaterThanOrEqualTo(previous), reason: 'seed=$seed');
        previous = index;
      }
    }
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
  });
}
