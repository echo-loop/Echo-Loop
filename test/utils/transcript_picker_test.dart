import 'dart:convert';

import 'package:echo_loop/services/subtitle_parser.dart';
import 'package:echo_loop/utils/transcript_picker.dart';
import 'package:echo_loop/database/providers.dart';
import 'package:echo_loop/models/audio_item.dart';
import 'package:echo_loop/models/word_timestamp.dart';
import 'package:echo_loop/providers/audio_library_provider.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/mock_providers.dart';

final _importProvider = Provider(
  (ref) =>
      (AudioItem item, String text, String ext) =>
          importLocalSubtitleWithRef(ref, item, text: text, ext: ext),
);

void main() {
  const charsetChannel = MethodChannel('charset_converter');

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(charsetChannel, (call) async {
          if (call.method != 'decode') return null;
          final args = call.arguments as Map<Object?, Object?>;
          final charset = (args['charset'] as String).toLowerCase();
          final rawData = args['data'] as Uint8List;
          final data = rawData.isNotEmpty && rawData.last == 0
              ? Uint8List.sublistView(rawData, 0, rawData.length - 1)
              : rawData;
          final text = _fixtureDecodedText(charset, data);
          if (text == null) {
            throw PlatformException(
              code: 'decode_failed',
              message: 'No mock decoder for $charset',
            );
          }
          return text;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(charsetChannel, null);
  });

  group('decodeTranscriptBytes', () {
    test('保留 UTF-8 字幕内容', () async {
      final content = [
        '1',
        '00:00:00,000 --> 00:00:01,000',
        'Hello, 世界',
        '',
      ].join('\n');

      final result = await decodeTranscriptBytes(utf8.encode(content));

      expect(result.text, content);
      expect(result.charset, 'utf-8');
    });

    test('UTF-8 BOM 字幕去除 BOM', () async {
      final content = '1\n00:00:00,000 --> 00:00:01,000\nHello\n';

      final result = await decodeTranscriptBytes([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode(content),
      ]);

      expect(result.text, content);
      expect(result.charset, 'utf-8-bom');
    });

    test('UTF-16 LE BOM 字幕正常解码', () async {
      const content = '1\n00:00:00,000 --> 00:00:01,000\n你好\n';

      final result = await decodeTranscriptBytes(_utf16LeBom(content));

      expect(result.text, content);
      expect(result.charset, 'utf-16le-bom');
    });

    test('UTF-8 失败时按 Windows-1252 解码 smart quotes', () async {
      final bytes = <int>[
        ...ascii.encode('1\n00:00:00,000 --> 00:00:01,000\nIt'),
        0x92,
        ...ascii.encode('s a test '),
        0x96,
        ...ascii.encode(' really.\n'),
      ];

      final result = await decodeTranscriptBytes(bytes);

      expect(
        result.text,
        '1\n00:00:00,000 --> 00:00:01,000\nIt’s a test – really.\n',
      );
      expect(result.charset, 'windows-1252');
    });

    test('GB18030 中文字幕优先于 Windows-1252 乱码', () async {
      final result = await decodeTranscriptBytes(_gb18030ChineseSrt);

      expect(result.text, '1\n00:00:00,000 --> 00:00:01,000\n你好，世界\n');
      expect(result.charset, 'gb18030');
    });

    test('Big5 繁体中文字幕正常解码', () async {
      final result = await decodeTranscriptBytes(_big5TraditionalSrt);

      expect(result.text, '1\n00:00:00,000 --> 00:00:01,000\n繁體字幕\n');
      expect(result.charset, 'big5');
    });

    test('Shift-JIS 日文字幕正常解码', () async {
      final result = await decodeTranscriptBytes(_shiftJisJapaneseSrt);

      expect(result.text, '1\n00:00:00,000 --> 00:00:01,000\nこんにちは\n');
      expect(result.charset, 'shift_jis');
    });

    test('EUC-KR 韩文字幕正常解码', () async {
      final result = await decodeTranscriptBytes(_eucKrKoreanSrt);

      expect(result.text, '1\n00:00:00,000 --> 00:00:01,000\n안녕\n');
      expect(result.charset, 'euc-kr');
    });
  });

  group('importLocalSubtitle 入库', () {
    late TestAudioItemDao dao;
    late ProviderContainer container;
    late AudioItem item;

    setUp(() {
      item = createTestAudioItem();
      dao = TestAudioItemDao();
      // 模拟替换旧字幕：旧词级时间戳不能残留。
      dao.wordTimestampsStore[item.id] = encodeWordTimestamps(const [
        WordTimestamp(
          word: 'old',
          startTime: Duration.zero,
          endTime: Duration(seconds: 1),
        ),
      ]);
      container = ProviderContainer(
        overrides: dedupeOverrides([
          audioItemDaoProvider.overrideWithValue(dao),
          audioLibraryProvider.overrideWith(
            () => TestAudioLibrary(AudioLibraryState(audioItems: [item])),
          ),
        ]),
      );
      addTearDown(container.dispose);
    });

    for (final (ext, text) in [
      ('srt', '1\n00:00:01,000 --> 00:00:02,000\nHello world\n'),
      ('lrc', '[00:01.00]Hello world'),
      ('vtt', 'WEBVTT\n\n00:00:01.000 --> 00:00:02.000\nHello world\n'),
    ]) {
      test('句子级 $ext 只存句子，并清空旧词级时间戳', () async {
        await container.read(_importProvider)(item, text, ext);

        expect(dao.transcriptSrtStore[item.id], contains('Hello world'));
        expect(dao.wordTimestampsStore[item.id], isNull);
        final saved = container.read(audioLibraryProvider).audioItems.single;
        expect(saved.transcriptSource, TranscriptSource.local);
        expect((saved.sentenceCount, saved.wordCount), (1, 2));
      });
    }

    test('词级 VTT 存入文件自带的词级时间戳', () async {
      await container.read(_importProvider)(
        item,
        'WEBVTT\n\n00:00:01.000 --> 00:00:02.000\n'
            'Hello <00:00:01.300>world\n',
        'vtt',
      );

      final words = decodeWordTimestamps(dao.wordTimestampsStore[item.id]!)!;
      expect(words.map((w) => (w.word, w.startTime.inMilliseconds)), [
        ('Hello', 1000),
        ('world', 1300),
      ]);
      expect(dao.transcriptSrtStore[item.id], contains('\nHello world\n'));
    });
  });

  group('normalizeSubtitle', () {
    test('SRT 原样规范化并可往返解析', () async {
      const srt = '1\n00:00:01,000 --> 00:00:02,000\nHello\n';
      final (srt: normalized, :words) = await normalizeSubtitle(srt, ext: 'srt');
      expect(words, isNull);

      final sentences = await SubtitleParser.parseSubtitleStrictString(
        normalized,
      );
      expect(sentences.length, 1);
      expect(sentences.first.text, 'Hello');
    });

    test('VTT 转成合法 SRT', () async {
      const vtt =
          'WEBVTT\n\n'
          '00:00:01.000 --> 00:00:02.000\nHello\n\n'
          '00:00:02.000 --> 00:00:03.000\nWorld\n';
      final (:srt, :words) = await normalizeSubtitle(vtt, ext: 'vtt');
      expect(words, isNull);

      // 产物是标准 SRT（逗号毫秒分隔），且能被 SRT 解析器读回。
      expect(srt.contains('00:00:01,000 --> 00:00:02,000'), isTrue);
      final sentences = await SubtitleParser.parseSubtitleStrictString(srt);
      expect(sentences.map((s) => s.text).toList(), ['Hello', 'World']);
    });

    test('词级 VTT 同时得到句子与词级时间戳，词与落库句子的文本逐词对应', () async {
      const vtt =
          'WEBVTT\n\n'
          '00:00:01.000 --> 00:00:02.000\n'
          '<00:00:01.000><c>Hello,</c> <00:00:01.400><c>world</c>\n';
      final (:srt, :words) = await normalizeSubtitle(vtt, ext: 'VTT');

      final sentences = await SubtitleParser.parseSubtitleStrictString(srt);
      expect(sentences.single.text, 'Hello, world');
      expect(words!.map((w) => w.word), sentences.single.text.split(' '));
      expect(words.last.startTime, const Duration(milliseconds: 1400));
    });

    test('没有字幕条目的 VTT 抛 empty', () {
      expect(
        () => normalizeSubtitle('WEBVTT\n', ext: 'vtt'),
        throwsA(
          isA<SubtitleParseException>().having(
            (e) => e.kind,
            'kind',
            SubtitleParseErrorKind.empty,
          ),
        ),
      );
    });

    test('LRC 转成合法 SRT，末句取音频时长', () async {
      const lrc = '[00:01.00]Hello\n[00:03.00]World';
      final (:srt, :words) = await normalizeSubtitle(
        lrc,
        ext: 'lrc',
        audioDuration: const Duration(seconds: 10),
      );
      expect(words, isNull);

      final sentences = await SubtitleParser.parseSubtitleStrictString(srt);
      expect(sentences.map((s) => s.text).toList(), ['Hello', 'World']);
      expect(sentences[0].startTime, const Duration(seconds: 1));
      expect(sentences[1].endTime, const Duration(seconds: 10));
    });

    test('非法内容抛 SubtitleParseException', () async {
      expect(
        () => normalizeSubtitle('not a subtitle', ext: 'lrc'),
        throwsA(isA<SubtitleParseException>()),
      );
    });

    test('空扩展名按 SRT 处理（兼容注入型 picker 默认 ext）', () async {
      const srt = '1\n00:00:01,000 --> 00:00:02,000\nHi\n';
      final (srt: normalized, :words) = await normalizeSubtitle(srt, ext: '');
      expect(words, isNull);
      final sentences = await SubtitleParser.parseSubtitleStrictString(
        normalized,
      );
      expect(sentences.single.text, 'Hi');
    });

    test('大写扩展名不区分大小写', () async {
      const srt = '1\n00:00:01,000 --> 00:00:02,000\nHi\n';
      final (srt: normalized, :words) = await normalizeSubtitle(srt, ext: 'SRT');
      expect(words, isNull);
      expect(normalized.contains('00:00:01,000 --> 00:00:02,000'), isTrue);
    });
  });
}

