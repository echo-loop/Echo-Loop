import 'dart:io';
import 'dart:typed_data';

import 'package:echo_loop/services/wav_recording_file.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _pcm(Iterable<int> samples) =>
    Int16List.fromList(samples.toList()).buffer.asUint8List();

Int16List _samples(File file) {
  final bytes = file.readAsBytesSync();
  return Int16List.sublistView(Uint8List.fromList(bytes.sublist(44)));
}

int _uint32(File file, int offset) =>
    ByteData.sublistView(file.readAsBytesSync())
        .getUint32(offset, Endian.little);

void main() {
  late Directory folder;

  setUp(() => folder = Directory.systemTemp.createTempSync('wav_test_'));
  tearDown(() => folder.deleteSync(recursive: true));

  Future<File> record(Iterable<int> samples, {int sampleRate = 16000}) async {
    final writer = await WavRecordingWriter.create(
      File('${folder.path}/nested/recording.wav'),
      sampleRate: sampleRate,
    );
    writer.add(_pcm(samples));
    await writer.close();
    return writer.file;
  }

  test('写入文件的音频放大并钳位，传入的实时 PCM 不变', () async {
    final live = _pcm([100, -100, 20000, -20000]);
    final writer = await WavRecordingWriter.create(
      File('${folder.path}/gain.wav'),
      sampleRate: 16000,
    );
    writer.add(live);
    await writer.close();

    expect(_samples(writer.file), [220, -220, 32767, -32768]);
    expect(live, _pcm([100, -100, 20000, -20000]));
    expect(writer.peak, 20000);
  });

  test('关闭后文件头的长度与采样率有效', () async {
    final file = await record(List.filled(4800, 1), sampleRate: 48000);

    expect(_uint32(file, 4), file.lengthSync() - 8);
    expect(_uint32(file, 24), 48000);
    expect(_uint32(file, 40), 9600);
  });

  test('12416 毫秒的小声录音按 VAD 范围保留 10100 毫秒', () async {
    final file = await record(List.generate(12416 * 16, (i) => i % 80));
    final before = _samples(file);

    await trimWavRecording(file, (startMs: 700, endMs: 10800, inputMs: 12416));

    expect(_samples(file), before.sublist(700 * 16, 10800 * 16));
    expect(_uint32(file, 4), file.lengthSync() - 8);
    expect(_uint32(file, 40), 10100 * 32);
  });

  test('按文件自身的 48 kHz 采样率换算裁剪位置', () async {
    final file = await record(
      List.generate(96000, (i) => i == 48000 ? 1000 : 1),
      sampleRate: 48000,
    );

    await trimWavRecording(file, (startMs: 300, endMs: 1700, inputMs: 2000));

    final samples = _samples(file);
    expect(samples, hasLength(67200));
    expect(samples[33600], 2200);
  });

  test('范围颠倒、越界或与文件时长不符时保留原始字节', () async {
    final file = await record(List.filled(32000, 5));
    final before = file.readAsBytesSync();

    for (final range in [
      (startMs: 500, endMs: 100, inputMs: 2000),
      (startMs: 0, endMs: 428, inputMs: 500),
      (startMs: 0, endMs: 2100, inputMs: 2000),
    ]) {
      expect(await trimWavRecording(file, range), startsWith('保留原录音'));
    }
    expect(file.readAsBytesSync(), before);
  });
}
