import 'dart:collection';
import 'dart:typed_data';

/// VAD 与 ASR 缓冲区共享的 PCM 音频帧。
class SpeechAudioFrame {
  const SpeechAudioFrame(this.bytes);

  final Uint8List bytes;
}

/// 保存前置音频和待发送 ASR 音频，并在缓冲区间共享帧数据。
class SpeechAudioBuffer {
  SpeechAudioBuffer({
    this.preRollFrameCapacity = 32,
    this.pendingByteCapacity = 10 * 1024 * 1024,
  }) : assert(preRollFrameCapacity > 0),
       assert(pendingByteCapacity > 0);

  final int preRollFrameCapacity;
  final int pendingByteCapacity;
  final Queue<SpeechAudioFrame> _preRoll = Queue<SpeechAudioFrame>();
  final Queue<SpeechAudioFrame> _pending = Queue<SpeechAudioFrame>();
  int _pendingBytes = 0;

  int get pendingBytes => _pendingBytes;
  int get preRollBytes =>
      _preRoll.fold(0, (sum, frame) => sum + frame.bytes.length);
  int get pendingFrameCount => _pending.length;

  void addPreRoll(SpeechAudioFrame frame) {
    _preRoll.addLast(frame);
    while (_preRoll.length > preRollFrameCapacity) {
      _preRoll.removeFirst();
    }
  }

  void flushPreRollToPending() {
    while (_preRoll.isNotEmpty) {
      _addPending(_preRoll.removeFirst());
    }
  }

  void addPending(SpeechAudioFrame frame) => _addPending(frame);

  SpeechAudioFrame? takePending() {
    if (_pending.isEmpty) return null;
    final frame = _pending.removeFirst();
    _pendingBytes -= frame.bytes.length;
    return frame;
  }

  void clear() {
    _preRoll.clear();
    _pending.clear();
    _pendingBytes = 0;
  }

  void _addPending(SpeechAudioFrame frame) {
    if (_pendingBytes + frame.bytes.length > pendingByteCapacity) {
      throw StateError('Pending speech audio buffer capacity exceeded');
    }
    _pending.addLast(frame);
    _pendingBytes += frame.bytes.length;
  }
}
