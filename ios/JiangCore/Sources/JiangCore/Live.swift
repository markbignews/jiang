// 边说边识别。OpenAI Realtime 的转写会话，以及阿里云百炼的同类接口：事件名基本一样，地址、设置和返回字段不同。
// https://developers.openai.com/api/docs/guides/realtime-transcription
// https://help.aliyun.com/zh/model-studio/qwen-asr-realtime-interaction-process
import Foundation

enum Dialect: Equatable {
  case openAI, aliyun

  init(_ base: String) {
    let host = URL(string: base)?.host?.lowercased() ?? ""
    self = host == "aliyuncs.com" || host.hasSuffix(".aliyuncs.com") ? .aliyun : .openAI
  }
  func url(_ ep: ModelEndpoint) -> URL? {
    guard ep.safe, var c = URLComponents(string: ep.base) else { return nil }
    c.scheme = "wss"
    switch self {
    case .openAI:
      c.path += "/realtime"
      c.queryItems = [URLQueryItem(name: "intent", value: "transcription")]
    case .aliyun:
      c.path = "/api-ws/v1/realtime"
      c.queryItems = [URLQueryItem(name: "model", value: ep.model)]
    }
    return c.url
  }
  func opening(_ model: String) -> [String: Any] {
    switch self {
    case .openAI:
      var transcription: [String: Any] = ["model": model]
      // 新模型只收 languages，旧的只收 language
      if model.hasPrefix("gpt-live") {
        transcription["languages"] = ["zh"]
      } else {
        transcription["language"] = "zh"
      }
      let input: [String: Any] = [
        "format": ["type": "audio/pcm", "rate": 24000] as [String: Any],
        "transcription": transcription, "turn_detection": NSNull(),
      ]
      return [
        "type": "session.update",
        "session": ["type": "transcription", "audio": ["input": input]] as [String: Any],
      ]
    case .aliyun:
      // 必须开自动断句：关掉以后，要等整句提交了才出字
      return [
        "type": "session.update", "event_id": UUID().uuidString,
        "session": [
          "input_audio_format": "pcm", "sample_rate": 16000,
          "input_audio_transcription": ["language": "zh"],
          "turn_detection": [
            "type": "server_vad", "threshold": NSDecimalNumber(string: "0.0"),
            "silence_duration_ms": 800,
          ] as [String: Any],
        ] as [String: Any],
      ]
    }
  }
  func append(_ pcm: Data) -> [String: Any] {
    [
      "type": "input_audio_buffer.append", "event_id": UUID().uuidString,
      "audio": pcm.base64EncodedString(),
    ]
  }
  var closing: [String: Any] {
    [
      "type": self == .openAI ? "input_audio_buffer.commit" : "session.finish",
      "event_id": UUID().uuidString,
    ]
  }
}

/// 把平台发来的事件拼成一段完整的话。阿里云会按停顿分成几句，按出现的先后接起来。
struct Transcript {
  let dialect: Dialect
  private var order = [String](), parts = [String: String]()
  init(_ dialect: Dialect) { self.dialect = dialect }
  var text: String {
    order.map { parts[$0] ?? "" }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
  }
  /// 返回 true 表示全部识别完
  mutating func take(_ event: [String: Any]) throws -> Bool {
    let id = event["item_id"] as? String ?? ""
    func put(_ value: String) {
      if parts[id] == nil { order.append(id) }
      parts[id] = value
    }
    switch event["type"] as? String {
    case "conversation.item.input_audio_transcription.delta":
      put((parts[id] ?? "") + (event["delta"] as? String ?? ""))
    case "conversation.item.input_audio_transcription.text":
      // text 已经确定，stash 还可能改
      put((event["text"] as? String ?? "") + (event["stash"] as? String ?? ""))
    case "conversation.item.input_audio_transcription.completed":
      put(event["transcript"] as? String ?? parts[id] ?? "")
      return dialect == .openAI
    case "session.finished": return true
    case "error", "conversation.item.input_audio_transcription.failed":
      throw Self.problem(event["error"] as? [String: Any] ?? [:])
    default: break
    }
    return false
  }
  static func problem(_ error: [String: Any]) -> Problem {
    let code = (error["code"] as? String ?? "").lowercased()
    let kind = (error["type"] as? String ?? "").lowercased()
    let param = (error["param"] as? String ?? "").lowercased()
    if code.contains("api_key") || code.contains("apikey") || kind.contains("authentication") {
      return .key
    }
    if code.contains("quota") || code.contains("rate_limit") || code.contains("throttl") {
      return .busy
    }
    if code.contains("model") || param.hasSuffix("model") { return .path }
    return .bad
  }
}

/// 16 kHz 升到 24 kHz，每 2 个点变 3 个。OpenAI 只收 24 kHz。
struct Upsampler {
  private var rest = [Int16]()
  mutating func push(_ pcm: Data) -> Data {
    let bytes = [UInt8](pcm)
    for i in stride(from: 0, to: bytes.count - 1, by: 2) {
      rest.append(Int16(bitPattern: UInt16(bytes[i]) | UInt16(bytes[i + 1]) << 8))
    }
    var out = Data(capacity: rest.count * 3)
    func put(_ v: Int) {
      let u = UInt16(bitPattern: Int16(v))
      out.append(UInt8(u & 255))
      out.append(UInt8(u >> 8))
    }
    var i = 0
    while i + 2 < rest.count {
      let a = Int(rest[i]), b = Int(rest[i + 1]), c = Int(rest[i + 2])
      put(a)
      put((a + 2 * b) / 3)
      put((2 * b + c) / 3)
      i += 2
    }
    rest.removeFirst(i)
    return out
  }
}

