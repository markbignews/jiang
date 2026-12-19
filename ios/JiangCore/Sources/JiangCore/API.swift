import Foundation

public struct Record: Decodable {
  public let line, tag, name, icon: String?
  /// AI 按原话写的颁奖词。只给「演示」用，真的颁奖词由颁奖的人写
  public let cite: String?
  public let care: Bool?
  public init(
    line: String? = nil, tag: String? = nil, name: String? = nil, icon: String? = nil,
    care: Bool = false, cite: String? = nil
  ) {
    self.line = line
    self.tag = tag
    self.name = name
    self.icon = icon
    self.care = care
    self.cite = cite
  }
}
public enum Problem: String, Error, CaseIterable {
  case key, path, off, long, busy, net, slow, bad, quiet, who, taken, gone, db, other
  public var message: String {
    switch self {
    case .key, .path, .off: return "服务没接好"
    case .long: return "太长了，说短一点"
    case .busy: return "有点忙，等一会儿再试"
    case .net: return "连不上"
    case .slow: return "等太久了，再试一次"
    case .bad: return "AI 没答好，再试一次"
    case .quiet: return "没听清，再说一次"
    case .taken: return "已经有人颁过了"
    case .gone: return "这句话已经收回了"
    case .who, .db, .other: return "出错了，再试一次"
    }
  }
}
public enum Wav {
  public static func validate(_ data: Data) throws {
    let bytes = [UInt8](data)
    func number(_ start: Int, _ n: Int) -> Int {
      (0..<n).reduce(0) { $0 | (Int(bytes[start + $1]) << ($1 * 8)) }
    }
    func tag(_ i: Int) -> String { String(decoding: bytes[i..<i + 4], as: UTF8.self) }
    guard bytes.count >= 44, tag(0) == "RIFF", tag(8) == "WAVE" else { throw Problem.bad }
    var i = 12
    var valid = false
    while i + 8 <= bytes.count {
      let size = number(i + 4, 4)
      let base = i + 8
      let end = base + size
      guard end <= bytes.count else { throw Problem.bad }
      if tag(i) == "fmt ", size >= 16 {
        valid =
          number(base, 2) == 1 && number(base + 2, 2) == 1 && number(base + 4, 4) == 16000
          && number(base + 14, 2) == 16
      }
      if tag(i) == "data", valid {
        guard size <= 60 * 32000 + 3200 else { throw Problem.long }
        for j in stride(from: base, to: end - 1, by: 2) {
          if abs(Int(Int16(truncatingIfNeeded: number(j, 2)))) >= 263 { return }
        }
        throw Problem.quiet
      }
      i = end + size % 2
    }
    throw Problem.bad
  }
}
public struct API {
  private let base: URL, session: URLSession
  public init(_ base: URL, session: URLSession = URLSession(configuration: .ephemeral)) {
    self.base = base
    self.session = session
  }
  private struct Failure: Decodable { let code: String }
  private struct TextReply: Decodable { let text: String }
  private struct IconReply: Decodable { let icon: String? }
  public struct Health: Decodable { public let ready, voice: Bool }
  private func call<T: Decodable>(
    _ route: String, _ json: [String: Any]? = nil, wav: Data? = nil, token: String? = nil,
    method: String? = nil
  )
    async throws -> T
  {
    var request = URLRequest(
      url: base.appendingPathComponent("api/" + route), cachePolicy: .reloadIgnoringLocalCacheData,
      timeoutInterval: 60)
    if let json { request.httpBody = try JSONSerialization.data(withJSONObject: json) }
    if let wav { request.httpBody = wav }
    if request.httpBody != nil {
      request.httpMethod = "POST"
      request.setValue(
        wav == nil ? "application/json" : "audio/wav", forHTTPHeaderField: "Content-Type")
    }
    if let token { request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization") }
    if let method { request.httpMethod = method }
    do {
      let (data, response) = try await session.data(for: request)
      guard let http = response as? HTTPURLResponse else { throw Problem.bad }
      let decoder = JSONDecoder()
      if !(200..<300).contains(http.statusCode) {
        let error = try decoder.decode(Failure.self, from: data)
        throw Problem(rawValue: error.code) ?? .other
      }
      return try decoder.decode(T.self, from: data)
    } catch let e as Problem { throw e } catch is DecodingError { throw Problem.bad } catch let e
      as URLError where e.code == .timedOut
    { throw Problem.slow } catch { throw Problem.net }
  }
  public func health() async throws -> Health { try await call("health") }
  public func transcribe(_ data: Data) async throws -> String {
    try Wav.validate(data)
    let r: TextReply = try await call("transcribe", wav: data)
    guard !r.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw Problem.quiet
    }
    return r.text
  }
  public func record(_ text: String) async throws -> Record {
    let r: Record = try await call("record", ["text": text])
    guard r.care == true || (r.line?.isEmpty == false && r.tag != nil) else { throw Problem.bad }
    return r
  }
  public func polish(_ text: String) async throws -> String {
    let r: TextReply = try await call("polish", ["text": text])
    return r.text
  }
  public func icon(_ name: String, text: String, avoid: [String]) async throws -> String? {
    let r: IconReply = try await call("icon", ["name": name, "text": text, "avoid": avoid])
    return r.icon
  }
}

extension API {
  private struct Identity: Decodable { let token: String }
  private struct Receipt: Decodable { let id: Int }
  private struct Done: Decodable { let ok: Bool }
  public func join(_ seed: Int) async throws -> String {
    let r: Identity = try await call("me", ["seed": seed])
    guard !r.token.isEmpty else { throw Problem.bad }
    return r.token
  }
  public func leave(_ token: String) async throws {
    let _: Done = try await call("me", token: token, method: "DELETE")
  }
  public func publish(_ p: Letter, token: String) async throws -> Int {
    let r: Receipt = try await call(
      "planes",
      [
        "key": p.key, "line": p.line, "raw": p.raw, "tag": p.tag, "name": p.name as Any,
        "icon": p.icon as Any,
      ], token: token)
    return r.id
  }
  public func sync(_ token: String) async throws -> Snapshot {
    try await call("sync", token: token)
  }
  public func award(_ id: Int, gift: Gift, token: String) async throws {
    let data = try JSONEncoder().encode(gift)
    let fields = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    let _: Done = try await call("planes/\(id)/award", fields, token: token)
  }
  public func opened(_ id: Int, token: String) async throws {
    let _: Done = try await call("planes/\(id)/open", [:], token: token)
  }
}