String? _fixtureDecodedText(String charset, Uint8List data) {
  if (charset == 'windows-1252' || charset == 'iso-8859-1') {
    return _decodeWindows1252ForTest(data);
  }
  if (charset == 'gb18030' && _sameBytes(data, _gb18030ChineseSrt)) {
    return '1\n00:00:00,000 --> 00:00:01,000\n你好，世界\n';
  }
  if (charset == 'big5' && _sameBytes(data, _big5TraditionalSrt)) {
    return '1\n00:00:00,000 --> 00:00:01,000\n繁體字幕\n';
  }
  if (charset == 'shift_jis' && _sameBytes(data, _shiftJisJapaneseSrt)) {
    return '1\n00:00:00,000 --> 00:00:01,000\nこんにちは\n';
  }
  if (charset == 'euc-kr' && _sameBytes(data, _eucKrKoreanSrt)) {
    return '1\n00:00:00,000 --> 00:00:01,000\n안녕\n';
  }
  return null;
}

bool _sameBytes(Uint8List actual, List<int> expected) {
  if (actual.length != expected.length) return false;
  for (var i = 0; i < actual.length; i++) {
    if (actual[i] != expected[i]) return false;
  }
  return true;
}

String _decodeWindows1252ForTest(List<int> bytes) {
  const overrides = <int, int>{
    0x80: 0x20AC,
    0x82: 0x201A,
    0x83: 0x0192,
    0x84: 0x201E,
    0x85: 0x2026,
    0x86: 0x2020,
    0x87: 0x2021,
    0x88: 0x02C6,
    0x89: 0x2030,
    0x8A: 0x0160,
    0x8B: 0x2039,
    0x8C: 0x0152,
    0x8E: 0x017D,
    0x91: 0x2018,
    0x92: 0x2019,
    0x93: 0x201C,
    0x94: 0x201D,
    0x95: 0x2022,
    0x96: 0x2013,
    0x97: 0x2014,
    0x98: 0x02DC,
    0x99: 0x2122,
    0x9A: 0x0161,
    0x9B: 0x203A,
    0x9C: 0x0153,
    0x9E: 0x017E,
    0x9F: 0x0178,
  };
  return String.fromCharCodes(bytes.map((byte) => overrides[byte] ?? byte));
}

