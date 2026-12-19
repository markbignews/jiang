import XCTest

@testable import JiangCore

private final class FixtureProtocol: URLProtocol {
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func startLoading() {
    guard let url = request.url else { return }
    let key = url.pathComponents[1]
    let route = url.lastPathComponent
    if key == "timeout" || key == "network" {
      client?.urlProtocol(
        self, didFailWithError: URLError(key == "timeout" ? .timedOut : .notConnectedToInternet))
      return
    }
    var status = 200
    let body: String
    switch key {
    case "invalid": body = "<html>unavailable</html>"
    case "care": body = #"{"care":true}"#
    case "ok":
      switch route {
      case "health": body = #"{"ready":true,"voice":true}"#
      case "icon": body = #"{"icon":null}"#
      case "record": body = #"{"line":"今天看书","tag":"学习","icon":null,"name":null}"#
      case "transcribe":
        if request.value(forHTTPHeaderField: "Content-Type") != "audio/wav" { status = 400 }
        body = #"{"text":"读书"}"#
      default: body = #"{"text":"恭喜"}"#
      }
    default:
      status = 503
      body = "{\"code\":\"\(key)\"}"
    }
    let response = HTTPURLResponse(
      url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
    client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: Data(body.utf8))
    client?.urlProtocolDidFinishLoading(self)
  }
  override func stopLoading() {}
}
final class APITests: XCTestCase {
  private func api(_ key: String) -> API {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [FixtureProtocol.self]
    return API(
      URL(string: "https://fixture.invalid/" + key)!, session: URLSession(configuration: config))
  }
  func testErrors() async {
    var cases = Problem.allCases.map { ($0.rawValue, $0) }
    cases += [("invalid", .bad), ("timeout", .slow), ("network", .net)]
    for (key, expected) in cases {
      do {
        _ = try await api(key).record("test")
        XCTFail(key)
      } catch { XCTAssertEqual(error as? Problem, expected) }
    }
  }
  func testContract() async throws {
    let a = api("ok")
    let health = try await a.health()
    XCTAssertTrue(health.ready && health.voice)
    let r = try await a.record("读书")
    XCTAssertNil(r.name)
    XCTAssertNil(r.icon)
    XCTAssertEqual(r.tag, "学习")
    let care = try await api("care").record("test")
    XCTAssertEqual(care.care, true)
    XCTAssertNil(care.line)
    let icon = try await a.icon("A", text: "B", avoid: ["mug"])
    XCTAssertNil(icon)
    let text = try await a.polish("C")
    XCTAssertEqual(text, "恭喜")
    var wav = Data([
      82, 73, 70, 70, 38, 0, 0, 0, 87, 65, 86, 69, 102, 109, 116, 32, 16, 0, 0, 0, 1, 0, 1, 0, 128,
      62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0, 100, 97, 116, 97, 2, 0, 0, 0, 6, 1,
    ])
    XCTAssertThrowsError(try Wav.validate(wav)) { XCTAssertEqual($0 as? Problem, .quiet) }
    wav[44] = 7
    let spoken = try await a.transcribe(wav)
    XCTAssertEqual(spoken, "读书")
    wav[22] = 2
    XCTAssertThrowsError(try Wav.validate(wav))
  }
}
