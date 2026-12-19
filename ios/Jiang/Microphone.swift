import AVFoundation
import Foundation
import JiangCore

@MainActor protocol Recorder {
  var permission: AVAudioApplication.recordPermission { get }
  func request() async -> Bool
  /// 打开系统的录音通道。要零点几秒，所以不占主线程。之后一定要 finish 或 discard
  func open() async throws
  func start() throws
  /// 边录边交出 16 kHz 的声音
  func start(_ feed: @escaping @Sendable (Data) -> Void) throws
  func level() -> Double
  func finish() throws -> Data
  func discard()
}

extension Recorder {
  func start(_ feed: @escaping @Sendable (Data) -> Void) throws { try start() }
}

@MainActor final class Microphone: Recorder {
  /// 开和关都慢，排在同一条后台队列里：不卡界面，先后也不会乱
  nonisolated private static let queue = DispatchQueue(label: "jiang.microphone", qos: .userInitiated)
  private var opened = false
  var recorder: AVAudioRecorder?
  var tape: Tape?
  var permission: AVAudioApplication.recordPermission { AVAudioApplication.shared.recordPermission }
  func request() async -> Bool { await AVAudioApplication.requestRecordPermission() }
  func open() async throws {
    opened = true
    try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
      Self.queue.async {
        let session = AVAudioSession.sharedInstance()
        do {
          try session.setCategory(.record, mode: .default)
          // 录音时系统默认不让震动，话筒的震动要靠这一行。设不上也照常录
          try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
          try session.setActive(true)
          c.resume()
        } catch { c.resume(throwing: error) }
      }
    }
  }
  private func close() {
    guard opened else { return }
    opened = false
    Self.queue.async {
      try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
  }
  func start() throws {
    let file = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
    do {
      let r = try AVAudioRecorder(
        url: file,
        settings: [
          AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
          AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
          AVLinearPCMIsBigEndianKey: false,
        ])
      recorder = r
      r.isMeteringEnabled = true
      guard r.record(forDuration: 60) else { throw Problem.other }
    } catch {
      discard()
      try? FileManager.default.removeItem(at: file)
      throw error
    }
  }
  func start(_ feed: @escaping @Sendable (Data) -> Void) throws {
    let t = Tape()
    try t.start(feed)
    tape = t
  }
  func level() -> Double {
    if let tape { return tape.level }
    guard let recorder else { return 0 }
    recorder.updateMeters()
    return min(1, pow(10, Double(recorder.peakPower(forChannel: 0)) / 30) * 1.5)
  }
  func finish() throws -> Data {
    if let tape {
      self.tape = nil
      let pcm = tape.stop()
      close()
      return Wav.wrap(pcm)
    }
    guard let recorder else { throw Problem.quiet }
    recorder.stop()
    defer { discard() }
    return try Data(contentsOf: recorder.url)
  }
  func discard() {
    defer { close() }
    if let tape {
      self.tape = nil
      _ = tape.stop()
    }
    guard let recorder else { return }
    recorder.stop()
    try? FileManager.default.removeItem(at: recorder.url)
    self.recorder = nil
  }
}
