// 手机识别：Apple 的语音识别，只在本机跑，声音不发给任何人，也不用 Key。
import AVFoundation
import JiangCore
import Speech

/// 边录边认。手机识别和联网的实时模型都照这个来
protocol Hearing: AnyObject {
  func feed(_ pcm: Data)
  func finish() async throws -> String
  func cancel()
}
extension LiveTranscriber: Hearing {}

final class PhoneHearing: Hearing, @unchecked Sendable {
  enum Refusal: Error { case denied, missing }

  private let recognizer: SFSpeechRecognizer
  private let request = SFSpeechAudioBufferRecognitionRequest()
  private let format = AVAudioFormat(
    commonFormat: .pcmFormatInt16, sampleRate: 16000, channels: 1, interleaved: true)!
  private let onText: @Sendable (String) -> Void
  private let lock = NSLock()
  private var task: SFSpeechRecognitionTask?
  private var words = Stitcher(), result: Result<String, Error>?
  private var waiting: CheckedContinuation<String, Error>?

  static var undecided: Bool { SFSpeechRecognizer.authorizationStatus() == .notDetermined }
  static func ask() async -> Bool {
    await withCheckedContinuation { c in
      SFSpeechRecognizer.requestAuthorization { c.resume(returning: $0 == .authorized) }
    }
  }

  init(onText: @escaping @Sendable (String) -> Void) throws {
    guard SFSpeechRecognizer.authorizationStatus() == .authorized else { throw Refusal.denied }
    guard let r = SFSpeechRecognizer(locale: Locale(identifier: "zh-CN")),
      r.supportsOnDeviceRecognition
    else { throw Refusal.missing }
    recognizer = r
    self.onText = onText
    request.requiresOnDeviceRecognition = true  // 不许去掉：客户选它就是为了声音不出手机
    request.shouldReportPartialResults = true
    request.addsPunctuation = true
    request.taskHint = .dictation
    task = r.recognitionTask(with: request) { [weak self] result, error in
      self?.heard(result?.bestTranscription.formattedString, final: result?.isFinal == true, error)
    }
  }
  func feed(_ pcm: Data) {
    let frames = AVAudioFrameCount(pcm.count / 2)
    guard frames > 0, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames),
      let to = b.int16ChannelData?[0]
    else { return }
    b.frameLength = frames
    pcm.withUnsafeBytes { memcpy(to, $0.baseAddress!, Int(frames) * 2) }
    request.append(b)
  }
  private func heard(_ text: String?, final: Bool, _ error: Error?) {
    lock.lock()
    guard result == nil else { return lock.unlock() }
    if let text { words.take(text) }
    let now = words.text
    lock.unlock()
    if text != nil { onText(now) }
    // 出错前已经认出来的字照样用
    if final || error != nil { settle(now.isEmpty ? .failure(Problem.quiet) : .success(now)) }
  }
  private func settle(_ r: Result<String, Error>) {
    lock.lock()
    guard result == nil else { return lock.unlock() }
    result = r
    let w = waiting
    waiting = nil
    lock.unlock()
    w?.resume(with: r)
  }
  func finish() async throws -> String {
    request.endAudio()
    // 迟迟没有最后结果，就用现有的字
    let limit = Task { [weak self] in
      try await Task.sleep(for: .seconds(6))
      self?.heard(nil, final: true, nil)
    }
    defer {
      limit.cancel()
      task?.cancel()
    }
    return try await withCheckedThrowingContinuation { c in
      lock.lock()
      if let result {
        lock.unlock()
        c.resume(with: result)
      } else {
        waiting = c
        lock.unlock()
      }
    }
  }
  func cancel() {
    settle(.failure(CancellationError()))
    task?.cancel()
  }
}
