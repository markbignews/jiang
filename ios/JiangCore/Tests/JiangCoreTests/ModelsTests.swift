import XCTest

@testable import JiangCore

/// 假的 OpenAI 格式平台。按模型名决定怎么回答。
private final class FakeOpenAI: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    var data = request.httpBody ?? Data()
    if let stream = request.httpBodyStream {
      stream.open()
      var buffer = [UInt8](repeating: 0, count: 4096)
      while case let n = stream.read(&buffer, maxLength: buffer.count), n > 0 {
        data.append(contentsOf: buffer[0..<n])
      }
      stream.close()
    }
    var status = 200
    var reply: [String: Any] = [:]
    func answer(_ s: String) { reply = ["choices": [["message": ["content": s]]]] }
    let good =
      #"<think>{不要这个}</think>```json{"line":"今天，和女朋友修好了阳台灯。","tag":"生活","care":false,"name":"灯亮了奖","icon":"light_bulb"}```"#
    if request.value(forHTTPHeaderField: "Authorization") != "Bearer sk-test" {
      status = 401
    } else if request.url?.path == "/v1/audio/transcriptions" {
      let text = String(decoding: data, as: UTF8.self)
      let ok = ["name=\"model\"", "name=\"language\"", "filename=\"a.wav\"", "RIFF"]
        .allSatisfy { text.contains($0) }
      status = ok ? 200 : 400
      reply = ["text": text.contains("silent") ? "" : " 今天很好 "]
    } else if request.url?.path == "/v1/chat/completions" {
      let body = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
      switch body["model"] as? String {
      case "plain" where body["temperature"] != nil: status = 400
      case "poem": answer("我不会写诗")
      case "missing": status = 404
      case "busy": status = 429
      default: answer(good)
      }
    } else {
      status = 404
    }
    let response = HTTPURLResponse(
      url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: reply))
    client?.urlProtocolDidFinishLoading(self)
  }
}

final class ModelsTests: XCTestCase {
  private let models: Models = {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [FakeOpenAI.self]
    return Models(session: URLSession(configuration: config))
  }()
  private func ep(_ model: String, key: String = "sk-test") -> ModelEndpoint {
    ModelEndpoint(base: "https://fixture.invalid/v1", key: key, model: model)
  }
  func testRecord() async throws {
    for model in ["good", "plain"] {
      let r = try await models.record("和女朋友修好了阳台灯", with: ep(model))
      XCTAssertEqual(r.line, "今天和伴侣修好了阳台灯")
      XCTAssertEqual(r.tag, "生活")
      XCTAssertEqual(r.name, "灯亮了奖")
      XCTAssertEqual(r.icon, "light_bulb")
      XCTAssertEqual(r.care, false)
    }
  }
  func testFailures() async {
    let cases: [(ModelEndpoint, Problem)] = [
      (ep("good", key: "wrong"), .key), (ep("missing"), .path), (ep("busy"), .busy),
      (ep("poem"), .bad),
      (ModelEndpoint(base: "http://fixture.invalid/v1", key: "sk-test", model: "good"), .path),
    ]
    for (endpoint, expected) in cases {
      do {
        _ = try await models.record("你好", with: endpoint)
        XCTFail(endpoint.model)
      } catch { XCTAssertEqual(error as? Problem, expected, endpoint.model) }
    }
  }
  func testVoice() async throws {
    let text = try await models.transcribe(Models.tone, with: ep("asr"))
    XCTAssertEqual(text, "今天很好")
    try await models.test(voice: ep("silent"))
  }
  func testAddress() {
    let a = ModelEndpoint(base: " https://a.cn/v1/chat/completions/ ", key: " k ", model: "")
      .cleaned(model: "m")
    XCTAssertEqual(a, ModelEndpoint(base: "https://a.cn/v1", key: "k", model: "m"))
    XCTAssertEqual(ModelEndpoint(key: "k").cleaned(model: "m").base, ModelEndpoint.openAI)
    XCTAssertFalse(ModelEndpoint().ready)
  }
  func testWords() {
    XCTAssertEqual(Words.neutral("他和其他人弹吉他"), "TA和其他人弹吉他")
    let r = Words.checkRecord(
      ["line": "跑步", "tag": "健身", "care": "yes", "name": "你真棒", "icon": "dragon"])
    XCTAssertEqual(r.line, "今天跑步")
    XCTAssertEqual(r.tag, "小事")
    XCTAssertEqual(r.care, false)
    XCTAssertNil(r.name)
    XCTAssertNil(r.icon)
    XCTAssertEqual(Words.checkRecord(["line": "今天。"]).line, "")
    XCTAssertEqual(Words.title("今天跑了3.5公里，有点累但很开心。"), "今天跑了3.5公里，有点累但很开心")
    let long = Words.title(String(repeating: "走了很远的路，", count: 12))
    XCTAssertTrue(long.count <= 44 && long.hasSuffix("路"))
    XCTAssertEqual(Catalog.shared.icons.count, 89)
  }
}
