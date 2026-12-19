// 边录边把声音交出去。只有填了实时语音模型时才用，其他情况仍走 AVAudioRecorder。
import AVFoundation
import Foundation
import JiangCore

/// 声音从音频线程进来，所以加锁
final class Tape: @unchecked Sendable {
  private let lock = NSLock()
  private var pcm = Data(), peak = 0.0
  private let engine = AVAudioEngine()
  private static let limit = 60 * 32000

  func start(_ feed: @escaping @Sendable (Data) -> Void) throws {
    let input = engine.inputNode
    let from = input.outputFormat(forBus: 0)
    guard from.sampleRate > 0, from.channelCount > 0,
      let to = AVAudioFormat(
        commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true),
      let converter = AVAudioConverter(from: from, to: to)
    else { throw Problem.other }
    input.installTap(onBus: 0, bufferSize: 2048, format: from) { [weak self] buffer, _ in
      let room = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / from.sampleRate) + 32
      guard let self, let out = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: room) else { return }
      var given = false
      var error: NSError?
      converter.convert(to: out, error: &error) { _, status in
        status.pointee = given ? .noDataNow : .haveData
        defer { given = true }
        return given ? nil : buffer
      }
      guard error == nil, out.frameLength > 0, let samples = out.int16ChannelData?[0] else { return }
      let n = Int(out.frameLength)
      let data = Data(bytes: samples, count: n * 2)
      let top = (0..<n).reduce(0) { max($0, abs(Int(samples[$1]))) }
      if self.add(data, peak: Double(top) / 32768) { feed(data) }
    }
    engine.prepare()
    do { try engine.start() } catch {
      input.removeTap(onBus: 0)
      throw error
    }
  }
  private func add(_ data: Data, peak top: Double) -> Bool {
    lock.lock()
    defer { lock.unlock() }
    guard pcm.count + data.count <= Self.limit else { return false }
    pcm.append(data)
    peak = top
    return true
  }
  /// 和 AVAudioRecorder 那边同一条换算，声波看起来一样
  var level: Double {
    lock.lock()
    defer { lock.unlock() }
    return peak > 0 ? min(1, pow(10, 20 * log10(peak) / 30) * 1.5) : 0
  }
  func stop() -> Data {
    engine.inputNode.removeTap(onBus: 0)
    engine.stop()
    lock.lock()
    defer { lock.unlock() }
    return pcm
  }
}
