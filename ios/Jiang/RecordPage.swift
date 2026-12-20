import JiangCore
import SwiftUI

struct RecordPage: View {
  @Environment(Diary.self) var m
  @Environment(\.colorScheme) var scheme
  @Environment(\.dynamicTypeSize) var size
  @FocusState private var typing: Bool
  var compact: Bool
  var body: some View {
    @Bindable var vm = m
    GeometryReader { geo in
      ScrollView {
        VStack(spacing: 0) {
          Text("今天，说一句").script(28).padding(.top, 6)
          if m.stage == .editing {
            VStack(spacing: 20) {
              TextField("今天……", text: $vm.edit, axis: .vertical).lineLimit(4...8).script(19)
                .focused($typing)
                .padding(14).frame(minHeight: 120).ink(.box, 2)
                .contentShape(Rectangle()).onTapGesture { typing = true }
                // 进来就弹键盘。等输入框放好再要焦点，不然有时不生效
                .task {
                  try? await Task.sleep(for: .milliseconds(80))
                  if !Task.isCancelled { typing = true }
                }
                .onChange(of: m.edit) {
                  if m.edit.count > 800 { m.edit = String(m.edit.prefix(800)) }
                }
              LabelButton("好了", primary: true) { m.finishEdit() }
            }.padding(.horizontal, 34).padding(.top, 40)
          } else {
            ZStack { paper }.frame(
              minHeight: size.isAccessibilitySize && m.stage == .idle ? 24 : 120,
              maxHeight: .infinity
            )

            .zIndex(3)
            Cat(
              seed: m.book.seed, width: compact ? 88 : 112,
              mood: m.stage == .listening ? "listen" : m.catMood,
              tag: m.stage == .card || (m.stage == .fold && m.catMood.isEmpty) ? m.card?.tag : nil,
              interactive: m.voice == nil
            )
            .padding(.bottom, -15).zIndex(2)
            Mic(target: .note, side: compact ? 124 : 168)
            Text(m.prompt.isEmpty ? " " : m.prompt).multilineTextAlignment(.center)
              .frame(minHeight: 30).padding(.top, compact ? 14 : 30).padding(
                .bottom, compact ? 5 : 14)
          }
        }.frame(maxWidth: .infinity, minHeight: max(0, geo.size.height))
      }
      // 能滚动时，系统会先等一下看是不是要滑，话筒就慢半拍。这几个状态内容不会超出，关掉滚动
      .scrollDisabled([.idle, .listening, .sent].contains(m.stage) && !size.isAccessibilitySize)
      .scrollClipDisabled(m.stage == .fold).scrollIndicators(.hidden).scrollBounceBehavior(
        .basedOnSize
      )
      .overlayPreferenceValue(FlightOrigin.self) { anchor in
        if let anchor, m.stage == .fold {
          GeometryReader { viewport in
            let card = viewport[anchor]
            Takeoff(
              flight: .takeoff(center: CGPoint(x: card.midX, y: card.midY), W: viewport.size.width))
          }.allowsHitTesting(false)
        }
      }
    }
  }
  @ViewBuilder var paper: some View {
    switch m.stage {
    case .idle:
      Text(m.full ? " " : "说的话会匿名飞给陌生人").script(15).foregroundStyle(
        Color.paper("@g", scheme))
    case .listening, .reading, .summarizing, .card, .fold:
      TimelineView(.animation(minimumInterval: 1 / 25, paused: m.still && m.stage != .card)) {
        tick in
        let elapsed = m.elapsed(tick.date, since: m.cardDate)
        let folding = m.stage == .fold
        let progress = folding ? min(1, elapsed / 0.85) : 0
        let showRaw = m.stage == .card && m.hold == 4 && elapsed < 0.9 && !m.still
        let text =
          m.stage == .listening
          ? m.sample : (m.stage == .card || folding) && !showRaw ? m.card?.line ?? "" : m.raw
        VStack(alignment: .leading, spacing: 2) {
          Text(text.isEmpty ? " " : text).script(21).fixedSize(horizontal: false, vertical: true)
            .id(showRaw).transition(.opacity.combined(with: .scale(scale: 0.8))).animation(
              .easeInOut(duration: 0.25), value: showRaw)
          HStack {
            Spacer()
            if m.stage == .card || folding {
              LabelButton("改") { m.beginEdit() }
            } else if m.stage == .reading || m.stage == .summarizing {
              Text(
                (m.stage == .reading ? "在认字" : "在概括")
                  + String(
                    repeating: "·",
                    count: m.still ? 3 : Int(tick.date.timeIntervalSinceReferenceDate * 3) % 3 + 1)
              ).script(15)
            }
          }.frame(minHeight: 44)
        }.opacity(folding ? max(0, 1 - elapsed / 0.26) : 1).padding(.horizontal, 16).padding(
          .vertical, 12
        ).frame(
          minWidth: 230, maxWidth: 288, minHeight: 102
        )
        .ink(.box, 3).overlay(alignment: .bottomLeading) {
          if m.stage == .card {
            Rectangle().fill(Color.paper("@b", scheme)).frame(height: 2).scaleEffect(
              x: max(0, 1 - elapsed / m.hold), anchor: .leading
            ).padding(.horizontal, 18).padding(.bottom, 5)
          }
        }
        .anchorPreference(key: FlightOrigin.self, value: .bounds) { $0 }
        .clipShape(PaperFold(progress: progress))
        .modifier(PaperFoldPose(progress: progress))
        .opacity(progress >= 1 ? 0 : 1)
        .allowsHitTesting(!folding).accessibilityHidden(folding)
      }.padding(.horizontal, 25)
    case .sent:
      VStack(spacing: 8) {
        TimelineView(.animation(minimumInterval: 1 / 24, paused: m.still)) { t in
          Plane(width: 72).offset(
            y: m.still ? 0 : sin(t.date.timeIntervalSinceReferenceDate * 3) * 4)
        }
        Text("飞出去了").script(21)
        Text("有人颁奖，它就飞回来").script(15).foregroundStyle(Color.paper("@g", scheme))
      }
    default: Color.clear.frame(height: 1)
    }
  }
}
struct Mic: View {
  @Environment(Diary.self) var m
  @Environment(\.accessibilityVoiceOverEnabled) var voiceOver
  /// 手指在不在上面。被系统打断（弹窗、来电）时会自己复位，不会漏掉下一次按
  @GestureState private var touching = false
  @State private var began = false
  @State private var held = false
  @State private var heldSince = Date.distantPast
  @State private var lift: Task<Void, Never>?
  let target: VoiceTarget, side: Double
  var body: some View {
    let active = m.voice == target
    let enabled = target == .note ? m.canRecord : !m.busy
    let pressed = held || active
    let travel = side > 60 ? 8.0 : 4.0
    ZStack {
      // 按钮有厚度：平时露出底边，按下去整块压到底、变色
      Border(style: .round, seed: 6, on: true).offset(y: travel)
      Sketch(node: library.art.mic, controls: true)
        .frame(width: side * 0.595, height: side * 0.774).frame(width: side, height: side)
        .ink(.round, 5, on: pressed)
        .offset(y: pressed ? travel : 0)
        // 按下不做过渡，立刻到底；松手才弹一下
        .animation(pressed || m.still ? nil : .spring(duration: 0.22, bounce: 0.35), value: pressed)
      if active && target == .note && m.hearing {
        TimelineView(.animation(minimumInterval: 0.15, paused: m.still)) { t in
          Waves(
            side: side, level: m.level,
            frame: Int(t.date.timeIntervalSinceReferenceDate / 0.15) % 12)
        }.frame(width: side, height: side).allowsHitTesting(false)
      }
    }
    .frame(width: side, height: side)
    .contentShape(Circle()).opacity(enabled || held ? 1 : 0.35)
    .highPriorityGesture(
      DragGesture(minimumDistance: 0).updating($touching) { _, state, _ in state = true }
    )
    .onChange(of: touching) { if touching { touch(enabled) } else { letGo() } }
    .onChange(of: active) { if !active { rise() } }
    .onAppear { m.warmUp() }
    .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
    .accessibilityLabel(target == .note ? (m.full ? m.prompt : "按住说话") : "颁奖词录音")
    .accessibilityIdentifier(target == .note ? "mic" : "giftMic")
    .accessibilityAction { if active { m.release() } else if enabled { m.press(target) } else if target == .note { m.pressWhenFull() } }
  }
  private func touch(_ enabled: Bool) {
    guard !voiceOver, enabled || (target == .note && m.full) else { return }
    lift?.cancel()
    held = true
    heldSince = Date()
    if enabled {
      began = true
      m.press(target)
    } else {
      m.pressWhenFull()
    }
  }
  private func letGo() {
    if began {
      began = false
      if m.voice == target { m.release() }
    }
    rise()
  }
  /// 点得再快，按下的样子也至少留 0.15 秒，看得清
  private func rise() {
    let rest = 0.15 - Date().timeIntervalSince(heldSince)
    lift?.cancel()
    lift = Task {
      if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
      if !Task.isCancelled { held = false }
    }
  }
}
struct Waves: View {
  let side, level: Double, frame: Int
  @Environment(\.colorScheme) var scheme
  var body: some View {
    Canvas { ctx, size in
      ctx.translateBy(x: size.width / 2, y: size.height / 2)
      ctx.scaleBy(x: side / 168, y: side / 168)
      for sign in [-1.0, 1.0] {
        for i in 0..<3 {
          let r = 92 + Double(i) * (6 + level * 9) + Double(frame % 2) * 2
          let path = [
            Command("M", sign * r * 0.85, -r * 0.53),
            Command("Q", sign * r * 1.15, 0, sign * r * 0.85, r * 0.53),
          ]
          Drawing(scheme: scheme).draw(
            JiangCore.Scene(path, "@k", Pen(1.6, Double(i + frame), 0.7)), ctx)
        }
      }
    }.frame(width: side * 1.55, height: side * 1.55)
  }
}
