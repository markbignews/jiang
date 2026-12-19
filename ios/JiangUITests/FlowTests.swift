import XCTest

final class FlowTests: XCTestCase {
  @MainActor private func capture(_ app: XCUIApplication, _ name: String) {
    let a = XCTAttachment(screenshot: app.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }
  @MainActor func testMotionFrames() {
    let times: [[Double]] = [
      [0, 0.25, 0.5, 0.7, 0.84, 1, 1.3, 1.6, 1.9, 2.2, 2.5, 2.8],
      [0, 0.4, 0.8, 1, 1.2, 1.4, 1.65, 1.9, 2.6, 2.9, 3.3, 4.2],
      [0, 0.8, 1.5, 2.1, 2.4, 2.9, 3.2, 3.4, 3.6, 3.9, 4.2, 4.6],
    ]
    let app = XCUIApplication()
    app.launchArguments = ["-uiTest", "-fresh"]
    app.launchEnvironment["JIANG_FRAMES"] = times.flatMap { $0 }.map { String($0) }.joined(
      separator: ",")
    app.launch()
    continueAfterFailure = false
    let advance = app.coordinate(withNormalizedOffset: CGVector(dx: 0.51, dy: 0.49))
    for (group, key) in ["takeoff", "deliver", "pickup"].enumerated() {
      for (i, t) in times[group].enumerated() {
        if i + group > 0 { advance.tap() }
        Thread.sleep(forTimeInterval: 0.13)
        capture(app, String(format: "%@-%02d-%.2f", key, i, t))
      }
    }
    XCTAssertTrue(app.staticTexts["试错勇气奖"].exists)
  }
  @MainActor func testBundledHandwriting() {
    let app = XCUIApplication()
    app.launchArguments = ["-uiTest", "-fontCheck"]
    app.launch()
    XCTAssertTrue(app.staticTexts["font-loaded"].waitForExistence(timeout: 8))
    XCTAssertTrue(app.staticTexts["glyphs-complete"].exists, app.debugDescription)
    capture(app, "type-specimen")
  }
  @MainActor func testDiaryAndStranger() { runDiary(dark: false) }
  @MainActor func testDarkDiaryAndStranger() { runDiary(dark: true) }

  @MainActor private func runDiary(dark: Bool) {
    let app = XCUIApplication()
    app.launchArguments =
      ["-uiTest", "-fresh", "-paired"] + (dark ? ["-dark"] : [])
    app.launch()
    continueAfterFailure = false
    func tap(_ name: String, _ timeout: Double = 6) {
      let button = app.buttons[name].firstMatch
      XCTAssertTrue(button.waitForExistence(timeout: timeout), name)
      button.tap()
    }
    func capture(_ name: String) {
      self.capture(app, (dark ? "dark-" : "light-") + name)
    }
    XCTAssertTrue(app.buttons["就叫这个"].waitForExistence(timeout: 10))
    capture("01-born")
    tap("就叫这个")
    XCTAssertTrue(app.buttons["mic"].waitForExistence(timeout: 5))
    capture("02-record")
    app.buttons["mic"].press(forDuration: 0.9)
    XCTAssertTrue(app.buttons["改"].waitForExistence(timeout: 5))
    Thread.sleep(forTimeInterval: 1.0)
    capture("04-card")
    Thread.sleep(forTimeInterval: 3.9)
    capture("05-takeoff")
    XCTAssertTrue(app.staticTexts["飞出去了"].waitForExistence(timeout: 9))
    capture("05-sent")
    tap("纸飞机")
    capture("06-plane-flying")
    XCTAssertFalse(app.buttons["收下"].exists)
    tap("返回")
    if !app.buttons["收下"].waitForExistence(timeout: 10) {
      capture("no-arrival")
      XCTFail(app.debugDescription)
    }
    capture("07-plane-landed-popup")
    tap("收下")
    Thread.sleep(forTimeInterval: 0.9)
    capture("08-approaching")
    tap("直接打开")
    Thread.sleep(forTimeInterval: 0.6)
    capture("09-award-delivery")
    XCTAssertTrue(app.buttons["戴上"].waitForExistence(timeout: 13))
    Thread.sleep(forTimeInterval: 0.65)
    capture("10-award")
    tap("戴上")
    XCTAssertTrue(app.staticTexts["1 枚"].waitForExistence(timeout: 4))
    Thread.sleep(forTimeInterval: 1.0)
    capture("11-my-badges")
    tap("badge-1")
    XCTAssertTrue(app.buttons["收好"].waitForExistence(timeout: 4))
    XCTAssertTrue(app.staticTexts["今天在图书馆坐了一天，效率不高但没放弃。"].exists)
    capture("12-badge-detail")
    tap("收好")
    tap("strangers")
    Thread.sleep(forTimeInterval: 0.4)
    capture("13-strangers")
    tap("give-1")
    capture("14-give-sheet")
    app.buttons["giftMic"].press(forDuration: 0.9)
    tap("颁出去")
    Thread.sleep(forTimeInterval: 1.6)
    capture("15-give-send")
    XCTAssertTrue(app.buttons["give-2"].waitForExistence(timeout: 9))
    XCTAssertFalse(app.buttons["give-1"].exists)
    capture("16-strangers-given")
    tap("设置")
    capture("17-settings")
    tap("返回")
    app.terminate()
    app.launchArguments = ["-uiTest"]
    app.launch()
    tap("我的奖项", 10)
    XCTAssertTrue(app.staticTexts["1 枚"].waitForExistence(timeout: 5))
    tap("strangers")
    XCTAssertFalse(app.buttons["give-1"].exists)
  }
  @MainActor func testListeningAndArrival() {
    continueAfterFailure = false
    let app = XCUIApplication()
    for dark in [false, true] {
      app.launchArguments = ["-uiTest", "-fresh", "-listening"] + (dark ? ["-dark"] : [])
      app.launch()
      XCTAssertTrue(app.staticTexts["在听"].waitForExistence(timeout: 6))
      capture(app, (dark ? "dark-" : "light-") + "03-listening")
      app.terminate()
    }
    app.launchArguments = ["-uiTest", "-fresh", "-arrived"]
    app.launch()
    XCTAssertTrue(app.buttons["稍后"].waitForExistence(timeout: 6))

    app.buttons["稍后"].tap()
    XCTAssertTrue(app.buttons["稍后"].waitForNonExistence(timeout: 2))
    app.terminate()
    app.launchArguments = ["-uiTest"]
    app.launch()
    XCTAssertTrue(app.buttons["纸飞机"].waitForExistence(timeout: 6))
    capture(app, "after-relaunch")
    XCTAssertTrue(app.buttons["稍后"].waitForNonExistence(timeout: 2))
    app.buttons["纸飞机"].tap()
    XCTAssertTrue(app.buttons["收下"].waitForExistence(timeout: 3))
    app.buttons["收下"].tap()
    XCTAssertFalse(app.buttons["直接打开"].exists)
    XCTAssertTrue(app.buttons["戴上"].waitForExistence(timeout: 10))
  }

  @MainActor func testSmallScreenOfflineAndEdit() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-uiTest", "-fresh", "-offline", "-small"]
    app.launch()
    XCTAssertTrue(app.buttons["就叫这个"].waitForExistence(timeout: 6))
    app.buttons["就叫这个"].tap()
    XCTAssertTrue(app.buttons["mic"].waitForExistence(timeout: 5))
    capture(app, "small-record")
    app.buttons["mic"].tap()
    XCTAssertTrue(app.buttons["再试一次"].waitForExistence(timeout: 4))
    XCTAssertFalse(app.buttons["先用示例"].exists)
    app.buttons["填 API Key"].tap()
    XCTAssertTrue(app.buttons["存好并试一下"].waitForExistence(timeout: 4))
    capture(app, "small-models")
    app.terminate()
    app.launchArguments = ["-uiTest", "-small"]
    app.launch()
    XCTAssertTrue(app.buttons["mic"].waitForExistence(timeout: 6))
    app.buttons["mic"].tap()
    XCTAssertTrue(app.staticTexts["再按久一点"].waitForExistence(timeout: 3))
    app.buttons["mic"].press(forDuration: 0.8)
    XCTAssertTrue(app.buttons["改"].waitForExistence(timeout: 4))
    app.buttons["改"].tap()
    XCTAssertTrue(app.buttons["好了"].waitForExistence(timeout: 3))
    // 不点输入框，直接就能打字
    let focused = app.descendants(matching: .any).matching(
      NSPredicate(format: "hasKeyboardFocus == true")
    ).firstMatch
    XCTAssertTrue(focused.waitForExistence(timeout: 3))
    focused.typeText("，真的")
    XCTAssertTrue(app.buttons["好了"].isHittable)
    app.buttons["好了"].tap()
    XCTAssertTrue(app.staticTexts["飞出去了"].waitForExistence(timeout: 15))
  }

