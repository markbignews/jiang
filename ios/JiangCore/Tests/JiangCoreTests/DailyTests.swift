import XCTest

@testable import JiangCore

final class DailyTests: XCTestCase {
  func testFiveADay() {
    let now = Date()
    var book = Journal(now: now)
    let r = Record(line: "今天看书", tag: "学习")
    for left in [4, 3, 2, 1, 0] {
      XCTAssertTrue(book.accept(r, counted: false, now: now))
      XCTAssertEqual(book.left, left)
    }
    XCTAssertFalse(book.accept(r, counted: false, now: now))
    XCTAssertTrue(book.accept(r, counted: true, now: now))  // 改刚才那句不另算
    let spec = Catalog.shared.spec("小事奖", tag: "小事")
    for id in [-1, 7] {
      book.give(Award(id: id, tag: "小事", name: "小事奖", spec: spec, at: now), entry: id, now: now)
    }
    XCTAssertEqual(book.left, 2)  // 5 句用完，颁给两个人多两句
    book.restoreDay()
    XCTAssertEqual(book.left, 6)
    XCTAssertEqual(Array(book.given.keys), [7])  // 真的颁过的还算颁过
    XCTAssertTrue(book.accept(r, counted: false, now: now))
    book.refresh(now.addingTimeInterval(86_400))
    XCTAssertEqual(book.left, 5)
  }
  func testChooseCat() {
    var book = Journal(seed: 2)
    book.choose(cat: 9)
    XCTAssertEqual(book.seed, 9)
    book.choose(cat: 27)  // 没有这只
    book.choose(cat: 3)  // 不在可选的 9 只里
    XCTAssertEqual(book.seed, 9)
    book.name = "小猫"
    book.choose(cat: 1)  // 起名后不能换
    XCTAssertEqual(book.seed, 9)
  }
  func testCatNames() {
    XCTAssertEqual(CatNames.all.count, 27)
    XCTAssertEqual(Set(CatNames.all).count, 27)
    XCTAssertTrue(CatNames.all.allSatisfy { (1...8).contains($0.count) })
    XCTAssertEqual(CatNames.of(27), "小猫")
    XCTAssertEqual(Set(CatNames.choices).count, 9)
    XCTAssertTrue(CatNames.choices.contains(Journal().seed))
  }
  /// 演示的颁奖词跟着原话走；没有就空着；真的寄送不带 AI 写的话
  func testDemoCitation() {
    let now = Date()
    for cite in ["灯一亮，心里也亮了。", nil] {
      var book = Journal(now: now)
      let r = Record(line: "今天修好了灯", tag: "生活", cite: cite)
      book.post(r, raw: "修好了灯", example: true, now: now)
      book.deliverExamples(at: now.addingTimeInterval(9))
      XCTAssertEqual(book.planes[0].award?.cite, cite ?? "")
      book.post(r, raw: "修好了灯", now: now)
      XCTAssertNil(book.planes.first { !$0.example }?.cite)
    }
    XCTAssertEqual(Words.checkRecord(["line": "修灯", "cite": " 灯亮了。 "]).cite, "灯亮了。")
    XCTAssertNil(Words.checkRecord(["line": "修灯", "cite": ""]).cite)
    XCTAssertNil(Words.checkRecord(["line": "修灯", "cite": String(repeating: "长", count: 61)]).cite)
  }
  func testDemoStrangers() {
    let all = Entry.examples
    XCTAssertEqual(all.count, 20)
    XCTAssertEqual(Set(all.map(\.id)).count, 20)
    XCTAssertEqual(Set(all.map(\.seed)).count, 20)  // 每只猫都不一样
    for e in all {
      XCTAssertTrue(e.id < 0 && (0..<27).contains(e.seed), e.line)
      XCTAssertTrue(e.line.hasPrefix("今天") && e.line.count <= 40, e.line)
      XCTAssertFalse(Catalog.shared.choices(e.tag).isEmpty, e.tag)
      XCTAssertEqual(Words.neutral(e.line + e.raw), e.line + e.raw)
    }
  }
}
