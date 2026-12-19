import JiangCore
import SwiftUI

extension Flight {
  var path: Path {
    Path { p in
      p.move(to: start)
      for c in curves { p.addCurve(to: c.to, control1: c.a, control2: c.b) }
    }
  }

}
// MARK: - 画面

/// 铺满整个页面，坐标原点是页面左上角，和计算 Flight 时用同一个坐标系。
/// plane：art.plane，宽高比 120:92。badge(画不画细绳)：细绳加奖章，画布 [0,14,120,140]，宽高比 120:140。
struct FlightLayer<PlaneArt: View, BadgeArt: View>: View {
  let flight: Flight
  let t: Double
  let trail: Color  // 主题色 b
  let planeArt: PlaneArt
  @ViewBuilder var badgeArt: (Bool) -> BadgeArt

  var body: some View {
    Group {
      ZStack(alignment: .topLeading) {
        trailView(t)
        if let b = flight.badgeFrame(at: t) {
          let h = b.width * 140 / 120
          badgeArt(b.string)
            .frame(width: b.width, height: h)
            .rotationEffect(.degrees(b.frame.degrees), anchor: .top)  // 绕挂点摆
            .position(x: b.frame.x, y: b.frame.y + h / 2)
        }
        if let p = flight.planeFrame(at: t) {
          let w = flight.planeWidth
          let h = w * 92 / 120
          let ay = 0.383 * 120 / 92
          planeArt
            .frame(width: w, height: h)
            .rotationEffect(.degrees(p.degrees), anchor: UnitPoint(x: 0.5, y: ay))
            .position(x: p.x, y: p.y + (0.5 - ay) * h)
        }
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// 点状航迹：先画整条点线，再用同一条路径露出飞过的部分，这样点不会跟着跑。
  private func trailView(_ t: Double) -> some View {
    let shown = flight.ease(min(max(t / flight.duration, 0), 1))
    let fade = min(max((t - flight.duration + 0.15) / 0.7, 0), 1)
    return flight.path
      .stroke(trail, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [1, 10]))
      .mask {
        flight.path.trimmedPath(from: 0, to: shown).stroke(style: StrokeStyle(lineWidth: 12))
      }
      .opacity(1 - fade)
  }
}

// MARK: - 纸条折成飞机（起飞前 0.85 秒）

/// 用法：纸条保持原来的填充色 f，文字 0.26 秒淡出，同时
/// card.clipShape(PaperFold(progress: p)).modifier(PaperFoldPose(progress: p))，p 由 TimelineView 从 0 走到 1。
/// 到 1 时藏起纸条，同一刻让飞机从纸条中心起飞。
enum PaperFoldKeys {
  static let times: [Double] = [0, 0.3, 0.58, 0.82, 1]
  static let poses: [(sx: Double, sy: Double, deg: Double)] = [
    (1, 1, 0), (0.62, 0.8, 0), (0.56, 0.8, 0), (0.5, 0.8, 12), (0.3, 0.6, 62),
  ]
  private static let sheet: [(Double, Double)] = [(0, 0), (0.5, 0), (1, 0), (1, 1), (0, 1)]
  private static let house: [(Double, Double)] = [(0, 0.45), (0.5, 0), (1, 0.45), (1, 1), (0, 1)]
  private static let dart: [(Double, Double)] = [
    (0.28, 1), (0.5, 0), (0.72, 1), (0.6, 1), (0.4, 1),
  ]
  static let shapes: [[(Double, Double)]] = [sheet, sheet, house, dart, dart]

  static func segment(_ progress: Double) -> (Int, Double) {
    let p = UnitCurve.easeInOut.value(at: min(max(progress, 0), 1))
    let i = min(times.lastIndex { $0 <= p } ?? 0, times.count - 2)
    return (i, (p - times[i]) / (times[i + 1] - times[i]))
  }
}

struct PaperFold: Shape {
  var progress: Double
  func path(in r: CGRect) -> Path {
    let (i, u) = PaperFoldKeys.segment(progress)
    let a = PaperFoldKeys.shapes[i]
    let b = PaperFoldKeys.shapes[i + 1]
    return Path { p in
      p.addLines(
        a.indices.map { k in
          CGPoint(
            x: r.minX + (a[k].0 + (b[k].0 - a[k].0) * u) * r.width,
            y: r.minY + (a[k].1 + (b[k].1 - a[k].1) * u) * r.height)
        })
      p.closeSubpath()
    }
  }
}

struct PaperFoldPose: ViewModifier {
  var progress: Double
  func body(content: Content) -> some View {
    let (i, u) = PaperFoldKeys.segment(progress)
    let a = PaperFoldKeys.poses[i]
    let b = PaperFoldKeys.poses[i + 1]
    content
      .rotationEffect(.degrees(a.deg + (b.deg - a.deg) * u))  // 先转，再压扁
      .scaleEffect(x: a.sx + (b.sx - a.sx) * u, y: a.sy + (b.sy - a.sy) * u)
  }
}

struct FlightOrigin: PreferenceKey {
  static var defaultValue: Anchor<CGRect>? { nil }
  static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
    value = nextValue() ?? value
  }
}

struct Airborne: View {
  @Environment(\.colorScheme) var theme
  let flight: Flight
  let time: Double
  var award: Award?
  var body: some View {
    FlightLayer(
      flight: flight, t: time, trail: .paper("@b", theme),
      planeArt: Sketch(node: library.art.plane)
    ) { string in
      if let award {
        ZStack {
          if string {
            Sketch(
              node: JiangCore.Scene(library.art.tagString, stroke: "@wk", width: 2.4),
              box: [0, 14, 120, 140])
          }
          Sketch(node: MedalCache.shared.get(award.spec, 1.4), box: [0, 14, 120, 140])
        }
      }
    }
  }
}

struct Takeoff: View {
  @Environment(Diary.self) var m
  let flight: Flight
  var body: some View {
    TimelineView(.animation(paused: m.sampleTime != nil)) { date in
      let t = m.elapsed(date.date, since: m.cardDate) - 0.85
      if t >= 0 { Airborne(flight: flight, time: t) }
    }
  }
}

extension Diary {
  func elapsed(_ date: Date, since start: Date) -> Double {
    sampleTime ?? max(0, date.timeIntervalSince(start))
  }
}
