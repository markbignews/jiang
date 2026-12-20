import JiangCore
import SwiftUI

let library = Catalog.shared
extension Color {
  init(hex: String) {
    let v = Int(hex.dropFirst(), radix: 16) ?? 0
    self.init(
      .sRGB, red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255,
      blue: Double(v & 255) / 255)
  }
  static func paper(_ name: String, _ scheme: ColorScheme) -> Color {
    if name.hasPrefix("#") { return Color(hex: name) }
    if name == "@halo" && scheme == .light { return .clear }
    let pair = palette[name] ?? ("#1e1b18", "#1e1b18")
    return Color(hex: scheme == .dark ? pair.1 : pair.0)
  }
}
private let palette = [
  "@p": ("#faf6ec", "#3c4043"), "@k": ("#1e1b18", "#f1f3f4"), "@b": ("#8a5a35", "#f6c99b"),
  "@g": ("#7a6248", "#dcc7ae"), "@s": ("#5f5850", "#d2d5d9"), "@l": ("#8a7f70", "#a9aeb4"),
  "@r": ("#b3a894", "#70757a"), "@f": ("#fffdf7", "#4a4e52"), "@sel": ("#f0e2c8", "#686d72"),
  "@on": ("#8a5a35", "#ffffff"), "@dot": ("#8a5a35", "#f6c99b"), "@hd": ("#e9d5b4", "#8b9096"),
  "@down": ("#ecc98f", "#8a5a35"),
  "@halo": ("#faf6ec", "#f1f3f4"), "@wk": ("#1e1b18", "#bdc1c6"), "@ink": ("#1e1b18", "#1e1b18"),
]
extension View {
  func script(_ n: CGFloat = 17) -> some View { hand(n) }
  func ink(_ style: FrameStyle = .soft, _ seed: Double = 1, on: Bool = false) -> some View {
    background { Border(style: style, seed: seed, on: on) }.contentShape(Rectangle())
  }
}