/// 一次录音对应一个。feed 可以在任何线程调用，连上之前的声音会排队，不会丢。
public final class LiveTranscriber: @unchecked Sendable {
  private let audio: AsyncStream<Data>.Continuation
  private let work: Task<String, Error>

  init(_ ep: ModelEndpoint, session: URLSession, onText: @escaping @Sendable (String) -> Void) {
    let (stream, continuation) = AsyncStream<Data>.makeStream()
    audio = continuation
    work = Task.detached { try await Self.run(ep, session, stream, onText) }
  }
  deinit { cancel() }
  /// 16 kHz、16 位、单声道
  public func feed(_ pcm: Data) { audio.yield(pcm) }
  /// 说完了，等最后的结果
  public func finish() async throws -> String {
    audio.finish()
    return try await work.value
  }
  public func cancel() {
    audio.finish()
    work.cancel()
  }

  private static func run(
    _ ep: ModelEndpoint, _ session: URLSession, _ audio: AsyncStream<Data>,
    _ onText: @escaping @Sendable (String) -> Void
  ) async throws -> String {
    let dialect = Dialect(ep.base)
    guard let url = dialect.url(ep) else { throw Problem.path }
    var request = URLRequest(url: url)
    request.setValue("Bearer " + ep.key, forHTTPHeaderField: "Authorization")
    let socket = session.webSocketTask(with: request)
    socket.delegate = NoRedirect()
    socket.resume()

    @Sendable func send(_ event: [String: Any]) async throws {
      let data = try JSONSerialization.data(withJSONObject: event)
      try await socket.send(.string(String(decoding: data, as: UTF8.self)))
    }
    return try await withTaskCancellationHandler {
      try await withThrowingTaskGroup(of: String.self) { group in
        // 先断开，另一边才会停下来
        defer {
          socket.cancel(with: .normalClosure, reason: nil)
          group.cancelAll()
        }
        group.addTask {
          do {
            try await send(dialect.opening(ep.model))
            var up = Upsampler()
            for await chunk in audio {
              let pcm = dialect == .openAI ? up.push(chunk) : chunk
              if !pcm.isEmpty { try await send(dialect.append(pcm)) }
            }
            try Task.checkCancellation()
            try await send(dialect.closing)
          } catch {
            // 让接收那边先说出真正的原因
            try await Task.sleep(for: .seconds(1))
            throw Self.failure(socket)
          }
          try await Task.sleep(for: .seconds(15))
          throw Problem.slow
        }
        group.addTask {
          var transcript = Transcript(dialect)
          var shown = ""
          while true {
            let message: URLSessionWebSocketTask.Message
            do { message = try await socket.receive() } catch { throw Self.failure(socket) }
            let data: Data
            switch message {
            case .string(let s): data = Data(s.utf8)
            case .data(let d): data = d
            @unknown default: continue
            }
            guard let event = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
              continue
            }
            let done = try transcript.take(event)
            if transcript.text != shown {
              shown = transcript.text
              onText(shown)
            }
            if done {
              guard !shown.isEmpty else { throw Problem.quiet }
              return shown
            }
          }
        }
        guard let text = try await group.next() else { throw Problem.bad }
        return text
      }
    } onCancel: {
      socket.cancel()
    }
  }
  /// 没连上时看握手的状态码
  private static func failure(_ socket: URLSessionWebSocketTask) -> Problem {
    guard let response = socket.response as? HTTPURLResponse else { return .net }
    switch response.statusCode {
    case 401, 403: return .key
    case 402, 429: return .busy
    case 300..<400, 400, 404, 422: return .path
    default: return .net
    }
  }
}

extension Models {
  public func live(_ ep: ModelEndpoint, onText: @escaping @Sendable (String) -> Void)
    -> LiveTranscriber
  { LiveTranscriber(ep, session: session, onText: onText) }

  /// 用实时模型识别一段已经录好的声音：试 Key，或者中途断网后重来一次
  func replay(_ wav: Data, with ep: ModelEndpoint) async throws -> String {
    let live = self.live(ep) { _ in }
    let pcm = Wav.body(wav)
    for i in stride(from: 0, to: pcm.count, by: 6400) {
      live.feed(Data(pcm[i..<min(i + 6400, pcm.count)]))
    }
    return try await withTaskCancellationHandler {
      try await live.finish()
    } onCancel: {
      live.cancel()
    }
  }
}

extension Wav {
  /// 16 kHz、16 位、单声道的声音加上文件头
  public static func wrap(_ pcm: Data) -> Data {
    var d = Data()
    func le(_ v: Int, _ n: Int) { for i in 0..<n { d.append(UInt8(v >> (8 * i) & 255)) } }
    d.append(Data("RIFF".utf8))
    le(36 + pcm.count, 4)
    d.append(Data("WAVEfmt ".utf8))
    for (v, n) in [(16, 4), (1, 2), (1, 2), (16000, 4), (32000, 4), (2, 2), (16, 2)] { le(v, n) }
    d.append(Data("data".utf8))
    le(pcm.count, 4)
    return d + pcm
  }
  /// 取出声音本身，调用前先 validate
  static func body(_ wav: Data) -> Data {
    let b = [UInt8](wav)
    var i = 12
    while i + 8 <= b.count {
      let size = (0..<4).reduce(0) { $0 | Int(b[i + 4 + $1]) << ($1 * 8) }
      if b[i..<i + 4].elementsEqual(Array("data".utf8)) {
        return Data(b[(i + 8)..<min(i + 8 + size, b.count)])
      }
      i += 8 + size + size % 2
    }
    return Data()
  }
}
