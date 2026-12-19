import XCTest

@testable import JiangCore

final class SwitchTests: XCTestCase {
  func testStitcher() {
    var s = Stitcher()
    for t in ["今", "今天", "今天在图书馆", "今天在图书馆看书"] { s.take(t) }
    XCTAssertEqual(s.text, "今天在图书馆看书")
    s.take("")
    s.take("后来")
    s.take("后来下雨了")
    XCTAssertEqual(s.text, "今天在图书馆看书后来下雨了")
    s.take("今天，在图书馆看书，后来下雨了。")  // 最后给出整段时不重复
    XCTAssertEqual(s.text, "今天，在图书馆看书，后来下雨了。")
  }
  func testSettings() throws {
    var s = ModelSettings()
    XCTAssertTrue(s.onDevice)  // 默认声音不出手机
    s.onDevice = false
    s.voice = ModelEndpoint(key: "k")
    XCTAssertEqual(try JSONDecoder().decode(ModelSettings.self, from: JSONEncoder().encode(s)), s)
    // 之前填过语音 Key 的人，更新后继续联网
    let old = #"{"voice":{"base":"","key":"k","model":""},"text":{"base":"","key":"","model":""}}"#
    XCTAssertFalse(try JSONDecoder().decode(ModelSettings.self, from: Data(old.utf8)).onDevice)
  }
}