private struct StrokeKey: Hashable { let curve: Curve, pen: Pen? }
private final class PathStore {
  static let shared = PathStore()
  private var paths = [StrokeKey: Path]()
  private let lock = NSLock()
  func path(_ curve: Curve, pen: Pen?) -> Path {
    let key = StrokeKey(curve: curve, pen: pen)
    lock.lock()
    defer { lock.unlock() }
    if let value = paths[key] { return value }
    var p = Path()
    if let pen {
      for poly in pen.polygons(curve) {
        p.addLines(poly.map { CGPoint(x: $0.x, y: $0.y) })
        p.closeSubpath()
      }
    } else {
      for c in curve {
        func point(_ i: Int) -> CGPoint { CGPoint(x: c.v[i], y: c.v[i + 1]) }
        switch c.op {
        case "M": p.move(to: point(0))
        case "L": p.addLine(to: point(0))
        case "Q": p.addQuadCurve(to: point(2), control: point(0))
        case "C": p.addCurve(to: point(4), control1: point(0), control2: point(2))
        default: p.closeSubpath()
        }
      }
    }
    if paths.count > 4096 { paths.removeAll(keepingCapacity: true) }
    paths[key] = p
    return p
  }
}
struct Drawing {
  var fixedHalo = false
  let scheme: ColorScheme
  var controls = false
  var mood = "", act = ""
  var t = 0.0
  var still = false
  var prop: Prop?
  var ribbon: JiangCore.Scene?
  func color(_ key: String) -> Color {
    if key == "@halo" && fixedHalo { return Color(hex: "#fffdf7") }
    return .paper(key == "@ink" && controls ? "@k" : key, scheme)
  }
  func draw(_ node: JiangCore.Scene, _ parent: GraphicsContext) {
    guard node.hidden != true else { return }
    var ctx = parent
    ctx.opacity *= node.opacity ?? 1
    if let a = node.transform {
      ctx.concatenate(CGAffineTransform(a: a[0], b: a[1], c: a[2], d: a[3], tx: a[4], ty: a[5]))
    }
    if let names = node.class {
      for key in names {
        if key == "slot-chest", let ribbon {
          ctx.translateBy(x: 50, y: 82)
          ctx.scaleBy(x: 0.4, y: 0.4)
          draw(ribbon, ctx)
          return
        }
        if let prop {
          let part: JiangCore.Scene?
          switch key {
          case "slot-front": part = prop.front
          case "slot-head": part = prop.head
          case "slot-hand": part = prop.hand
          case "slot-behind": part = prop.behind
          default: part = nil
          }
          if let part {
            draw(part, ctx)
            return
          }
        }
        if !pose(key, node, &ctx) { return }
      }
    }
    var path: Path?
    if let e = node.ellipse {
      path = Path(
        ellipseIn: CGRect(x: e[0] - e[2], y: e[1] - e[3], width: e[2] * 2, height: e[3] * 2))
    }
    if let d = node.path { path = PathStore.shared.path(d, pen: node.pen) }
    if let path {
      if let fill = node.fill { ctx.fill(path, with: .color(color(fill))) }
      if let stroke = node.stroke, stroke != "@halo" || scheme == .dark || fixedHalo {
        ctx.stroke(
          path, with: .color(color(stroke)),
          style: StrokeStyle(
            lineWidth: node.strokeWidth ?? 1, lineCap: node.cap == "round" ? .round : .butt,
            lineJoin: node.join == "round" || stroke == "@halo" ? .round : .miter))
      }
    }
    if let children = node.children { for child in children { draw(child, ctx) } }
  }
  func render(
    _ scene: JiangCore.Scene, _ context: GraphicsContext, _ size: CGSize, _ box: [Double]? = nil
  ) {
    let v = box ?? scene.viewBox ?? [0, 0, 40, 40]
    let scale = min(size.width / v[2], size.height / v[3])
    var ctx = context
    ctx.translateBy(x: (size.width - v[2] * scale) / 2, y: (size.height - v[3] * scale) / 2)
    ctx.scaleBy(x: scale, y: scale)
    ctx.translateBy(x: -v[0], y: -v[1])
    draw(scene, ctx)
  }
}
struct Sketch: View {
  @Environment(\.colorScheme) var scheme
  let node: JiangCore.Scene
  var box: [Double]?
  var controls = false
  var fixedHalo = false
  var body: some View {
    Canvas { ctx, size in Drawing(fixedHalo: fixedHalo, scheme: scheme, controls: controls).render(node, ctx, size, box) }
      .accessibilityHidden(true)
  }
}
enum FrameStyle { case btn, soft, box, pill, round, line }
struct Border: View {
  @Environment(\.colorScheme) var scheme
  let style: FrameStyle, seed: Double, on: Bool
  var body: some View {
    Canvas { ctx, size in
      let w = size.width
      let h = size.height
      guard w > 3, h > 0 else { return }
      let f = style
      let line = f == .line
      let ring = f == .round
      let r = f == .pill ? h / 2 - 2 : f == .box ? 16 : min(f == .btn ? 20 : 15, h / 2 - 2)
      func j(_ k: Double) -> Double { (Pen.rnd(w + seed * 9 + k) - 0.5) * 3 }
      var curve: Curve
      if line {
        curve = [Command("M", 0, 2), Command("Q", w * 0.4, 2 + j(1), w, 2 + j(2) / 2)]
      } else if ring {
        let m = w / 2
        let b = h - 3
        let a = (m - 3) * 0.5523
        curve = [
          Command("M", m, 3), Command("C", m + a, 3, b, m - a, b, m),
          Command("C", b, m + a, m + a, b, m, b),
          Command("C", m - a, b, 3, m + a, 3, m), Command("C", 3, m - a, m - a, 3, m * 1.06, 3.5),
        ]
      } else {
        let x = w - 2
        let y = h - 2
        curve = [
          Command("M", 2 + r + j(1), 2 + j(2)), Command("L", x - r, 2 + j(3)),
          Command("Q", x + j(4) / 2, 2, x, 2 + r),
          Command("L", x + j(5), y - r), Command("Q", x, y + j(6) / 2, x - r, y),
          Command("L", 2 + r, y + j(7)),
          Command("Q", 2, y, 2, y - r), Command("L", 2 + j(8), 2 + r),
          Command("Q", 2, 2, 7 + r, 1.4),
        ]
      }
      let draw = Drawing(scheme: scheme)
      if !line { draw.draw(JiangCore.Scene(curve, on ? (ring ? "@down" : "@sel") : "@f"), ctx) }
      let pen = Pen(
        ring || f == .btn ? 1.9 : f == .pill ? 1.7 : 1.4,
        seed + w.truncatingRemainder(dividingBy: 17), 0.7)
      draw.draw(JiangCore.Scene(curve, line ? "@r" : f == .soft && !on ? "@l" : "@k", pen), ctx)
      if f == .btn {
        draw.draw(
          JiangCore.Scene(
            [
              Command("M", r, h + 1.5), Command("Q", w / 2, h + 3, w - r, h + 1),
              Command("Q", w + 1, h, w + 1.5, h - r),
            ], "@k", Pen(1.8, seed + 3, 0.5)), ctx)
      } else if ring {
        draw.draw(
          JiangCore.Scene(
            [Command("M", w * 0.2, h * 0.9), Command("Q", w / 2, h + 6, w * 0.82, h * 0.88)], "@k",
            Pen(2, 5, 0.6)), ctx)
      }
    }
  }
}
struct Mark: View {
  let name: String
  var side: Double = 30
  init(_ name: String, _ side: Double = 30) {
    self.name = name
    self.side = side
  }
  var body: some View {
    let seed: Double =
      [
        "gear": 5, "back": 5, "plane": 3, "medal": 3, "pencil": side == 22 ? 3 : 2, "friends": 4,
        "x": 1,
      ][name] ?? 1
    let b: Double = name == "x" ? 22 : 40
    Sketch(
      node: JiangCore.Scene(library.art.icons[name], "@ink", Pen(1.9, seed, 0.5)),
      box: [0, 0, b, b], controls: true
    )
    .frame(width: side, height: side)
  }
}
struct Press: ButtonStyle {
  @Environment(\.isEnabled) var enabled
  func makeBody(configuration: Configuration) -> some View {
    configuration.label.offset(y: configuration.isPressed ? 2 : 0).opacity(enabled ? 1 : 0.45)
  }
}
struct LabelButton: View {
  let title: String
  var primary = false, on = false
  let action: () -> Void
  init(_ title: String, primary: Bool = false, on: Bool = false, action: @escaping () -> Void) {
    self.title = title
    self.primary = primary
    self.on = on
    self.action = action
  }
  var body: some View {
    Button(action: action) {
      Text(title).script(primary ? 20 : 17).multilineTextAlignment(.center).fixedSize(
        horizontal: false, vertical: true
      )
      .padding(.horizontal, primary ? 22 : 14).padding(.vertical, 8)
      .frame(minWidth: primary ? 190 : 44, minHeight: primary ? 54 : 44).ink(
        primary ? .btn : .soft, 3, on: on)
    }.accessibilityAddTraits(on ? .isSelected : [])
  }
}
struct Rule: View {
  var body: some View { Border(style: .line, seed: 4, on: false).frame(height: 4) }
}
