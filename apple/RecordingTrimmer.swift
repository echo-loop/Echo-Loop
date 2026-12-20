import AVFoundation
import Darwin

/// Silero 已经选定带缓冲的范围。文件采样率取自录音设备，不一定是 16 kHz。
enum RecordingTrimmer {
  static func trim(_ url: URL, startMs: Int, endMs: Int, inputMs: Int) throws -> String {
    let source = try AVAudioFile(forReading: url)
    let rate = source.processingFormat.sampleRate
    let originalMs = Int(Double(source.length) * 1000 / rate)
    guard startMs >= 0, endMs > startMs, inputMs >= endMs,
          abs(originalMs - inputMs) <= 200 else {
      return "保留原录音：范围或时长异常 originalMs=\(originalMs)"
    }
    let start = AVAudioFramePosition(Double(startMs) * rate / 1000)
    let end = endMs == inputMs ? source.length
      : min(source.length, AVAudioFramePosition(Double(endMs) * rate / 1000))
    guard end > start, end - start < source.length else {
      return "保留原录音 originalMs=\(originalMs)"
    }

    let temp = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString + ".caf")
    do {
      // 关闭写入句柄后再校验实际帧数，避免短读或文件头未回填时覆盖原件。
      try copyFrames(source, to: temp, start: start, end: end)
      let output = try AVAudioFile(forReading: temp)
      guard output.length == end - start else { throw CocoaError(.fileReadCorruptFile) }
      guard rename(temp.path, url.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
      return "裁剪完成 originalMs=\(originalMs) outputMs=\(Int(Double(output.length) * 1000 / rate))"
    } catch {
      if FileManager.default.fileExists(atPath: temp.path) {
        try FileManager.default.removeItem(at: temp)
      }
      throw error
    }
  }

  private static func copyFrames(
    _ source: AVAudioFile, to url: URL, start: AVAudioFramePosition, end: AVAudioFramePosition
  ) throws {
    let output = try AVAudioFile(forWriting: url, settings: source.fileFormat.settings)
    guard let buffer = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: 4096)
    else { throw CocoaError(.fileWriteUnknown) }
    source.framePosition = start
    while source.framePosition < end {
      let count = AVAudioFrameCount(min(4096, end - source.framePosition))
      try source.read(into: buffer, frameCount: count)
      guard buffer.frameLength == count else { throw CocoaError(.fileReadCorruptFile) }
      try output.write(from: buffer)
    }
  }
}
