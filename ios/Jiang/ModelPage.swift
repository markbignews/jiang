// 设置 → 模型：语音输入和分析各接一个 OpenAI 格式的模型。
// 填了 Key 的那一项由手机直接调用，没填的走自己的后端。Key 只存钥匙串，不进日记文件，也不写日志。
import JiangCore
import Security
import SwiftUI

extension ModelSettings {
  private static let query: [String: Any] = [
    kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "jiang.models",
    kSecAttrAccount as String: "openai",
  ]
  static func read() -> ModelSettings {
    var q = query
    q[kSecReturnData as String] = true
    var result: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess,
      let data = result as? Data
    else { return ModelSettings() }
    return (try? JSONDecoder().decode(Self.self, from: data)) ?? ModelSettings()
  }
  func save() throws {
    if self == ModelSettings() {
      let status = SecItemDelete(Self.query as CFDictionary)
      guard status == errSecSuccess || status == errSecItemNotFound else { throw Problem.other }
      return
    }
    let attributes: [String: Any] = [
      kSecValueData as String: try JSONEncoder().encode(self),
      kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
    ]
    var status = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(Self.query.merging(attributes) { $1 } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw Problem.other }
  }
}

extension Diary {
  private func server() throws -> API {
    guard let api else { throw Problem.off }
    return api
  }
  /// 开始录音，同时把声音送去识别，认出来的字马上显示
  func startLive(_ target: VoiceTarget, id: Int) throws {
    let show: @Sendable (String) -> Void = { [weak self] text in
      Task { @MainActor [weak self] in
        guard let self, self.ticket.valid(id), self.voice == target else { return }
        self.sample = text
        if target == .gift { self.draft.words = String((self.prefix + text).prefix(120)) }
      }
    }
    let l: any Hearing
    if models.onDevice {
      l = try PhoneHearing(onText: show)
    } else {
      l = direct.live(models.voice, onText: show)
    }
    do { try microphone.start { l.feed($0) } } catch {
      l.cancel()
      throw error
    }
    live = l
  }
  /// 录音转文字
  func hear(_ wav: Data) async throws -> String {
    if let live {
      defer { if self.live === live { self.live = nil } }
      do {
        try Wav.validate(wav)
        return try await live.finish()
      } catch let e as Problem where [.quiet, .key, .path, .long].contains(e) {
        live.cancel()
        throw e
      } catch {
        guard !models.onDevice else { throw error }  // 选了手机识别就绝不联网
        // 中途断了，用整段录音再来一次
        live.cancel()
        try Task.checkCancellation()
      }
    }
    guard !models.onDevice else { throw Problem.other }
    if models.voice.ready { return try await direct.transcribe(wav, with: models.voice) }
    return try await server().transcribe(wav)
  }
  /// 概括、分类、奖项名、图案
  func understand(_ text: String) async throws -> Record {
    if models.text.ready { return try await direct.record(text, with: models.text) }
    return try await server().record(text)
  }
  /// 整理颁奖词
  func tidy(_ text: String) async throws -> String {
    if models.text.ready { return try await direct.polish(text, with: models.text) }
    return try await server().polish(text)
  }
  func pickIcon(_ name: String, text: String, avoid: [String]) async throws -> String? {
    if models.text.ready {
      return try await direct.icon(name, text: text, avoid: avoid, with: models.text)
    }
    return try await server().icon(name, text: text, avoid: avoid)
  }
  /// 设置里的开关，点了马上生效
  func hearOnDevice(_ on: Bool) {
    guard models.onDevice != on else { return }
    var new = models
    new.onDevice = on
    Task {
      do { try await saveModels(new) } catch {
        notify(Problem.other.message)
        return
      }
      // 联网但 Key 和后端都没有：直接带去填
      if !on, mode == .offline, !models.voice.ready, panel == .settings { panel = .models }
    }
  }
  func saveModels(_ new: ModelSettings) async throws {
    if !testing { try new.save() }
    models = new
    await connect()
  }
}

struct ModelPage: View {
  @Environment(Diary.self) var m
  @State private var draft = ModelSettings()
  @State private var voiceResult = ""
  @State private var textResult = ""
  @State private var busy = false

  var body: some View {
    Fit(alignment: .topLeading) {
      VStack(alignment: .leading, spacing: 18) {
        LabelButton("返回") { m.dismiss() }.padding(.leading, 22).padding(.top, 16)
        VStack(alignment: .leading, spacing: 12) {
          Text("模型").script(28)
          Rule()
          section("语音输入", $draft.voice, ModelSettings.voiceModel(draft.voice.base), voiceResult, seed: 2)
          Rule()
          section("分析", $draft.text, ModelSettings.textModel(draft.text.base), textResult, seed: 5)
          LabelButton(busy ? "正在试" : "存好并试一下", primary: true) { save() }
            .disabled(busy).frame(maxWidth: .infinity).padding(.vertical, 14)
        }.padding(.horizontal, 34).padding(.bottom, 30)
      }
    }
    .onAppear { draft = m.models }
  }

  private func section(
    _ title: String, _ ep: Binding<ModelEndpoint>, _ model: String, _ result: String, seed: Int
  ) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      HStack {
        Text(title)
        Spacer()
        Text(result).script(15)
      }
      field(TextField(ModelEndpoint.openAI, text: ep.base).keyboardType(.URL), title + "地址", seed)
      field(SecureField("API Key", text: ep.key), title + " API Key", seed + 1)
      field(TextField(model, text: ep.model), title + "模型名", seed + 2)
    }
  }
  private func field(_ input: some View, _ label: String, _ seed: Int) -> some View {
    input.script(16).textInputAutocapitalization(.never).autocorrectionDisabled()
      .padding(.horizontal, 14).frame(minHeight: 46).ink(.box, Double(seed)).accessibilityLabel(label)
  }

  private func save() {
    let new = draft.cleaned
    for ep in [new.voice, new.text] where ep.ready && !ep.safe {
      m.notify("地址要以 https:// 开头")
      return
    }
    busy = true
    voiceResult = ""
    textResult = ""
    Task {
      defer { busy = false }
      do { try await m.saveModels(new) } catch {
        m.notify(Problem.other.message)
        return
      }
      draft = new
      voiceResult = new.onDevice ? "没填，用手机识别" : "没填，用后端"
      textResult = "没填，用后端"
      if new.voice.ready {
        voiceResult = "正在试"
        voiceResult = await outcome { try await m.direct.test(voice: new.voice) }
        if voiceResult == "能用", new.voice.live { voiceResult = "能用，边说边出字" }
      }
      if new.text.ready {
        textResult = "正在试"
        textResult = await outcome { try await m.direct.test(text: new.text) }
      }
    }
  }
  private func outcome(_ work: () async throws -> Void) async -> String {
    do {
      try await work()
      return "能用"
    } catch Problem.key { return "Key 不对" } catch Problem.path {
      return "地址或模型名不对"
    } catch { return (error as? Problem ?? .other).message }
  }
}
