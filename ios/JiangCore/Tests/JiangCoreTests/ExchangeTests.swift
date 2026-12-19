import XCTest

@testable import JiangCore

private final class Exchange: URLProtocol {
  static let lock = NSLock()
  static var letter: [String: Any]?
  static var gift: [String: Any]?
  static var opened = false
  override class func canInit(with request: URLRequest) -> Bool { true }
  override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
  override func stopLoading() {}
  override func startLoading() {
    Self.lock.lock()
    defer { Self.lock.unlock() }
    let url = request.url!
    let auth = request.value(forHTTPHeaderField: "Authorization")
    let method = request.httpMethod!
    var data = request.httpBody ?? Data()
    if let stream = request.httpBodyStream {
      stream.open()
      defer { stream.close() }
      var buf = [UInt8](repeating: 0, count: 4096)
      while true {
        let n = stream.read(&buf, maxLength: 4096)
        if n <= 0 { break }
        data.append(contentsOf: buf.prefix(n))
      }
    }
    let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    var body: [String: Any] = ["ok": true]
    var status = 200
    switch (method, url.path, auth) {
    case ("POST", "/api/me", nil): body = ["token": (obj["seed"] as? Int) == 1 ? "A" : "B"]
    case ("POST", "/api/planes", "Bearer A"):
      XCTAssertTrue(obj["name"] is NSNull)
      XCTAssertTrue(obj["icon"] is NSNull)
      if let first = Self.letter { XCTAssertEqual(first["key"] as? String, obj["key"] as? String) }
      Self.letter = obj
      body = ["id": 19]
    case ("GET", "/api/sync", "Bearer A"), ("GET", "/api/sync", "Bearer B"):
      var item = Self.letter ?? [:]
      item["id"] = 19
      item["seed"] = 1
      item["award"] = Self.gift
      item["at"] = Self.gift == nil ? nil : 1_800_000_000_000
      body = [
        "feed": auth == "Bearer B" && Self.gift == nil ? [item] : [],
        "planes": auth == "Bearer A" && !Self.opened ? [item] : [],
      ]
    case ("POST", "/api/planes/19/award", "Bearer B"):
      if Self.gift != nil {
        status = 409
        body = ["code": "taken"]
      } else {
        Self.gift = obj
      }
    case ("POST", "/api/planes/19/open", "Bearer A"): Self.opened = true
    case ("DELETE", "/api/me", "Bearer A"): Self.letter = nil
    default:
      status = 401
      body = ["code": "who"]
    }
    client?.urlProtocol(
      self,
      didReceive: HTTPURLResponse(
        url: url, statusCode: status, httpVersion: nil, headerFields: nil)!,
      cacheStoragePolicy: .notAllowed)
    client?.urlProtocol(self, didLoad: try! JSONSerialization.data(withJSONObject: body))
    client?.urlProtocolDidFinishLoading(self)
  }
}

final class ExchangeTests: XCTestCase {
  func testOnlyExplicitExamplesReturnOnTimer() throws {
    let now = Date(), text = Samples.sayings[0]
    let r = Samples.summarize(text)
    var j = Journal(now: now)
    j.post(r, raw: text, now: now)
    j.post(r, raw: text, example: true, now: now)
    j = try Journal.restore(JSONEncoder().encode(j))
    j.deliverExamples(at: now + 7.99)
    XCTAssertTrue(j.planes.allSatisfy { $0.award == nil })
    j.deliverExamples(at: now + 8)
    XCTAssertNotNil(j.planes.first?.award)
    XCTAssertTrue(j.planes.first!.example)
    j.deliverExamples(at: now + 86400)
    XCTAssertNil(j.planes.last?.award)
    j.dropExamples()
    XCTAssertEqual(j.planes.count, 1)
    XCTAssertFalse(j.planes[0].example)
  }
  func testExchangeAndReplay() async throws {
    Exchange.letter = nil
    Exchange.gift = nil
    Exchange.opened = false
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [Exchange.self]
    let api = API(
      URL(string: "https://fixture.invalid")!, session: URLSession(configuration: config))
    var j = Journal(seed: 1)
    j.post(Record(line: "标题", tag: "学习"), raw: "完整的原话")
    let p = try XCTUnwrap(j.planes.first)
    let a = try await api.join(1)
    let b = try await api.join(2)
    let id = try await api.publish(p, token: a)
    j = try Journal.restore(JSONEncoder().encode(j))
    let second = try await api.publish(j.planes[0], token: a)
    XCTAssertEqual(id, second)
    j.sent(p.key, id: second)
    let mine = try await api.sync(a)
    XCTAssertTrue(mine.feed.isEmpty)
    j.merge(mine)
    XCTAssertNil(j.collect(p.id))
    let theirs = try await api.sync(b)
    let entry = try XCTUnwrap(theirs.feed.first)
    XCTAssertEqual(entry.line, "标题")
    XCTAssertEqual(entry.raw, "完整的原话")
    let title = entry.choices[0]
    let gift = Gift(name: title, cite: "辛苦啦", spec: Catalog.shared.spec(title, tag: entry.tag))
    try await api.award(id, gift: gift, token: b)
    do {
      try await api.award(id, gift: gift, token: b)
      XCTFail()
    } catch { XCTAssertEqual(error as? Problem, .taken) }
    let incoming = try await api.sync(a)
    j.merge(incoming)
    j.merge(incoming)
    XCTAssertTrue(j.shouldNotify())
    XCTAssertFalse(j.shouldNotify())
    let medal = try XCTUnwrap(j.collect(p.id))
    XCTAssertEqual(medal.spec, gift.spec)
    XCTAssertEqual(medal.cite, gift.cite)
    j = try Journal.restore(JSONEncoder().encode(j))
    j.merge(incoming)
    XCTAssertTrue(j.planes.isEmpty)
    XCTAssertEqual(j.toAck, [id])
    try await api.opened(id, token: a)
    j.toAck = []
    j.merge(incoming)
    XCTAssertEqual(j.badges.count, 1)
    XCTAssertTrue(j.planes.isEmpty)
    let ack = try await api.sync(a)
    XCTAssertTrue(ack.planes.isEmpty)
    try await api.leave(a)
  }
  func testMigrationAndValidation() throws {
    let v1 = Data(
      #"{"version":1,"name":"豆包","seed":2,"day":0,"count":1,"nextID":5,"badges":[],"planes":[{"id":4}]}"#
        .utf8)
    var j = try Journal.restore(v1)
    XCTAssertEqual(j.name, "豆包")
    XCTAssertTrue(j.planes.isEmpty)
    let invalid = BadgeSpec(shape: "invalid", fill: "", band: "", deco: "", icon: "")
    j.post(Record(line: String(repeating: "长", count: 60), tag: "生活"), raw: "原话")
    XCTAssertEqual(j.planes[0].line.count, 44)
    j.receive(j.planes[0].key, gift: Gift(name: "奖", cite: "", spec: invalid), at: Date())
    XCTAssertFalse(j.shouldNotify())
  }
}
