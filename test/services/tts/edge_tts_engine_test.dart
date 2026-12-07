/// EdgeTtsEngine 在线回退的单元测试。
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:echo_loop/services/tts/edge_tts_engine.dart';
import 'package:echo_loop/services/tts/tts_engine.dart';
import 'package:flutter_edge_tts/flutter_edge_tts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory tempDir;
  const config = TtsSpeechConfig(
    languageTag: 'en-US',
    voiceName: defaultEdgeVoice,
  );

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('edge_tts_engine_test');
  });

  tearDown(() {
    tempDir.deleteSync(recursive: true);
  });

  EdgeSynthesize scripted(
    List<Object> outcomes,
    List<({String text, String voice, String languageTag})> calls,
  ) {
    var index = 0;
    return ({
      required String text,
      required String voice,
      required String languageTag,
    }) async {
      calls.add((text: text, voice: voice, languageTag: languageTag));
      final outcome = outcomes[index++];
      if (outcome is Exception) throw outcome;
      return outcome as Uint8List;
    };
  }

  Future<TtsSynthesisResult?> synthesize(EdgeTtsEngine engine) =>
      engine.synthesize(
        'hello',
        outputDir: tempDir.path,
        baseName: 'key',
        config: config,
      );

  test('成功 → 写入 mp3 文件，使用固定的默认在线音色', () async {
    final calls = <({String text, String voice, String languageTag})>[];
    final engine = EdgeTtsEngine(
      synthesizer: scripted([
        Uint8List.fromList([1, 2, 3]),
      ], calls),
    );

    final result = await synthesize(engine);

    expect(result, isNotNull);
    expect(result!.format, 'mp3');
    expect(result.filePath, p.join(tempDir.path, 'key.mp3'));
    expect(File(result.filePath).readAsBytesSync(), [1, 2, 3]);
    expect(calls.single.voice, defaultEdgeVoice);
    expect(calls.single.languageTag, 'en-US');
  });

  test('合成偶发失败后重试并成功', () async {
    final calls = <({String text, String voice, String languageTag})>[];
    final engine = EdgeTtsEngine(
      synthesizer: scripted([
        const EdgeTtsException('empty_audio', 'empty'),
        Uint8List.fromList([9]),
      ], calls),
    );

    final result = await synthesize(engine);

    expect(result, isNotNull);
    expect(calls, hasLength(2));
  });

  test('网络不可达时直接失败，不重复请求', () async {
    final calls = <({String text, String voice, String languageTag})>[];
    final engine = EdgeTtsEngine(
      synthesizer: scripted([
        const EdgeTtsException(
          'connection_failed',
          'failed',
          cause: SocketException('Failed host lookup'),
        ),
      ], calls),
    );

    expect(await synthesize(engine), isNull);
    expect(calls, hasLength(1));
  });
}
