import JiangCore
import SwiftUI

struct Shelf: View {
  @Environment(Diary.self) var m
  @Environment(\.dynamicTypeSize) var scale
  @Environment(\.colorScheme) var scheme
  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: 12) {
        Text("我的奖项").script(28)
        let layout =
          scale.isAccessibilitySize
          ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 16))
        layout {
          Cat(seed: m.book.seed, width: 140, mood: m.catMood, badge: m.book.badges.first?.spec)
          VStack(alignment: .leading, spacing: 5) {
            Button {
              m.present(.rename)
            } label: {
              HStack {
                Text(m.book.name).script(24)
                Mark("pencil", 22)
              }.frame(minHeight: 44)
            }.accessibilityLabel("改名")
            Text("\(m.book.badges.count) 枚").script(16).foregroundStyle(Color.paper("@s", scheme))
          }
        }
        if m.book.badges.isEmpty { Text("还没有") }
        LazyVGrid(
          columns: Array(
            repeating: GridItem(.flexible(), spacing: 8, alignment: .top),
            count: scale.isAccessibilitySize ? 1 : 3), spacing: 22
        ) {
          ForEach(m.book.badges) { a in
            VStack(spacing: 6) {
              Medal(spec: a.spec, width: 84)
              Text(a.name).script(16).multilineTextAlignment(.center).fixedSize(
                horizontal: false, vertical: true)
            }
            .contentShape(Rectangle())
            .gesture(
              LongPressGesture(minimumDuration: 0.5).exclusively(before: TapGesture()).onEnded {
                value in
                switch value {
                case .first: m.export(a)
                case .second: m.present(.award(a, false))
                }
              }
            )
            .accessibilityElement(children: .ignore).accessibilityLabel(a.name)
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("badge-\(a.id)")
            .accessibilityAction { m.present(.award(a, false)) }
            .accessibilityAction(named: "存成图片") { m.export(a) }
          }
        }.padding(.top, 22)
      }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 34).padding(
        .vertical, 8)
    }.scrollIndicators(.hidden)
  }
}
extension Award {
  var dateText: String {
    let c = Calendar.current
    return "\(c.component(.month,from:at)).\(c.component(.day,from:at))"
  }
}
extension Diary {
  func export(_ award: Award) {
    let page = ZStack {
      Color(hex: "#faf6ec")
      Sketch(
        node: JiangCore.Scene(
          [
            Command("M", 52, 60), Command("L", 748, 48), Command("L", 754, 944),
            Command("L", 58, 952), Command("L", 50, 80),
          ], "@ink", Pen(4, 2, 2.5)), box: [0, 0, 800, 1000])
      Medal(spec: award.spec, width: 460).position(x: 400, y: 369)
      Text(award.name).script(76).lineLimit(1).minimumScaleFactor(0.45).frame(width: 665).position(
        x: 400, y: 724)
      Text("讲奖").script(34).position(x: 400, y: 870)
    }.frame(width: 800, height: 1000).environment(\.colorScheme, .light).environment(
      \.dynamicTypeSize, .large
    )
    .foregroundStyle(Color(hex: "#1e1b18"))
    let renderer = ImageRenderer(content: page)
    renderer.scale = 1
    share = renderer.uiImage
    if share == nil { notify(Problem.other.message) }
  }
}
struct Turnable: View {
  let award: Award
  @State private var angle = 0.0
  @State private var base = 0.0
  @Environment(\.accessibilityReduceMotion) var still
  var body: some View {
    Coin(award: award, angle: angle)
      .frame(width: 176, height: 184).contentShape(Rectangle())
      .gesture(
        DragGesture(minimumDistance: 0).onChanged { event in
          if !still { angle = base + event.translation.width * 1.1 }
        }.onEnded { event in
          let tap = abs(event.translation.width) < 4
          settle(
            tap
              ? base + 180
              : ((base + event.predictedEndTranslation.width * 1.1) / 180).rounded() * 180)
        }
      )
      .accessibilityElement(children: .ignore).accessibilityLabel(award.name + "，翻面")
      .accessibilityAddTraits(.isButton).accessibilityAction { settle(base + 180) }
  }
  func settle(_ to: Double) {
    withAnimation(still ? nil : .easeOut(duration: 0.36)) {
      base = to
      angle = to
    }
    UIImpactFeedbackGenerator(style: .soft).impactOccurred()
  }
}
struct Coin: View, Animatable {
  let award: Award
  var angle: Double
  var animatableData: Double {
    get { angle }
    set { angle = newValue }
  }
  var body: some View {
    let back = cos(angle * Double.pi / 180) < 0
    let width = abs(sin(angle * Double.pi / 180)) * 5
    ZStack {
      ForEach([-1, 1], id: \.self) { sign in
        Medal(spec: award.spec, width: 176, back: true).brightness(-0.18)
          .rotation3DEffect(.degrees(angle), axis: (x: 0, y: 1, z: 0)).offset(
            x: Double(sign) * width)
      }
      ZStack {
        Medal(spec: award.spec, width: 176, back: back)
        if back {
          VStack(spacing: 6) {
            Text(award.name).script(min(19, 91 / Double(max(1, award.name.count)))).lineLimit(1)
              .minimumScaleFactor(0.5)
            Text(award.dateText).script(13)
          }.frame(width: 98).foregroundStyle(Color(hex: "#1e1b18")).environment(
            \.dynamicTypeSize, .large)
        }
      }.rotation3DEffect(.degrees(angle + (back ? 180 : 0)), axis: (x: 0, y: 1, z: 0))
    }
  }
}
struct AwardPage: View {
  @Environment(Diary.self) var m
  let award: Award, fresh: Bool
  @State private var start = Date()
  @State private var phase = 0
  @State private var reveal = false
  @State private var completed = false
  @State private var confettiStart: Double?
  private var playing: Bool { fresh && !m.still && !completed }
  var body: some View {
    let visible = !playing || reveal
    Fit {
      VStack(spacing: 0) {
        ZStack {
          if visible { Turnable(award: award).scaleEffect(fresh ? 1 : 0.78) }
        }.frame(width: 176, height: fresh ? 184 : 144).padding(.bottom, fresh ? 12 : 9)
        Cat(
          seed: m.book.seed, width: fresh ? 130 : 101.4,
          mood: !playing ? "" : phase == 0 ? "listen" : phase == 1 ? "catch" : "happy",
          tag: playing ? nil : award.tag,
          badge: playing && phase == 2 ? award.spec : nil, interactive: !playing
        )
        .anchorPreference(key: FlightOrigin.self, value: .bounds) { $0 }
        VStack(spacing: 12) {
          Text(award.name).script(34).multilineTextAlignment(.center).padding(.horizontal, 20)
          Text(award.dateText).script(15).foregroundStyle(Color.paper("@g", theme))
          if let cite = award.cite, !cite.isEmpty {
            Text(cite).script(18).multilineTextAlignment(.center).fixedSize(
              horizontal: false, vertical: true
            ).padding(.horizontal, 34)
          }
          if !fresh, let line = award.line {
            VStack(alignment: .leading, spacing: 10) {
              Rule()
              Text(line).script(20)
              if let raw = award.raw {
                Text(raw).script(16).foregroundStyle(Color.paper("@s", theme))
              }
            }.fixedSize(horizontal: false, vertical: true).frame(
              maxWidth: .infinity, alignment: .leading
            ).padding(.horizontal, 34)
          }
          LabelButton(fresh ? "戴上" : "收好", primary: true) { m.finishAward(award, fresh: fresh) }
          LabelButton("存成图片") { m.export(award) }
        }.padding(.top, 14).opacity(visible ? 1 : 0)
          .animation(m.still ? nil : .linear(duration: 0.5), value: visible)
          .allowsHitTesting(visible).accessibilityHidden(!visible)
      }.padding(.vertical, 16)
    }
    .scrollDisabled(playing && !reveal)
    .overlayPreferenceValue(FlightOrigin.self) { anchor in
      if let anchor, playing {
        GeometryReader { geo in
          let cat = geo[anchor]
          let flight = Flight.deliver(cat: cat, W: geo.size.width)
          let land = flight.releaseTime + Flight.dropDuration
          TimelineView(.animation(paused: m.sampleTime != nil)) { date in
            let t = m.elapsed(date.date, since: start)
            ZStack {
              if t < flight.duration + 0.55 { Airborne(flight: flight, time: t, award: award) }
              if t >= land + 1 && t < land + 2.6 {
                RisingAward(award: award, cat: cat, time: t - land - 1)
              }
            }.frame(width: geo.size.width, height: geo.size.height)
          }
          .task(id: m.sampleTime) {
            @MainActor func step(_ t: Double) async throws -> Bool {
              if let sample = m.sampleTime { return sample >= t }
              try await Task.sleep(for: .seconds(max(0, t - Date().timeIntervalSince(start))))
              try Task.checkCancellation()
              return true
            }
            do {
              phase = 0
              guard try await step(0.8) else { return }
              phase = 1
              guard try await step(land) else { return }
              phase = 2
              if m.sampleTime == nil { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
              guard try await step(land + 0.58) else { return }
              confettiStart = land + 0.58
              guard try await step(land + 1) else { return }
              phase = 3
              guard try await step(land + 2.6) else { return }
              reveal = true
              guard try await step(land + 3) else { return }
              completed = true
            } catch {}
          }
        }.allowsHitTesting(false)
      }
    }
    .overlay {
      if let offset = confettiStart, fresh, !m.still {
        ConfettiLayer(began: start.addingTimeInterval(offset), sample: m.sampleTime.map { $0 - offset }) {
          confettiStart = nil
        }
      }
    }
  }
  @Environment(\.colorScheme) private var theme
}

private struct RisingAward: View {
  let award: Award, cat: CGRect, time: Double
  var body: some View {
    let rise = UnitCurve.bezier(
      startControlPoint: UnitPoint(x: 0.2, y: 0.9), endControlPoint: UnitPoint(x: 0.3, y: 1)
    ).value(at: min(1, time / 1.15))
    let turn = UnitCurve.bezier(
      startControlPoint: UnitPoint(x: 0.15, y: 0.7), endControlPoint: UnitPoint(x: 0.25, y: 1)
    ).value(at: min(1, time / 1.5))
    let y = cat.minY - 104
    let pop = min(1, max(0, (time - 0.35) / 0.7))
    Sketch(node: library.art.burst, controls: true).frame(width: 240, height: 200)
      .scaleEffect(0.4 + 0.72 * pop).opacity(sin(pop * .pi)).position(x: cat.midX, y: y)
    Coin(award: award, angle: -900 * (1 - turn))
      .frame(width: 176, height: 184).scaleEffect(0.205 + 0.795 * rise)
      .position(x: cat.midX + (1 - rise), y: y + (1 - rise) * 217)
  }
}

struct Sending: View {
  @Environment(Diary.self) var m
  let award: Award
  @State private var start = Date()
  @State private var picked = false
  var body: some View {
    Fit {
      VStack(spacing: 26) {
        TimelineView(.animation(paused: m.still || m.sampleTime != nil)) { tick in
          let t = m.elapsed(tick.date, since: start)
          Cat(
            seed: m.book.seed, width: 210,
            mood: m.still || t < 1.3 ? "" : picked ? "happy" : "catch", tag: award.tag,
            interactive: false)
        }.anchorPreference(key: FlightOrigin.self, value: .bounds) { $0 }
        Text(award.name).script(25).multilineTextAlignment(.center).padding(.horizontal, 20)
      }.padding(.top, 110)
    }
    .overlayPreferenceValue(FlightOrigin.self) { anchor in
      if let anchor {
        GeometryReader { geo in
          let cat = geo[anchor]
          let hook = CGPoint(x: cat.midX, y: cat.minY - 56)
          let flight = Flight.pickup(hook: hook, W: geo.size.width)
          TimelineView(.animation(paused: m.still || m.sampleTime != nil)) { tick in
            let t = m.elapsed(tick.date, since: start)
            if m.still || (t >= 1.3 && t < 2.3) {
              let lift =
                m.still
                ? 1
                : UnitCurve.bezier(
                  startControlPoint: UnitPoint(x: 0.3, y: 1.5),
                  endControlPoint: UnitPoint(x: 0.5, y: 1)
                ).value(at: min(1, (t - 1.3) / 0.6))
              Medal(spec: award.spec, width: 72)
                .scaleEffect(0.2 + lift * 0.8, anchor: .bottom)
                .opacity(m.still ? 1 : min(1, (t - 1.3) / 0.24))
                .position(x: cat.midX, y: cat.minY + 3.4 + 120 * (1 - lift))
            } else if t >= 2.3 {
              Airborne(flight: flight, time: t - 2.3, award: award)
            }
          }.task(id: m.sampleTime) {
            guard !m.still, let near = flight.pickupTime else { return }
            if let sample = m.sampleTime {
              picked = sample >= 2.3 + near
              return
            }
            do {
              try await Task.sleep(
                for: .seconds(max(0, 2.3 + near - Date().timeIntervalSince(start))))
              if !Task.isCancelled {
                picked = true
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
              }
            } catch {}
          }
        }.allowsHitTesting(false)
      }
    }
  }
}
