import 'dart:io';

import 'package:echo_loop/models/word_timestamp.dart';
import 'package:echo_loop/services/webvtt_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  /// 单条 [0s, 3s] 的 cue。
  WebVttCue cue(String payload) =>
      parseWebVttCues('WEBVTT\n\n00:00:00.000 --> 00:00:03.000\n$payload\n')
          .single;

  List<(String, int, int)>? spans(WebVttCue cue) => cue.words
      ?.map(
        (w) => (w.word, w.startTime.inMilliseconds, w.endTime.inMilliseconds),
      )
      .toList();

  group('cue 文本', () {
    test('去除时间、样式、语音标签并保留换行', () {
      final parsed = cue('<v Mary Ann><i>Hello</i>,\n<c.yellow>big  world</c>');
      expect(parsed.text, 'Hello,\nbig world');
      expect(parsed.hasTimeTags, isFalse);
    });

    test('解码实体，未知实体与非标签的小于号原样保留', () {
      expect(
        cue('Tom &amp; Jerry&#39;s&nbsp;&copy; 1 < 2 &lt;3').text,
        "Tom & Jerry's &copy; 1 < 2 <3",
      );
    });

    test('兼容 BOM 之外的 CRLF、cue 标识、设置、NOTE 与 STYLE', () {
      final cues = parseWebVttCues(
        'WEBVTT - title\nKind: captions\n\nSTYLE\n::cue { color: red }\n\n'
                'NOTE comment\n\nintro\n'
                '00:01.000 --> 00:02.000 align:start position:10%\nHi\n'
            .replaceAll('\n', '\r\n'),
      );
      expect(cues.single.text, 'Hi');
      expect(cues.single.startTime, const Duration(seconds: 1));
    });

    test('忽略只有标签的清屏 cue，按开始时间排序且同时刻保持原顺序', () {
      final cues = parseWebVttCues(
        'WEBVTT\n\n'
        '00:00:05.000 --> 00:00:06.000\nlast\n\n'
        '00:00:01.000 --> 00:00:02.000\nfirst\n\n'
        '00:00:01.000 --> 00:00:03.000\nsecond\n\n'
        '00:00:03.000 --> 00:00:04.000\n<00:00:03.000><c></c>\n',
      );
      expect(cues.map((c) => c.text), ['first', 'second', 'last']);
    });
  });

  group('词级时间', () {
    test('每个词前都有时间标签', () {
      final parsed = cue(
        '<00:00:00.000><c>Hello</c> <00:00:00.500><c>world</c>',
      );
      expect(parsed.text, 'Hello world');
      expect(spans(parsed), [('Hello', 0, 500), ('world', 500, 3000)]);
    });

    test('首词无标签时从 cue 开始，末尾标签标记最后一个词的结束', () {
      expect(spans(cue('Hello<00:00:01.000><c> there</c><00:00:02.000>')), [
        ('Hello', 0, 1000),
        ('there', 1000, 2000),
      ]);
    });

    test('标签之间没有空格时补空格，中文不补且不视为词级', () {
      expect(cue('Hello<00:01.000>world').text, 'Hello world');
      final chinese = cue('<00:00.000>你<00:01.000>好');
      expect(chinese.text, '你好');
    });

    test('缩写与贴附标点跨标签时合并为同一个词', () {
      expect(
        spans(cue("let<00:00.500>'s<00:01.000> go<00:02.000>, <00:02.500>Tom")),
        [("let's", 0, 1000), ('go,', 1000, 2500), ('Tom', 2500, 3000)],
      );
    });

    test('词的数量与文本按空白切分一致，独立标点不占用词的时间', () {
      final parsed = cue('- Well <00:01.000>- yes <00:02.000>♪');
      expect(parsed.text, '- Well - yes ♪');
      expect(spans(parsed), [
        ('-', 0, 0),
        ('Well', 0, 1000),
        ('-', 1000, 1000),
        ('yes', 1000, 2000),
        ('♪', 2000, 3000),
      ]);
    });

    test('标签之间有多个词、标签递减或超出 cue 范围时不精确到词', () {
      expect(cue('Hello there <00:01.000>friend').words, isNull);
      expect(cue('<00:02.000>a <00:01.000>b').words, isNull);
      expect(cue('a <00:04.000>b').words, isNull);
      final late = parseWebVttCues(
        'WEBVTT\n\n00:05.000 --> 00:06.000\n<00:04.000>a <00:05.500>b\n',
      ).single;
      expect(late.words, isNull);
      expect(late.text, 'a b');
    });
  });

  group('extractWebVttWordTimestamps', () {
    String file(List<String> payloads) => [
      'WEBVTT',
      for (final (i, payload) in payloads.indexed)
        '00:00:0$i.000 --> 00:00:0${i + 1}.000\n$payload',
    ].join('\n\n');

    test('没有时间标签的字幕不支持词级，即使每条都只有一个词', () {
      expect(
        extractWebVttWordTimestamps(parseWebVttCues(file(['Hello', 'World']))),
        isNull,
      );
    });

    test('单词 cue 与纯符号 cue 可以没有标签', () {
      final words = extractWebVttWordTimestamps(
        parseWebVttCues(file(['♪', 'Yes', 'I <00:00:02.500>see'])),
      );
      expect(words!.map((w) => w.word), ['♪', 'Yes', 'I', 'see']);
      expect(words[1].endTime, const Duration(seconds: 2));
    });

    test('任一多词 cue 缺少标签时整份按句子字幕处理', () {
      expect(
        extractWebVttWordTimestamps(
          parseWebVttCues(file(['I <00:00:00.500>see', 'not timed here'])),
        ),
        isNull,
      );
    });
  });

  test('真实转录的词级时间写成 VTT 后可以原样读回', () {
    String time(Duration d) =>
        '${d.inHours.toString().padLeft(2, '0')}:'
        '${(d.inMinutes % 60).toString().padLeft(2, '0')}:'
        '${(d.inSeconds % 60).toString().padLeft(2, '0')}.'
        '${(d.inMilliseconds % 1000).toString().padLeft(3, '0')}';
    final json = Directory('assets/demo')
        .listSync()
        .whereType<File>()
        .firstWhere((file) => file.path.endsWith('.words.json'));
    final words = decodeWordTimestamps(json.readAsStringSync())!;
    final buffer = StringBuffer('WEBVTT\n');
    for (var i = 0; i < words.length; i += 8) {
      final group = words.sublist(i, (i + 8).clamp(0, words.length));
      buffer.write(
        '\n${time(group.first.startTime)} --> ${time(group.last.endTime)}\n'
        '${group.map((w) => '<${time(w.startTime)}>${w.word}').join(' ')}\n',
      );
    }

    final parsed = extractWebVttWordTimestamps(
      parseWebVttCues(buffer.toString()),
    )!;
    expect(
      parsed.map((w) => (w.word, w.startTime)),
      words.map((w) => (w.word, w.startTime)),
    );
  });

  test('超长单行与大量标签在线性时间内完成', () {
    final watch = Stopwatch()..start();
    cue('<' * 200000);
    cue('a<00:01.000>' * 20000);
    expect(watch.elapsed, lessThan(const Duration(seconds: 5)));
  });
}
