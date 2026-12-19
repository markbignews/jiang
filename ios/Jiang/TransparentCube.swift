// 设置里的设备：全息版是支架加方镜（cube.json），小方块版是方形小屏（slab.json）。两个 json 都放进 App 资源。
import JiangCore
import SwiftUI

struct CubeArt: Decodable {
  struct Layer: Decodable {
    let fill: String
    let dimFill: String?
    let opacity: Double
    let dim: Double?
    let path: [Step]
  }
  struct Slot: Decodable { let box: [Double] }  // 奖章放哪里：x y 宽 高
  let badge: Slot, back: [Layer], beam: Layer?, front: [Layer]

  struct Step: Decodable {
    let op: String
    let n: [Double]
    init(from decoder: Decoder) throws {
      var c = try decoder.unkeyedContainer()
      op = try c.decode(String.self)
      var v: [Double] = []
      while !c.isAtEnd { v.append(try c.decode(Double.self)) }
      n = v
    }
  }
  static let holo = load("cube"), nano = load("slab")
  private static func load(_ name: String) -> CubeArt {
    let url = Bundle.main.url(forResource: name, withExtension: "json")!
    return try! JSONDecoder().decode(CubeArt.self, from: Data(contentsOf: url))
  }
}

extension CubeArt.Layer {
  var shape: Path { Self.outline(path) }
  /// 彩纸的拉炮也用这个
  static func outline(_ steps: [CubeArt.Step]) -> Path {
    var p = Path()
    for s in steps {
      let n = s.n
      switch s.op {
      case "M": p.move(to: CGPoint(x: n[0], y: n[1]))
      case "L": p.addLine(to: CGPoint(x: n[0], y: n[1]))
      case "Q": p.addQuadCurve(to: CGPoint(x: n[2], y: n[3]), control: CGPoint(x: n[0], y: n[1]))
      case "C":
        p.addCurve(
          to: CGPoint(x: n[4], y: n[5]), control1: CGPoint(x: n[0], y: n[1]),
          control2: CGPoint(x: n[2], y: n[3]))
      default: p.closeSubpath()
      }
    }
    return p
  }
}

/// 设置页宽 206。count 为 0 时里面是空的（「正在靠近奖牌」用）。
struct TransparentCube<Badge: View>: View {
  var kind: MedalLink.Kind
  var count: Int
  var preview: Bool
  var dimmed: Bool  // 不在身边
  let color: (String) -> Color  // "@k" "@f" "@hd" → 当前主题的颜色
  let badge: (Int, Double) -> Badge  // 第几枚、画多宽。 同 BadgeFrame：画布 (8,46,104,108) 那一块
  @Environment(\.accessibilityReduceMotion) private var still
  @State private var began = Date()

  init(
    kind: MedalLink.Kind = .holo, count: Int, preview: Bool = false, dimmed: Bool = false,
    color: @escaping (String) -> Color, @ViewBuilder badge: @escaping (Int, Double) -> Badge
  ) {
    self.preview = preview
    self.kind = kind
    self.count = count
    self.dimmed = dimmed
    self.color = color
    self.badge = badge
  }

  var body: some View {
    GeometryReader { geo in
      let k = geo.size.width / 206
      let art = kind == .holo ? CubeArt.holo : .nano
      if preview || count == 0 {
        device(art, k, CubePose.at(0, count: count, reduceMotion: true))
      } else {
        TimelineView(.animation(minimumInterval: still ? 1 : nil)) { now in
          device(
            art, k,
            CubePose.at(
              max(0, now.date.timeIntervalSince(began)), count: count, reduceMotion: still))
        }
      }
    }
    .aspectRatio(206 / 204, contentMode: .fit)
    .accessibilityHidden(true)
  }

  private func device(_ art: CubeArt, _ k: CGFloat, _ p: CubePose) -> some View {
    ZStack(alignment: .topLeading) {
      layers(art.back + (art.beam.map { [$0] } ?? []), k)
      if count > 0 {
        badge(p.index % count, art.badge.box[2] * k)
          .frame(width: art.badge.box[2] * k, height: art.badge.box[3] * k)
          .opacity((dimmed ? 0.3 : 1) * p.fade)
          .offset(x: art.badge.box[0] * k, y: (art.badge.box[1] + p.lift) * k)
      }
      layers(art.front, k)
    }
    .rotationEffect(.degrees(p.degrees))
    .offset(x: p.dx)
  }

  private func layers(_ list: [CubeArt.Layer], _ k: Double) -> some View {
    Canvas { g, _ in
      g.scaleBy(x: k, y: k)
      for l in list {
        var c = g
        c.opacity = (dimmed || count == 0) ? (l.dim ?? l.opacity) : l.opacity
        c.fill(l.shape, with: .color(paint((dimmed ? l.dimFill : nil) ?? l.fill)))
      }
    }
  }

  private func paint(_ s: String) -> Color {
    if s.hasPrefix("@") { return color(s) }
    let v = Int(s.dropFirst(), radix: 16) ?? 0
    return Color(
      red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255,
      blue: Double(v & 255) / 255)
  }
}
