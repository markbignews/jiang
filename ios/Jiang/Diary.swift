import AVFoundation
import JiangCore
import Observation
import SwiftUI

struct GiftDraft {
  var friend: Entry
  var choice: String, custom = "", words = "", salt = 0, seen = [String]()
  var icon: String?
  var title: String { choice.isEmpty ? custom.trimmed : choice }
  var spec: BadgeSpec {
    library.spec(
      title.isEmpty ? "奖" : title, tag: friend.tag, salt: salt,
      icon: icon ?? (salt == 0 && title == friend.name ? friend.icon : nil))
  }
  init(_ friend: Entry) {
    self.friend = friend
    choice = friend.choices.first ?? ""
  }
  mutating func resetIcon() {
    salt = 0
    icon = nil
    seen = []
  }
}
extension String {
  var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
enum Page { case record, strangers, shelf }
enum Panel: Equatable {
  case settings, models, unpair, reset, rename, offline, planes, arrived
  case near(Int)
  case award(Award, Bool)
  case give
  case send(Award)
}
enum Stage: Equatable { case idle, listening, reading, summarizing, card, editing, fold, sent }
enum Mode {
  case offline, live
  #if DEBUG
    case uiTest  // 只有带 -uiTest 启动才会进入，用假数据跑界面测试
  #endif
}
enum VoiceTarget { case note, gift }

@MainActor @Observable final class Diary {
  var book: Journal { didSet { save() } }
  var page = Page.record
  var home = Page.record
  var active = false
  var generation = 0
  var nextSync = Date.distantPast
  var syncTask: Task<Void, Never>?
  let medal = MedalLink()
  #if DEBUG
    var simulatedPair = false
  #endif
  var feed = [Entry]()
  var batch = [Entry]()
  var skipped = Set<Int>()
  var persisted = false
  var panel: Panel? { didSet { if panel == nil { fill() } } }
  var stage = Stage.idle
  var mode = Mode.offline
  var name = ""
  var raw = ""
  var edit = ""
  var status = "按住说话"
  var toast = ""
  var catMood = ""
  var card: Record?
  var cardDate = Date()
  #if DEBUG
    var sampleTime: Double?
  #else
    var sampleTime: Double? { nil }
  #endif
  var hold = 4.0
  var draft = GiftDraft(.blank)
  var busy = false
  var arriving = false
  var retrying = false
  var naming = false
  var still = false
  var happyEntry: Int?
  var share: UIImage?
  var appearance = UserDefaults.standard.string(forKey: "paper") ?? "跟随系统" {
    didSet {
      if persist && file.lastPathComponent == "journal.json" {
        UserDefaults.standard.set(appearance, forKey: "paper")
      }
    }
  }
  /// 演示：陌生人和飞回来的颁奖用准备好的内容，录音和标题照常是真的。见 setDemo
  var demo = false
  var color: ColorScheme? { appearance == "深色" ? .dark : appearance == "浅色" ? .light : nil }
  var voice: VoiceTarget?
  var level = 0.0
  var started = Date()
  var sample = ""
  var prefix = ""
  #if DEBUG
    private var index = 0
    private var citationIndex = 0
  #endif
  private var alreadyCounted = false
  private var back: Panel?
  var ticket = Ticket()
  private var reaction: Task<Void, Never>?
  private var notice: Task<Void, Never>?
  private var processing: Task<Void, Never>?
  private var timer: Task<Void, Never>?
  private var meter: Task<Void, Never>?
  /// 麦克风真的开了。按下后要等零点几秒
  private(set) var hearing = false
  @ObservationIgnored private let bump = UIImpactFeedbackGenerator(style: .medium)
  let api: API?
  /// 用户自己填的模型，见 ModelPage.swift
  var models = ModelSettings()
  let direct = Models()
  var live: (any Hearing)?
  let file: URL
  private var canWrite = true
  let persist: Bool
  let microphone: any Recorder
  let now: () -> Date
  init(
    persist: Bool = true, now: @escaping () -> Date = Date.init, recorder: (any Recorder)? = nil,
    server: API? = nil
  ) {
    self.persist = persist
    self.now = now
    microphone = recorder ?? Microphone()
    let root = URL.applicationSupportDirectory
    var leaf = "journal.json"
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-uiTest") { leaf = "ui-test.json" }
    #endif
    file = root.appendingPathComponent(leaf)
    if let server {
      api = server
    } else if let url = Bundle.main.object(forInfoDictionaryKey: "JiangServer") as? String,
      let base = URL(string: url), base.host != nil
    {
      api = API(base)
    } else {
      api = nil
    }
    var saved: Journal?
    if persist && FileManager.default.fileExists(atPath: file.path) {
      do {
        let data = try Data(contentsOf: file)
        let decoded = try Journal.restore(data)
        saved = decoded
      } catch {
        // Preserve a newer or damaged journal before creating another one.
        let backup = root.appendingPathComponent("unreadable-" + UUID().uuidString + ".json")
        do { try FileManager.default.moveItem(at: file, to: backup) } catch { canWrite = false }
      }
    }
    book = saved ?? Journal(now: now())
    #if DEBUG
      if ProcessInfo.processInfo.arguments.contains("-uiTest") {
        if ProcessInfo.processInfo.arguments.contains("-fresh") {
          book = Journal(now: now(), seed: 2)
        }
        let args = ProcessInfo.processInfo.arguments
        appearance = args.contains("-dark") ? "深色" : "浅色"
        if args.contains("-arrived") {
          book = Journal(now: now(), seed: 2)
          book.name = "豆包"
          book.post(Samples.summarize(Samples.sayings[0]), raw: Samples.sayings[0], example: true)
          sampleAward()
        }
        simulatedPair = args.contains("-paired")
        if args.contains("-connected") { medal.simulateConnection() }
        if args.contains("-twoMedals") { medal.simulateConnection(two: true) }
        mode = args.contains("-offline") ? .offline : .uiTest
      }
    #endif
    book.refresh(now())
    medal.shelf = { [weak self] in
      guard let self else { return nil }
      let list = BadgeCase.shelf(self.book.badges, worn: { $0.worn })
      guard !list.isEmpty else { return nil }
      let key = list.map {
        [$0.spec.shape, $0.spec.fill, $0.spec.band, $0.spec.deco, $0.spec.icon].joined(separator: "|")
      }.joined(separator: "\n")
      return (key, { kind in
        try list.map { try BadgeFrame.jpeg(Medal(spec: $0.spec, width: 192, fixedHalo: true), on: kind) }
      })
    }
    if !testing {
      models = .read()
      demo = UserDefaults.standard.bool(forKey: "demo")
      if !demo { book.dropExamples() }
    }
    fill()
    if persist { save() }
  }
  private func save() {
    guard persist, canWrite else { return }
    do {
      try FileManager.default.createDirectory(
        at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try JSONEncoder().encode(book).write(
        to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      persisted = true
    } catch {
      persisted = false
      notify(Problem.other.message)
    }
  }
  func notify(_ text: String) {
    notice?.cancel()
    toast = text
    UIAccessibility.post(notification: .announcement, argument: text)
    notice = Task {
      try? await Task.sleep(for: .seconds(3.6))
      if !Task.isCancelled { toast = "" }
    }
  }
  func react(_ mood: String, _ seconds: Double) {
    reaction?.cancel()
    catMood = mood
    reaction = Task {
      try? await Task.sleep(for: .seconds(seconds))
      if !Task.isCancelled { catMood = "" }
    }
  }
  func connect() async {
    #if DEBUG
      if file.lastPathComponent == "ui-test.json" { return }
    #endif
    let hears = models.onDevice || models.voice.ready
    if hears && models.text.ready {
      mode = .live
      return
    }
    var h: API.Health?
    if let api { h = try? await api.health() }
    let canHear = hears || h?.voice == true
    let canThink = models.text.ready || h?.ready == true
    mode = canHear && canThink ? .live : .offline
  }
  func retry() async {
    guard !retrying else { return }
    retrying = true
    await connect()
    retrying = false
    guard panel == .offline else { return }
    if mode == .live { panel = back } else { notify("还是连不上") }
  }
  #if DEBUG
    func sampleAward() {
      guard let p = book.planes.first else { return }
      let title = "专注深耕奖"
      book.receive(
        p.key,
        gift: Gift(name: title, cite: Samples.citations[0], spec: library.spec(title, tag: "学习")),
        at: now())
    }
  #endif
  func tick() {
    poll()
    let date = now()
    if demo || scripted,
      book.planes.contains(where: {
        $0.example && $0.award == nil && ($0.demoDue ?? .distantFuture) <= date
      })
    {
      book.deliverExamples(at: date)
    }
    if !Calendar.current.isDate(date, inSameDayAs: book.day) {
      book.refresh(date)
      fill()
    }
    guard !book.name.isEmpty, panel == nil, stage == .idle || stage == .sent,
      voice == nil, !arriving, share == nil, let p = book.planes.first, p.award != nil, !p.told
    else { return }
    if book.shouldNotify() { panel = .arrived }
  }
  func nameCat() {
    guard !naming else { return }
    let newName = String(name.trimmed.prefix(8))
    if panel == .rename {
      book.name = newName.isEmpty ? CatNames.of(book.seed) : newName
      name = ""
      panel = nil
      return
    }
    naming = true
    timer = Task {
      if !still { try? await Task.sleep(for: .seconds(1.15)) }
      guard !Task.isCancelled else { return }
      book.name = newName.isEmpty ? CatNames.of(book.seed) : newName
      name = ""
      naming = false
      nextSync = .distantPast
      poll()
    }
  }
  func clear() {
    guard clearIdentity() else { return }
    cancelWork()
    notice?.cancel()
    reaction?.cancel()
    catMood = ""
    toast = ""
    stage = .idle
    status = "按住说话"
    name = ""
    raw = ""
    edit = ""
    card = nil
    book = Journal(now: now())
    Task { await medal.removeAll() }
    page = .record
    home = .record
    panel = nil
    draft = GiftDraft(.blank)
    happyEntry = nil
    #if DEBUG
      index = 0
      citationIndex = 0
    #endif
  }
  func cancelWork() {
    ticket.next()
    processing?.cancel()
    timer?.cancel()
    meter?.cancel()
    live?.cancel()
    live = nil
    if voice != nil {
      microphone.discard()
      voice = nil
    }
    hearing = false
    busy = false
    level = 0
  }
  func depart() {
    if stage == .card { post(animated: false) }
    cancelWork()
    if stage != .sent {
      stage = .idle
      status = "按住说话"
    }
    card = nil
    raw = ""
    edit = ""
    catMood = ""
    reaction?.cancel()
  }
  func navigate(_ p: Page) {
    if p != page {
      depart()
      page = p
    }
    if p != .shelf { home = p }
    panel = nil
  }
  func present(_ next: Panel) {
    depart()
    panel = next
    if next == .rename { name = book.name }
  }
  func dismiss() {
    if panel == .unpair || panel == .models {
      panel = .settings
      return
    }
    if panel == .offline {
      panel = back
      return
    }
    cancelWork()
    panel = nil
    draft = GiftDraft(.blank)
  }
  func approach(_ id: Int) {
    #if DEBUG
      if simulatedPair { panel = .near(id); return }
    #endif
    guard medal.state != .none else {
      collect(id)
      return
    }
    panel = .near(id)
  }
  func collect(_ id: Int) {
    guard let award = book.collect(id) else { return }
    medal.badgesChanged()
    panel = .award(award, true)
    nextSync = .distantPast
    poll()
  }
  func finishAward(_ a: Award, fresh: Bool) {
    if fresh {
      book.wear(a.id)
      medal.badgesChanged()
      navigate(.shelf)
      react("happy", 1.7)
    }
    panel = nil
  }
  func beginEdit() {
    guard stage == .card else { return }
    timer?.cancel()
    edit = raw
    stage = .editing
    alreadyCounted = true
  }
  func finishEdit() {
    let value = edit.trimmed
    if value.isEmpty {
      stage = .idle
      status = "按住说话"
      card = nil
      raw = ""
      return
    }
    if alreadyCounted && card != nil && value == raw {
      displayCard(seconds: 1.8)
      return
    }
    let id = ticket.next()
    stage = .summarizing
    card = nil
    raw = value
    processing = Task { await summarize(value, id: id, counted: alreadyCounted) }
  }
  func summarize(_ text: String, id: Int, counted: Bool) async {
    guard ticket.valid(id) else { return }
    stage = .summarizing
    raw = text
    do {
      let result: Record
      #if DEBUG
        if mode == .uiTest {
          try await Task.sleep(for: .milliseconds(380))
          result = Samples.summarize(text)
        } else {
          result = try await understand(text)
        }
      #else
        result = try await understand(text)
      #endif
      guard ticket.valid(id) else { return }
      if result.care == true {
        raw = ""
        edit = ""
        card = nil
        stage = .idle
        status = "先找一个信任的人说说话吧"
        return
      }
      guard let line = result.line, !line.isEmpty else { throw Problem.quiet }
      guard book.accept(result, counted: counted, now: now()) else {
        stage = .idle
        return
      }
      card = result
      displayCard(seconds: 4)
      UIImpactFeedbackGenerator(style: .light).impactOccurred()
    } catch {
      guard ticket.valid(id) else { return }
      edit = String(text.prefix(800))
      alreadyCounted = counted
      stage = .editing
      notify((error as? Problem ?? .other).message)
    }
  }
  func displayCard(seconds: Double) {
    stage = .card
    status = "听到了"
    hold = seconds
    cardDate = now()
    react("happy", 1.5)
    timer?.cancel()
    timer = Task {
      try? await Task.sleep(for: .seconds(seconds))
      guard !Task.isCancelled, stage == .card else { return }
      post(animated: !still)
    }
  }
  func post(animated: Bool) {
    guard stage == .card, let card else { return }
    book.post(card, raw: raw, example: demo || scripted, now: now())
    nextSync = .distantPast
    poll()
    raw = ""
    edit = ""
    status = "按住说话"
    stage = animated ? .fold : .sent
    if animated {
      cardDate = now()
      status = ""
      timer = Task {
        do {
          try await Task.sleep(for: .milliseconds(850))
          guard stage == .fold else { return }
          react("catch", 2.2)
          UIImpactFeedbackGenerator(style: .light).impactOccurred()
          try await Task.sleep(for: .milliseconds(1750))
          arriving = true
          defer { arriving = false }
          try await Task.sleep(for: .milliseconds(250))
          arriving = false
          try await Task.sleep(for: .milliseconds(100))
          if stage == .fold {
            stage = .sent
            status = "按住说话"
          }
        } catch {}
      }
    }
  }
  func give(_ friend: Entry) {
    guard book.given[friend.id] == nil else { return }
    present(.give)
    draft = GiftDraft(friend)
  }
  func redraw() {
    guard !busy, voice == nil, !draft.title.isEmpty else { return }
    let title = draft.title
    draft.seen.append(draft.spec.icon)
    draft.salt += 1
    draft.icon = nil
    guard mode == .live else { return }
    busy = true
    let id = ticket.next()
    processing = Task {
      do {
        let icon = try await pickIcon(title, text: draft.words.trimmed, avoid: draft.seen)
        if ticket.valid(id), draft.title == title { draft.icon = icon }
      } catch { if ticket.valid(id) { notify((error as? Problem ?? .other).message) } }
      if ticket.valid(id) { busy = false }
    }
  }
  func send() {
    guard panel == .give, !busy, voice == nil, !draft.words.trimmed.isEmpty, !draft.title.isEmpty
    else { return }
    let friend = draft.friend
    let a = Award(id: friend.id, tag: friend.tag, name: draft.title, spec: draft.spec, at: now())
    let request = ticket.next()
    let gift = Gift(name: a.name, cite: draft.words.trimmed, spec: a.spec)
    busy = true
    processing = Task {
      do {
        if friend.id > 0 {
          guard let api, let token = try Identity.read().token else {
            throw Problem.net
          }
          try await api.award(friend.id, gift: gift, token: token)
        }
        guard ticket.valid(request), panel == .give else { return }
        busy = false
        finishSend(a, friend: friend)
      } catch {
        guard ticket.valid(request) else { return }
        busy = false
        let error = error as? Problem ?? .other
        if error == .taken || error == .gone {
          feed.removeAll { $0.id == friend.id }
          dismiss()
          nextSync = .distantPast
        }
        if error == .who {
          forgetToken()
          nextSync = .distantPast
        }
        notify(error.message)
      }
    }
  }
  private func finishSend(_ a: Award, friend: Entry) {
    book.give(a, entry: friend.id, now: now())
    panel = .send(a)
    draft.words = ""
    timer = Task {
      try? await Task.sleep(for: .seconds(still ? 1.8 : 4.7))
      guard !Task.isCancelled, panel == .send(a) else { return }
      panel = nil
      happyEntry = friend.id
      try? await Task.sleep(for: .seconds(1.7))
      if happyEntry == friend.id { happyEntry = nil }
    }
  }
}

extension Diary {
  /// 界面测试在用假数据跑。正式版永远是 false
  var scripted: Bool {
    #if DEBUG
      return mode == .uiTest
    #else
      return false
    #endif
  }
  var waiting: Bool { stage == .idle || stage == .sent }
  var full: Bool { book.left == 0 && waiting }
  /// 话筒下面那行字。不显示剩余句数，说完了才提示
  var prompt: String {
    full && status == "按住说话" ? "今天说完了，明天再来" : status
  }
  /// 说满了还按话筒：要有回应，不能没反应
  func pressWhenFull() {
    guard full else { return }
    UINotificationFeedbackGenerator().notificationOccurred(.warning)
    react("nope", 0.85)
    notify("今天说完了，明天再来")
  }
  var canRecord: Bool {
    book.left > 0 && ![Stage.reading, .summarizing, .editing].contains(stage)
  }
  func press(_ target: VoiceTarget) {
    guard voice == nil, !busy, target == .gift || canRecord else { return }
    if mode == .offline {
      back = panel
      panel = .offline
      return
    }
    if target == .note {
      depart()
      alreadyCounted = false
    }
    let id = ticket.next()
    if mode == .live {
      switch microphone.permission {
      case .undetermined:
        processing = Task {
          let mic = await microphone.request()
          var speech = true
          if mic, models.onDevice, PhoneHearing.undecided { speech = await PhoneHearing.ask() }
          guard ticket.valid(id) else { return }
          if mic && speech {
            notify("可以说了，再按住一次")
          } else {
            noMic(target, mic ? "没有语音识别权限" : "没有麦克风权限")
          }
        }
        return
      case .granted:
        if models.onDevice, PhoneHearing.undecided {
          processing = Task {
            let granted = await PhoneHearing.ask()
            guard ticket.valid(id) else { return }
            if granted { notify("可以说了，再按住一次") } else { noMic(target, "没有语音识别权限") }
          }
          return
        }
        break
      default:
        noMic(target, "没有麦克风权限")
        return
      }
    }
    // 先给反应：下沉、震动、小猫歪头都在按下的那一刻。麦克风随后在后台开
    bump.impactOccurred()
    voice = target
    started = now()
    sample = ""
    prefix = draft.words
    if target == .note { stage = .listening }
    if scripted { heard(target) } else { processing = Task { await listen(target, id: id) } }
    meter = Task {
      while !Task.isCancelled, ticket.valid(id), voice == target {
        let seconds = now().timeIntervalSince(started)
        if scripted {
          #if DEBUG
          let value =
            target == .note
            ? Samples.sayings[index % Samples.sayings.count]
            : Samples.citations[citationIndex % Samples.citations.count]
          sample = String(value.prefix(max(0, Int(seconds * 9))))
          if target == .gift { draft.words = String((prefix + sample).prefix(120)) }
          level = 0.45 + 0.32 * sin(seconds * 8)
          #endif
        } else {
          level = hearing ? microphone.level() : 0
        }
        if seconds >= 60 {
          release()
          return
        }
        try? await Task.sleep(for: .milliseconds(50))
      }
    }
  }
  /// 话筒出现时和松手后调，下一次震动不迟到
  func warmUp() { bump.prepare() }
  private func heard(_ target: VoiceTarget) {
    hearing = true
    if target == .note { status = "在听" }
  }
  private func listen(_ target: VoiceTarget, id: Int) async {
    let message: String
    do {
      try await microphone.open()
      // 等的时候已经松手或走开：那边会关掉，这里什么都不用做
      guard ticket.valid(id), voice == target else { return }
      if models.onDevice || models.voice.live {
        try startLive(target, id: id)
      } else {
        try microphone.start()
      }
      return heard(target)
    } catch PhoneHearing.Refusal.denied {
      message = "没有语音识别权限"
    } catch PhoneHearing.Refusal.missing {
      message = "手机里还没有中文听写，可以在设置里换成联网识别"
    } catch {
      message = "这里用不了麦克风"
    }
    guard ticket.valid(id), voice == target else { return }
    voice = nil
    meter?.cancel()
    level = 0
    microphone.discard()
    if target == .note {
      stage = .idle
      status = "按住说话"
    }
    noMic(target, message)
  }
  private func noMic(_ target: VoiceTarget, _ message: String) {
    if target == .note {
      edit = ""
      stage = .editing
    }
    notify(message)
  }
  func release() {
    guard let target = voice else { return }
    let wasHearing = hearing
    voice = nil
    hearing = false
    defer { warmUp() }
    meter?.cancel()
    level = 0
    if !wasHearing || now().timeIntervalSince(started) < 0.35 {
      live?.cancel()
      live = nil
      microphone.discard()
      UINotificationFeedbackGenerator().notificationOccurred(.warning)
      if target == .note {
        stage = .idle
        status = "再按久一点"
        react("nope", 0.85)
      } else {
        draft.words = prefix
        notify("再按久一点")
      }
      return
    }
    let id = ticket.next()
    let scripted = self.scripted
    let data: Result<Data, Error>? = scripted ? nil : Result { try microphone.finish() }
    UIImpactFeedbackGenerator(style: .light).impactOccurred()  // 松手，听完了
    if target == .gift {
      busy = true
    } else {
      if !scripted { raw = sample }  // 已经认出来的字留在纸上
      stage = .reading
      status = ""
    }
    processing = Task {
      defer { if ticket.valid(id) { busy = false } }
      do {
        let text: String
        if let data {
          text = try await hear(data.get())
        } else {
          #if DEBUG
          try await Task.sleep(for: .milliseconds(320))
          guard ticket.valid(id) else { return }
          if target == .note {
            text = Samples.sayings[index % Samples.sayings.count]
            index += 1
          } else {
            text = Samples.citations[citationIndex % Samples.citations.count]
            citationIndex += 1
          }
          #else
          throw Problem.off
          #endif
        }
        guard ticket.valid(id) else { return }
        if target == .note {
          await summarize(text, id: id, counted: false)
        } else {
          draft.words = String((prefix + text).prefix(120))
          if !scripted {
            let refined = try await tidy(text)
            if ticket.valid(id), !refined.trimmed.isEmpty {
              draft.words = String((prefix + refined).prefix(120))
            }
          }
        }
      } catch {
        guard ticket.valid(id) else { return }
        let problem = error as? Problem ?? .other
        if target == .note {
          if problem == .quiet {
            stage = .idle
            status = problem.message
          } else {
            edit = sample  // 断网也不丢已经认出来的字
            stage = .editing
          }
          react("nope", 0.85)
        }
        if problem != .quiet || target == .gift { notify(problem.message) }
      }
    }
  }
}
