/// 录音 WAV 文件的写入与裁剪。
///
/// 只处理本应用生成的单声道 PCM16 文件，文件头固定为 44 字节。
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import '../models/speech_practice_models.dart';

const _headerBytes = 44;
const _sampleRateOffset = 24;

/// 回放增益：麦克风原始音量偏低，只放大写入文件的副本。
const _playbackGain = 2.2;

/// 边录边写的 WAV 文件；[close] 时回填文件头中的长度。
class WavRecordingWriter {
  WavRecordingWriter._(this.file, this.sampleRate, this._sink);

  final File file;
  final int sampleRate;
  final IOSink _sink;
  int _dataBytes = 0;
  int _peak = 0;

  /// 已写入的录音时长。
  int get durationMs => _dataBytes ~/ _bytesPerMs(sampleRate);

  /// 原始音频的峰值（0 至 32768）；全程为 0 说明系统没有交付真实声音。
  int get peak => _peak;

  static Future<WavRecordingWriter> create(
    File file, {
    required int sampleRate,
  }) async {
    await file.parent.create(recursive: true);
    // 先创建文件，使目录不可写等错误在开始录音前暴露。
    await file.create();
    final sink = file.openWrite()..add(_wavHeader(sampleRate, 0));
    return WavRecordingWriter._(file, sampleRate, sink);
  }

  /// 追加一段原始 PCM16LE；[pcm] 不会被修改。
  void add(Uint8List pcm) {
    final sampleCount = pcm.lengthInBytes ~/ 2;
    if (sampleCount == 0) return;
    final input = ByteData.sublistView(pcm);
    final output = ByteData(sampleCount * 2);
    for (var i = 0; i < sampleCount; i++) {
      final sample = input.getInt16(i * 2, Endian.little);
      _peak = math.max(_peak, sample.abs());
      output.setInt16(
        i * 2,
        (sample * _playbackGain).truncate().clamp(-32768, 32767),
        Endian.little,
      );
    }
    _sink.add(output.buffer.asUint8List());
    _dataBytes += sampleCount * 2;
  }

  /// 写完剩余数据并回填长度；写入过程中的磁盘错误在此抛出。
  Future<void> close() async {
    await _sink.close();
    final handle = await file.open(mode: FileMode.append);
    try {
      await handle.setPosition(0);
      await handle.writeFrom(_wavHeader(sampleRate, _dataBytes));
    } finally {
      await handle.close();
    }
  }
}

/// 按 [range] 裁剪录音，返回写入日志的结果说明。
///
/// 范围异常，或 VAD 收到的时长与文件相差超过 200 毫秒时保留原件，避免误删语音。
Future<String> trimWavRecording(File source, SpeechTrimRange range) async {
  final audioBytes = await source.length() - _headerBytes;
  if (audioBytes <= 0) return '保留原录音：文件没有音频数据';
  final sampleRate = await _readSampleRate(source);
  final bytesPerMs = _bytesPerMs(sampleRate);
  final originalMs = audioBytes ~/ bytesPerMs;
  if (range.startMs < 0 ||
      range.endMs <= range.startMs ||
      range.endMs > range.inputMs ||
      (originalMs - range.inputMs).abs() > 200) {
    return '保留原录音：范围或时长异常 originalMs=$originalMs';
  }
  final start = range.startMs * bytesPerMs;
  final end = range.endMs == range.inputMs
      ? audioBytes
      : math.min(audioBytes, range.endMs * bytesPerMs);
  if (end <= start || end - start == audioBytes) {
    return '保留原录音 originalMs=$originalMs';
  }

  // 写完整后再替换，失败时原录音保持不变。
  final trimmed = File('${source.path}.trim');
  try {
    final sink = trimmed.openWrite()..add(_wavHeader(sampleRate, end - start));
    await sink.addStream(
      source.openRead(_headerBytes + start, _headerBytes + end),
    );
    await sink.close();
    if (await trimmed.length() != _headerBytes + end - start) {
      throw FileSystemException('裁剪后的长度不符', trimmed.path);
    }
    await trimmed.rename(source.path);
  } on FileSystemException {
    if (await trimmed.exists()) await trimmed.delete();
    rethrow;
  }
  return '裁剪完成 originalMs=$originalMs '
      'outputMs=${(end - start) ~/ bytesPerMs}';
}

int _bytesPerMs(int sampleRate) => sampleRate * 2 ~/ 1000;

Future<int> _readSampleRate(File source) async {
  final handle = await source.open();
  try {
    final header = await handle.read(_headerBytes);
    return ByteData.sublistView(header)
        .getUint32(_sampleRateOffset, Endian.little);
  } finally {
    await handle.close();
  }
}

Uint8List _wavHeader(int sampleRate, int dataBytes) {
  final header = ByteData(_headerBytes);
  void ascii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      header.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  header.setUint32(4, _headerBytes - 8 + dataBytes, Endian.little);
  ascii(8, 'WAVEfmt ');
  header.setUint32(16, 16, Endian.little);
  header.setUint16(20, 1, Endian.little); // PCM
  header.setUint16(22, 1, Endian.little); // 单声道
  header.setUint32(_sampleRateOffset, sampleRate, Endian.little);
  header.setUint32(28, sampleRate * 2, Endian.little);
  header.setUint16(32, 2, Endian.little);
  header.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  header.setUint32(40, dataBytes, Endian.little);
  return header.buffer.asUint8List();
}
