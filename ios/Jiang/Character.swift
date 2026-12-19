import JiangCore
import SwiftUI

extension Drawing {
  func pose(_ key: String, _ node: JiangCore.Scene, _ c: inout GraphicsContext) -> Bool {
    let time = still ? 0 : t
    func phase(_ d: Double, _ delay: Double = 0) -> Double {
      max(0, time - delay).truncatingRemainder(dividingBy: d) / d
    }
    func wave(_ d: Double, _ a: Double, _ b: Double) -> Double {
      still ? (a + b) / 2 : a + (b - a) * (1 - cos(time * Double.pi / d)) / 2
    }
    func pivot(_ x: Double, _ y: Double, _ degrees: Double = 0, _ sx: Double = 1, _ sy: Double = 1)
    {
      c.translateBy(x: x, y: y)
      c.rotate(by: .degrees(degrees))
      c.scaleBy(x: sx, y: sy)
      c.translateBy(x: -x, y: -y)
    }
    let joy = mood == "happy" || act == "a1" || act == "a3"
    let sleep = act == "a4"
    let arms = mood == "happy" || mood == "catch" || act == "a5" || act == "a7"
    switch key {
    case "c-all":
      if mood == "happy", time < 1.56, !still {
        let u = phase(0.52)
        let leap = max(0, sin((u - 0.16) / 0.84 * Double.pi))
        let squash = max(0, 1 - abs(u - 0.12) * 7)
        c.translateBy(x: 0, y: -20 * leap)
        pivot(76, 158, 0, 1 + 0.05 * squash, 1 - 0.06 * squash)
      } else if act == "a3" {
        pivot(76, 158, wave(1.1, -5, 5))
      } else if act == "a5" {
        c.translateBy(x: 0, y: wave(0.24, 0, -9))
        pivot(76, 158, wave(0.24, -4, 4))
      }
    case "c-tail":
      if let p = node.origin {
        pivot(p[0], p[1], wave(mood == "happy" ? 0.25 : mood == "listen" ? 0.45 : 2.6, -4, 7))
      }
    case "c-head":
      var a = 0.0
      var y = 0.0
      if mood == "listen" { a = wave(1.3, -8, 5) }
      if mood == "nope", time < 0.8, !still { a = 4 * sin(time * Double.pi / 0.16) }
      switch act {
      case "a0":
        a = wave(2.4, -3, 3)
        y = wave(2.4, 3, 5)
      case "a1": y = wave(0.46, 0, 11)
      case "a2": a = wave(0.9, -8, 5)
      case "a4":
        let u = phase(2.8)
        a = u < 0.7 ? u * 9 / 0.7 : u < 0.78 ? 9 - (u - 0.7) * 137.5 : (u - 1) * 2 / 0.22
        y = a * 8 / 9
      case "a6": a = wave(1.6, -8, 5)
      case "a7": a = wave(1, -7, 7)
      default: break
      }
      c.translateBy(x: 0, y: y)
      pivot(76, 98, a)
    case "eye":
      if joy || sleep { return false }
      let blink = max(0, 1 - abs(phase(4.6) * 4.6 - 4.4) / 0.14)
      pivot(74, 65, 0, 1, 1 - blink * 0.92)
    case "joy": return joy
    case "zz": return sleep
    case "ra", "la":
      let right = key == "ra"
      guard arms || (right && act == "a6") else { return false }
      var a = wave(act == "a6" ? 1 : act == "a7" ? 0.5 : 0.26, -7, 9)
      if mood == "catch" { a = 0 }
      if act == "a5" { a = right ? wave(0.24, -16, 26) : wave(0.24, 26, -16) }
      pivot(right ? 108 : 44, 128, a)
    case "beat":
      let v = wave(0.55, 1, 1.09)
      pivot(74, 118, 0, v, v)
    case "flip": pivot(74, 120, 0, cos(max(0, phase(2.4) - 0.45) / 0.55 * Double.pi), 1)
    case "tp1", "tp2": c.translateBy(x: 0, y: key == "tp1" ? wave(0.17, -6, 3) : wave(0.17, 3, -6))
    case "stm", "z1", "z2", "drop":
      if !still {
        let u = phase(key == "stm" ? 1.5 : key == "drop" ? 0.7 : 2.8, key == "z2" ? 1.4 : 0)
        c.opacity *= sin(u * Double.pi)
        if key == "stm" {
          c.translateBy(x: 0, y: 8 - u * 16)
        } else if key == "drop" {
          c.translateBy(x: 3 * u, y: 18 * u)
        } else {
          c.translateBy(x: 15 * u, y: -22 * u)
        }
      }
    case "bfly":
      let points = [Point(0, 0), Point(34, -9), Point(62, 6), Point(26, 12), Point(0, 0)]
      let z = phase(4.2) * 4
      let i = Int(z)
      let p = points[i].mix(points[i + 1], z - Double(i))
      c.translateBy(x: p.x, y: p.y)
    case "wing": pivot(22, 8, 0, wave(0.16, 1, 0.35), 1)
    default: break
    }
    return true
  }
}
final class MedalCache {
  struct Key: Hashable { let spec: BadgeSpec, weight: Double, back: Bool, ribbon: Bool }
  static let shared = MedalCache()
  var scenes = [Key: JiangCore.Scene]()
  func get(_ spec: BadgeSpec, _ weight: Double, _ back: Bool = false, _ ribbon: Bool = false)
    -> JiangCore.Scene
  {
    let key = Key(spec: spec, weight: weight, back: back, ribbon: ribbon)
    if let old = scenes[key] { return old }
    let node = library.medal(spec, weight: weight, back: back, ribbon: ribbon)
    if scenes.count >= 140 { scenes.removeAll() }
    scenes[key] = node
    return node
  }
}
struct Medal: View {
  let spec: BadgeSpec
  var width: Double = 84, weight: Double = 1, back = false, fixedHalo = false
  var body: some View {
    Sketch(node: MedalCache.shared.get(spec, weight, back), box: [8, 46, 104, 108], fixedHalo: fixedHalo)
      .frame(width: width, height: width * 108 / 104)
  }
}
struct Cat: View {
  @Environment(\.colorScheme) var scheme
  @Environment(\.accessibilityReduceMotion) var still
  var seed: Int, width: Double, mood = "", tag: String? = nil, badge: BadgeSpec? = nil,
    interactive = true
  @State private var start = Date()
  @State private var tap: Date?
  var body: some View {
    let ribbon = badge.map { MedalCache.shared.get($0, 0.9, false, true) }
    TimelineView(.animation(minimumInterval: 1 / 30, paused: still)) { frame in
      let elapsed = frame.date.timeIntervalSince(tap ?? .distantPast)
      let happy = elapsed < 1.6
      let feeling = happy ? "happy" : mood
      let prop = feeling.isEmpty ? library.props.first { $0.tag == tag } : nil
      let t = happy ? elapsed : max(0, frame.date.timeIntervalSince(start))
      Canvas { ctx, size in
        Drawing(
          scheme: scheme, mood: feeling, act: prop?.act ?? "", t: t, still: still, prop: prop,
          ribbon: ribbon
        )
        .render(library.cats[min(26, max(0, seed))], ctx, size)
      }
      .overlay(alignment: .topTrailing) {
        if elapsed < 1.2 && !still {
          Sketch(
            node: JiangCore.Scene(library.art.heart, "@b", Pen(2.5, 2, 0.6)), box: [0, 0, 48, 48]
          )
          .frame(width: 28, height: 28).offset(y: -34 * elapsed / 1.2).opacity(1 - elapsed / 1.2)
        }
      }
    }
    .frame(width: width, height: width * 168 / 150).contentShape(Rectangle())
    .onChange(of: mood) {
      start = Date()
      tap = nil
    }
    .onTapGesture { if interactive && !still { tap = Date() } }
    .accessibilityElement(children: .ignore).accessibilityLabel("小猫")
  }
}
struct Plane: View {
  var width: Double
  var body: some View {
    Sketch(node: library.art.plane).frame(width: width, height: width * 92 / 120)
  }
}
#if DEBUG
  struct Gallery: View {
    var body: some View {
      ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 94))]) {
          ForEach(0..<27, id: \.self) { Cat(seed: $0, width: 90) }
          ForEach(library.props, id: \.tag) { Cat(seed: 2, width: 90, tag: $0.tag) }
          ForEach(["happy", "listen", "catch", "nope"], id: \.self) {
            Cat(seed: 2, width: 90, mood: $0)
          }
          ForEach(library.presets, id: \.name) { Medal(spec: $0.spec) }
          ForEach(library.icons, id: \.id) {
            Sketch(node: JiangCore.Scene($0.path, "@k", Pen(2, 3, 0.5)), box: [0, 0, 48, 48]).frame(
              width: 50, height: 50)
          }
          ForEach(library.art.icons.keys.sorted(), id: \.self) {
            Mark($0).frame(width: 46, height: 46).ink()
          }
        }
        LabelButton("就叫这个", primary: true) {}
        Plane(width: 150)
      }
    }
  }
#endif
#if DEBUG
  #Preview("Gallery") { Gallery().background(Color(hex: "#faf6ec")) }
#endif
