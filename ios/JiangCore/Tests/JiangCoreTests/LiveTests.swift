import XCTest

@testable import JiangCore

final class LiveTests: XCTestCase {
  private let prefix = "conversation.item.input_audio_transcription."
  private func ep(_ base: String, _ model: String) -> ModelEndpoint {
    ModelEndpoint(base: base, key: "k", model: model)
  }
  func testAddress() {
    let ali = ep("https://dashscope.aliyuncs.com/compatible-mode/v1", "")
      .cleaned(model: ModelSettings.voiceModel("https://dashscope.aliyuncs.com/compatible-mode/v1"))
    XCTAssertTrue(ali.live)
    XCTAssertEqual(
      Dialect(ali.base).url(ali)?.absoluteString,
      "wss://dashscope.aliyuncs.com/api-ws/v1/realtime?model=qwen3-asr-flash-realtime")
    let open = ep("", "").cleaned(model: ModelSettings.voiceModel(""))
    XCTAssertTrue(open.live)
    XCTAssertEqual(
      Dialect(open.base).url(open)?.absoluteString,
      "wss://api.openai.com/v1/realtime?intent=transcription")
    XCTAssertEqual(
      ep("wss://a.cn/v1/realtime?model=x", "m").cleaned(model: "").base, "https://a.cn/v1")
    XCTAssertFalse(ep(ModelEndpoint.openAI, "gpt-transcribe").live)
    XCTAssertEqual(Dialect("https://aliyuncs.com.evil.cn/v1"), .openAI)
    XCTAssertNil(Dialect.openAI.url(ep("http://a.cn/v1", "m")))
  }
  func testOpenAI() throws {
    var t = Transcript(.openAI)
    for part in ["今天", "很好"] {
      XCTAssertFalse(try t.take(["type": prefix + "delta", "item_id": "a", "delta": part]))
    }
    XCTAssertEqual(t.text, "今天很好")
    XCTAssertTrue(
      try t.take(["type": prefix + "completed", "item_id": "a", "transcript": "今天很好。"]))
    XCTAssertEqual(t.text, "今天很好。")
  }
  func testAliyun() throws {
    var t = Transcript(.aliyun)
    _ = try t.take(["type": prefix + "text", "item_id": "a", "text": "今天", "stash": "天汽"])
    XCTAssertEqual(t.text, "今天天汽")
    XCTAssertFalse(
      try t.take(["type": prefix + "completed", "item_id": "a", "transcript": "今天天气不错，"]))
    _ = try t.take(["type": prefix + "text", "item_id": "b", "text": "", "stash": "出去走走"])
    XCTAssertEqual(t.text, "今天天气不错，出去走走")
    XCTAssertTrue(try t.take(["type": "session.finished"]))
  }
  func testErrors() {
    XCTAssertEqual(Transcript.problem(["code": "invalid_api_key"]), .key)
    XCTAssertEqual(Transcript.problem(["code": "insufficient_quota"]), .busy)
    XCTAssertEqual(
      Transcript.problem(["code": "invalid_value", "param": "session.audio.input.transcription.model"]),
      .path)
    var t = Transcript(.openAI)
    XCTAssertThrowsError(try t.take(["type": "error"]))
  }
  func testAudio() throws {
    let pcm = Wav.body(Models.tone)
    XCTAssertEqual(pcm.count, 32000)
    XCTAssertNoThrow(try Wav.validate(Wav.wrap(pcm)))
    var whole = Upsampler(), split = Upsampler()
    let a = whole.push(pcm)
    let b = split.push(Data(pcm[0..<6402])) + split.push(Data(pcm[6402...]))
    XCTAssertEqual(a, b)
    XCTAssertEqual(a.count, 48000, accuracy: 6)
  }
}