  @MainActor func testLargeText() {
    let app = XCUIApplication()
    app.launchArguments = [
      "-uiTest", "-fresh", "-UIPreferredContentSizeCategoryName",
      "UICTContentSizeCategoryAccessibilityXXXL",
    ]
    app.launch()
    XCTAssertTrue(app.buttons["就叫这个"].waitForExistence(timeout: 6))
    capture(app, "large-born")
    app.buttons["就叫这个"].tap()
    XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 5))
    capture(app, "large-record")
    app.buttons["strangers"].tap()
    capture(app, "large-strangers")
  }

  @MainActor func testConnectedMedalOpensOnce() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-uiTest", "-fresh", "-arrived", "-connected"]
    app.launch()
    XCTAssertTrue(app.buttons["收下"].waitForExistence(timeout: 8))
    let start = ContinuousClock.now
    app.buttons["收下"].tap()
    let manual = app.buttons["直接打开"]
    XCTAssertTrue(manual.exists)
    XCTAssertTrue(manual.waitForNonExistence(timeout: 5))
    XCTAssertGreaterThanOrEqual(ContinuousClock.now - start, .milliseconds(1500))
    XCTAssertTrue(app.buttons["戴上"].waitForExistence(timeout: 12))
    app.buttons["戴上"].tap()
    XCTAssertTrue(app.staticTexts["1 枚"].waitForExistence(timeout: 4))
    app.buttons["纸飞机"].tap()
    XCTAssertTrue(app.staticTexts["还没有纸飞机"].waitForExistence(timeout: 4))
  }

  @MainActor func testChooseBetweenTwoMedals() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-uiTest", "-fresh", "-arrived", "-twoMedals"]
    app.launch()
    XCTAssertTrue(app.buttons["收下"].waitForExistence(timeout: 8))
    app.buttons["收下"].tap()
    XCTAssertTrue(app.staticTexts["放进哪一块"].waitForExistence(timeout: 3))
    XCTAssertTrue(app.buttons["全息版"].exists && app.buttons["小方块版"].exists)
    capture(app, "choose-medal")
    Thread.sleep(forTimeInterval: 2.5)
    XCTAssertTrue(app.buttons["全息版"].exists)  // 没选之前不能自己打开
    app.buttons["全息版"].tap()
    XCTAssertTrue(app.buttons["戴上"].waitForExistence(timeout: 12))
  }

  @MainActor func testApproachAcrossBackground() {
    continueAfterFailure = false
    let app = XCUIApplication()
    app.launchArguments = ["-uiTest", "-fresh", "-arrived", "-paired"]
    app.launch()
    XCTAssertTrue(app.buttons["收下"].waitForExistence(timeout: 8))
    app.buttons["收下"].tap()
    app.buttons["返回"].tap()
    app.buttons["纸飞机"].tap()
    app.buttons["收下"].tap()
    XCTAssertTrue(app.buttons["直接打开"].waitForExistence(timeout: 3))
    XCUIDevice.shared.press(.home)
    Thread.sleep(forTimeInterval: 3.3)
    app.activate()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    // Wait for the system app-switch animation before sending the first touch.
    Thread.sleep(forTimeInterval: 1)
    XCTAssertTrue(app.buttons["直接打开"].isHittable)
    app.buttons["直接打开"].tap()
    if !app.buttons["戴上"].waitForExistence(timeout: 15) {
      capture(app, "no-award")
      XCTFail(app.debugDescription)
    }
    app.buttons["戴上"].tap()
    XCTAssertTrue(app.staticTexts["1 枚"].waitForExistence(timeout: 5))
    app.buttons["纸飞机"].tap()
    XCTAssertTrue(app.staticTexts["还没有纸飞机"].waitForExistence(timeout: 4))
    app.terminate()
    app.launchArguments = ["-uiTest"]
    app.launch()
    XCTAssertTrue(app.buttons["我的奖项"].waitForExistence(timeout: 8))
    app.buttons["我的奖项"].tap()
    XCTAssertTrue(app.staticTexts["1 枚"].waitForExistence(timeout: 5))
  }
  @MainActor func testSettingsAndRename() {
    let app = XCUIApplication()
    app.launchArguments = ["-uiTest", "-fresh"]
    app.launch()
    XCTAssertTrue(app.buttons["就叫这个"].waitForExistence(timeout: 10))
    XCTAssertTrue(app.buttons["cat-2"].isSelected)
    app.buttons["cat-1"].tap()
    XCTAssertTrue(app.buttons["cat-1"].isSelected)
    capture(app, "cat-chosen")
    app.buttons["就叫这个"].tap()
    XCTAssertTrue(app.buttons["设置"].waitForExistence(timeout: 5))
    app.buttons["设置"].tap()
    app.buttons["深色"].tap()
    app.buttons["从头开始"].tap()
    app.buttons["取消"].tap()
    XCTAssertTrue(app.buttons["浅色"].exists)
    app.buttons["跟随系统"].tap()
    app.buttons["返回"].tap()
    app.buttons["我的奖项"].tap()
    app.buttons["改名"].tap()
    XCTAssertTrue(app.staticTexts["它叫什么"].waitForExistence(timeout: 4))
    app.buttons["关闭"].tap()
    XCTAssertTrue(app.staticTexts["0 枚"].exists)
  }
}
