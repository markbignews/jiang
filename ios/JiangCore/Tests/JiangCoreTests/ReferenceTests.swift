import XCTest

@testable import JiangCore

final class ReferenceTests: XCTestCase {
  func data(_ name: String) throws -> Data {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0..<5 { url.deleteLastPathComponent() }
    return try Data(contentsOf: url.appendingPathComponent("docs/ref/data/" + name + ".json"))
  }
  func testInkAndColor() throws {
    let d = try data("vectors")
    let v = try JSONSerialization.jsonObject(with: d) as! [String: Any]
    for q in v["rnd"] as! [[Double]] { XCTAssertEqual(Pen.rnd(q[0]), q[1], accuracy: 0.000001) }
    for q in v["noise"] as! [[Double]] {
      XCTAssertEqual(Pen.noise(q[0], q[1]), q[2], accuracy: 0.000001)
    }
    for q in v["tint"] as! [[Any]] {
      XCTAssertEqual(tint(q[0] as! String, q[1] as! Double), q[2] as! String)
    }
    struct Drawing: Decodable { let path: Curve, opt: Pen, polygons: [[[Double]]] }
    struct Suite: Decodable { let pen: [Drawing] }
    for q in try JSONDecoder().decode(Suite.self, from: d).pen {
      let p = q.opt.polygons(q.path)
      XCTAssertEqual(p.map(\.count), q.polygons.map(\.count))
      for (a, b) in zip(p, q.polygons) {
        for (x, y) in zip(a, b) { XCTAssertLessThanOrEqual(hypot(x.x - y[0], x.y - y[1]), 0.2) }
      }
    }
  }
  func testCatalog() throws {
    let c = try Catalog()
    XCTAssertEqual([c.cats.count, c.props.count, c.presets.count, c.icons.count], [27, 8, 24, 89])
    func check(_ s: Scene) {
      for color in [s.fill, s.stroke].compactMap({ $0 }) where color.hasPrefix("@") {
        XCTAssertTrue(
          "@p @k @b @g @s @l @r @f @sel @on @dot @hd @halo @wk @ink".split(separator: " ").contains(
            Substring(color)), color)
      }
      s.children?.forEach(check)
    }
    c.cats.forEach(check)
    [c.art.plane, c.art.mic, c.art.burst].forEach(check)
    for p in c.props { [p.front, p.head, p.hand, p.behind].compactMap { $0 }.forEach(check) }
    for p in c.presets {
      XCTAssertTrue(c.icons.contains { $0.id == p.icon })
      check(c.medal(p.spec))
    }
    struct Spec: Decodable { let name, tag: String, salt: Int, icon: String?, out: BadgeSpec }
    struct Cut: Decodable { let rimQuadsPerTone: [Int] }
    struct Suite: Decodable { let spec: [Spec], cuts: [String: Cut] }
    let v = try JSONDecoder().decode(Suite.self, from: data("vectors"))
    for t in v.spec {
      XCTAssertEqual(c.spec(t.name, tag: t.tag, salt: t.salt, icon: t.icon), t.out)
    }
    for (k, t) in v.cuts {
      let cuts = try XCTUnwrap(c.cuts[k])
      for (a, b) in zip(cuts.rim, t.rimQuadsPerTone) {
        XCTAssertLessThanOrEqual(abs(a.count / 5 - b), 1)
      }
    }
    func compare(_ a: Scene, _ b: Scene) {
      XCTAssertEqual(a.fill, b.fill)
      XCTAssertEqual(a.stroke, b.stroke)
      XCTAssertEqual(a.opacity ?? 1, b.opacity ?? 1)
      XCTAssertEqual(a.hidden ?? false, b.hidden ?? false)
      XCTAssertEqual(a.transform?.count, b.transform?.count)
      for (x, y) in zip(a.transform ?? [], b.transform ?? []) {
        XCTAssertEqual(x, y, accuracy: 0.02)
      }
      XCTAssertEqual(a.children?.count, b.children?.count)
      for (x, y) in zip(a.children ?? [], b.children ?? []) { compare(x, y) }
    }
    for (k, s) in try JSONDecoder().decode([String: Scene].self, from: data("badgeScenes")) {
      let ribbon = k == "ribbonForCat"
      compare(
        c.medal(c.spec(ribbon ? "专注深耕奖" : k, tag: "学习"), weight: ribbon ? 0.9 : 1, ribbon: ribbon),
        s)
    }
  }
  func testFlights() throws {
    struct Frames: Decodable { let frames: [[Double]] }
    struct Pair: Decodable { let plane: Frames, badge: Frames? }
    let f = try JSONDecoder().decode([String: Pair].self, from: data("flights"))
    let delivery = Flight.deliver(
      cat: CGRect(x: 195 - 130 * 0.507, y: 364, width: 130, height: 145.6), W: 390)
    let pickup = Flight.pickup(hook: CGPoint(x: 195, y: 260), W: 390)
    XCTAssertFalse(try XCTUnwrap(pickup.badgeFrame(at: 0)).string)
    XCTAssertTrue(try XCTUnwrap(pickup.badgeFrame(at: XCTUnwrap(pickup.pickupTime))).string)
    XCTAssertFalse(try XCTUnwrap(delivery.badgeFrame(at: delivery.releaseTime)).string)
    let arrival = try XCTUnwrap(delivery.badgeFrame(at: delivery.releaseTime + 0.55999))
    XCTAssertEqual(arrival.frame.y, 364 + 145.6 * 0.575, accuracy: 0.01)
    XCTAssertEqual(arrival.width, 41.6, accuracy: 0.01)
    XCTAssertNil(delivery.badgeFrame(at: delivery.releaseTime + 0.56))
    for (key, run) in [
      ("takeoff", Flight.takeoff(center: CGPoint(x: 195, y: 250), W: 390)),
      ("deliver", delivery), ("pickup", pickup),
    ] {
      XCTAssertNil(run.planeFrame(at: run.duration))
      for (a, b) in [(run.plane, f[key]!.plane.frames), (run.badge, f[key]!.badge?.frames ?? [])] {
        XCTAssertEqual(a.count, b.count)
        for (x, z) in zip(a, b) {
          XCTAssertLessThanOrEqual(hypot(x.x - z[0], x.y - z[1]), 1.5)
          XCTAssertEqual(x.degrees, z[2], accuracy: 2)
        }
      }
    }
  }
  func testJournal() throws {
    let now = Date()
    let record = Samples.summarize(Samples.sayings[0])
    var j = Journal(now: now, seed: 0)
    XCTAssertFalse(j.accept(Record(care: true), counted: false, now: now))
    j.post(Record(care: true), raw: "care")
    XCTAssertTrue(j.planes.isEmpty && j.badges.isEmpty)
    XCTAssertTrue(j.accept(record, counted: false, now: now))
    XCTAssertTrue(j.accept(record, counted: true, now: now))
    XCTAssertEqual(j.count, 1)
    for _ in 0..<4 { XCTAssertTrue(j.accept(record, counted: false, now: now)) }
    XCTAssertFalse(j.accept(record, counted: false, now: now))
    j.post(record, raw: "未遮挡的原话")
    let key = j.planes[0].key
    XCTAssertEqual(key.count, 32)
    XCTAssertNil(j.collect(1))
    XCTAssertFalse(j.shouldNotify())
    j.sent(key, id: 17)
    let spec = Catalog.shared.spec("专注深耕奖", tag: "学习")
    j.receive(key, gift: Gift(name: "专注深耕奖", cite: "加油", spec: spec), at: now)
    XCTAssertTrue(j.shouldNotify())
    XCTAssertFalse(j.shouldNotify())
    let b = try XCTUnwrap(j.collect(1))
    XCTAssertEqual(b.raw, "未遮挡的原话")
    XCTAssertEqual(b.cite, "加油")
    XCTAssertEqual(j.toAck, [17])
    XCTAssertNil(j.collect(1))
    j.give(b, entry: 1, now: now)
    j.wear(b.id)
    XCTAssertEqual(try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(j)), j)
    j.refresh(now + 90000)
    XCTAssertEqual(j.count, 0)
    XCTAssertTrue(j.given.isEmpty)
    XCTAssertEqual(j.badges.count, 1)
    var ticket = Ticket()
    let id = ticket.next()
    ticket.next()
    XCTAssertFalse(ticket.valid(id))
  }
}