List<int> _utf16LeBom(String text) {
  final bytes = <int>[0xFF, 0xFE];
  for (final unit in text.codeUnits) {
    bytes.add(unit & 0xFF);
    bytes.add(unit >> 8);
  }
  return bytes;
}

const _gb18030ChineseSrt = <int>[
  0x31,
  0x0A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x20,
  0x2D,
  0x2D,
  0x3E,
  0x20,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x31,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x0A,
  0xC4,
  0xE3,
  0xBA,
  0xC3,
  0xA3,
  0xAC,
  0xCA,
  0xC0,
  0xBD,
  0xE7,
  0x0A,
];

const _big5TraditionalSrt = <int>[
  0x31,
  0x0A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x20,
  0x2D,
  0x2D,
  0x3E,
  0x20,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x31,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x0A,
  0xC1,
  0x63,
  0xC5,
  0xE9,
  0xA6,
  0x72,
  0xB9,
  0xF5,
  0x0A,
];

const _shiftJisJapaneseSrt = <int>[
  0x31,
  0x0A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x20,
  0x2D,
  0x2D,
  0x3E,
  0x20,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x31,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x0A,
  0x82,
  0xB1,
  0x82,
  0xF1,
  0x82,
  0xC9,
  0x82,
  0xBF,
  0x82,
  0xCD,
  0x0A,
];

const _eucKrKoreanSrt = <int>[
  0x31,
  0x0A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x20,
  0x2D,
  0x2D,
  0x3E,
  0x20,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x30,
  0x3A,
  0x30,
  0x31,
  0x2C,
  0x30,
  0x30,
  0x30,
  0x0A,
  0xBE,
  0xC8,
  0xB3,
  0xE7,
  0x0A,
];
