import AVFoundation
import XCTest

final class RunnerTests: XCTestCase {
  func testTrimRespectsDeviceSampleRateAndKeepsQuietAudio() throws {
    let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
    defer { try? FileManager.default.removeItem(at: url) }
    let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 1))
    let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96000))
    buffer.frameLength = 96000
    let samples = try XCTUnwrap(buffer.floatChannelData)[0]
    for i in 0..<96000 { samples[i] = i == 48000 ? 0.5 : 0.001 }
    try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
    let original = try Data(contentsOf: url)
    _ = try RecordingTrimmer.trim(url, startMs: 0, endMs: 428, inputMs: 500)
    XCTAssertEqual(try Data(contentsOf: url), original)
    _ = try RecordingTrimmer.trim(url, startMs: 300, endMs: 1700, inputMs: 2000)
    let output = try AVAudioFile(forReading: url)
    XCTAssertEqual(output.length, 67200)
    try output.read(into: buffer)
    XCTAssertEqual(samples[0], 0.001)
    XCTAssertEqual(samples[33600], 0.5)
  }
}
