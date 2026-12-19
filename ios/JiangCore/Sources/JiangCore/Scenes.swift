import Foundation

public struct Scene: Decodable {
  public var path: Curve?
  public var ellipse, viewBox, origin, transform: [Double]?
  public var pen: Pen?
  public var fill, stroke, cap, join: String?
  public var strokeWidth, opacity: Double?
  public var hidden: Bool?
  public var `class`: [String]?
  public var children: [Scene]?
  public init(
    _ path: Curve? = nil, _ fill: String? = nil, _ pen: Pen? = nil, transform: [Double]? = nil,
    stroke: String? = nil, width: Double? = nil, opacity: Double? = nil, hidden: Bool? = nil,
    children: [Scene]? = nil
  ) {
    self.path = path
    self.fill = fill
    self.pen = pen
    self.transform = transform
    self.stroke = stroke
    strokeWidth = width
    self.opacity = opacity
    self.hidden = hidden
    self.children = children
  }
}
public struct BadgeSpec: Codable, Hashable {
  public let shape, fill, band, deco, icon: String
}
public struct Preset: Decodable {
  public let name, tag, shape, fill, band, deco, icon: String
  public var spec: BadgeSpec {
    BadgeSpec(shape: shape, fill: fill, band: band, deco: deco, icon: icon)
  }
}
public struct Icon: Decodable {
  public let id: String, tag: String, keywords: [String], path: Curve
}
public struct Prop: Decodable {
  public let tag, act: String
  public let front, head, hand, behind: Scene?
}
public struct Art: Decodable {
  public let icons: [String: Curve], mic, plane, burst: Scene, heart, tagString: Curve
}
private struct Cats: Decodable {
  struct Look: Decodable { let scene: Scene }
  let looks: [Look], props: [Prop]
}
private struct Badges: Decodable {
  struct Rule: Decodable { let pattern, icon: String, ignoreCase: Bool }
  let outlines: [String: Curve], shapes, decos, fills, bands: [String]
  let fillByTag: [String: Int], defaultIconByTag: [String: String]
  let keywordFallback: [Rule], presets: [Preset]
}
public func tint(_ hex: String, _ k: Double) -> String {
  let n = Int(hex.dropFirst(), radix: 16) ?? 0
  let targets = k > 0 ? [255, 250, 238] : [74, 50, 32]
  return "#"
    + (0...2).map { i in
      let value = n >> (16 - i * 8) & 255
      return String(
        format: "%02x", Int((Double(value) + Double(targets[i] - value) * abs(k)).rounded()))
    }.joined()
}
struct Cuts {
  var rim = Array(repeating: Curve(), count: 5), rays = Curve()
  init(_ outline: Curve) {
    let m = Measure(outline)
    let center = Point(60, 98)
    let p = (0..<96).map { m.at(Double($0) / 96 * m.length) }
    func polygon(_ points: [Point]) -> Curve {
      points.enumerated().map { Command($0.offset == 0 ? "M" : "L", $0.element.x, $0.element.y) }
        + [Command("Z")]
    }
    for i in 0..<96 {
      let a = p[i]
      let b = p[(i + 1) % 96]
      let l = max(a.distance(b), 1e-10)
      var nx = (b.y - a.y) / l
      var ny = (a.x - b.x) / l
      if nx * (a.x - 60) + ny * (a.y - 98) < 0 {
        nx = -nx
        ny = -ny
      }
      let tone = min(4, max(0, Int((1 - 0.5 * nx - 0.866 * ny) * 2.5)))
      rim[tone] += polygon([a, b, center.mix(b, 0.78), center.mix(a, 0.78)])
      if i % 8 == 0 { rays += polygon([center] + (i...i + 4).map { center.mix(p[$0], 0.76) }) }
    }
  }
}

public final class Catalog {
  public static let shared = try! Catalog()
  public let art: Art, icons: [Icon], cats: [Scene], props: [Prop], presets: [Preset]
  private let badges: Badges, ribbons: [Scene]
  let cuts: [String: Cuts]
  public init() throws {
    func load<T: Decodable>(_ name: String) throws -> T {
      guard let url = Bundle.module.url(forResource: name, withExtension: "json") else {
        throw CocoaError(.fileNoSuchFile)
      }
      return try JSONDecoder().decode(T.self, from: Data(contentsOf: url))
    }
    art = try load("art")
    icons = try load("icons")
    ribbons = try load("ribbon")
    let c: Cats = try load("cat")
    cats = c.looks.map(\.scene)
    props = c.props
    badges = try load("badge")
    presets = badges.presets
    cuts = badges.outlines.mapValues(Cuts.init)
  }
  public func choices(_ tag: String) -> [String] { presets.filter { $0.tag == tag }.map(\.name) }
  public func spec(_ name: String, tag: String, salt: Int = 0, icon: String? = nil) -> BadgeSpec {
    if salt == 0, let p = presets.first(where: { $0.name == name }) { return p.spec }
    let h = name.utf16.reduce(salt * 37 + 7) { ($0 * 31 + Int($1)) % 99991 }
    let hits = icons.filter { i in i.keywords.contains { name.contains($0) } }
    let fallback = badges.keywordFallback.first { r in
      name.range(
        of: r.pattern,
        options: r.ignoreCase ? [.regularExpression, .caseInsensitive] : .regularExpression) != nil
    }
    let chosen = icon.flatMap { id in icons.first { $0.id == id }?.id }
    let local =
      hits.isEmpty
      ? (fallback?.icon ?? badges.defaultIconByTag[tag] ?? "star") : hits[salt % hits.count].id
    return BadgeSpec(
      shape: badges.shapes[h % 9], fill: badges.fills[badges.fillByTag[tag] ?? 5],
      band: badges.bands[(h >> 4) % 6], deco: badges.decos[(h >> 3) % 4], icon: chosen ?? local)
  }
  public func medal(_ sp: BadgeSpec, weight w: Double = 1, back: Bool = false, ribbon: Bool = false)
    -> Scene
  {
    guard let e = badges.outlines[sp.shape], let cut = cuts[sp.shape] else { return Scene() }
    let flat = ["hex", "shield", "star", "flower"].contains(sp.shape)
    let c = sp.fill
    func scale(_ k: Double) -> [Double] { [k, 0, 0, k, 60 - 60 * k, 98 - 98 * k] }
    let down: [Double] = [1, 0, 0, 1, 0, 7]
    let line = Pen(2 * w + 0.2, 5, 0.5, br: 0)
    var layers = ribbon ? ribbons : []
    if ribbon {
      layers[1].fill = sp.band
      layers[3].pen = Pen(1.9 * w + 0.2, 5, 0.6, br: 0)
    }
    layers += [
      Scene(e, transform: down, stroke: "@halo", width: 7), Scene(e, stroke: "@halo", width: 7),
      Scene(e, tint(c, -0.55), transform: down), Scene(e, "@ink", line, transform: down),
      Scene(e, tint(c, 0.12)),
    ]
    for (i, path) in cut.rim.enumerated() where !path.isEmpty {
      let col = tint(c, [-0.42, -0.18, 0.12, 0.46, 0.78][i])
      layers.append(Scene(path, col, stroke: col, width: 0.5))
    }
    layers += [
      Scene(e, "@ink", line), Scene(e, tint(c, -0.5), transform: scale(0.79)),
      Scene(e, tint(c, back ? 0.2 : -0.12), transform: scale(0.745)),
      Scene(cut.rays, tint(c, back ? 0.4 : 0.14)), Scene(e, "@ink", line, transform: scale(0.78)),
    ]
    if sp.deco == "double" {
      layers.append(Scene(e, "@ink", line, transform: scale(0.89), opacity: 0.5))
    }
    if !flat {
      var ticks = Curve()
      for i in 0..<16 {
        let a = Double(i) * Double.pi / 8
        let x = cos(a)
        let y = sin(a)
        if sp.deco == "dots" {
          var dot = Scene(nil, "@ink")
          dot.ellipse = [60 + 38 * x, 98 + 38 * y, 1.4, 1.4]
          layers.append(dot)
        }
        ticks += [
          Command("M", 60 + 36.2 * x, 98 + 36.2 * y), Command("L", 60 + 40 * x, 98 + 40 * y),
        ]
      }
      if sp.deco == "ticks" { layers.append(Scene(ticks, "@ink", Pen(1.4, 2, 0.1))) }
    }
    if !back {
      let path = icons.first { $0.id == sp.icon }?.path ?? icons[0].path
      func pen(_ n: Double) -> Pen { Pen(n * pow(w, 0.4), 3, 0.5, br: 0) }
      layers.append(
        Scene(
          transform: [1.08, 0, 0, 1.08, 34.08, sp.shape == "shield" ? 68.08 : 72.08],
          children: [
            Scene(path, tint(c, -0.62), pen(6.4), transform: [1, 0, 0, 1, 0.8, 2]),
            Scene(path, "#1e1b18", pen(6)), Scene(path, "#fff4dc", pen(3.1)),
          ]))
    }
    layers.append(
      Scene(
        [
          Command("M", 29, 78), Command("Q", 36, 66, 49, 62), Command("M", 27, 85),
          Command("L", 26, 89),
        ],
        "#fffdf7", Pen(2.6 * w, 4, 0.3, br: 0), opacity: 0.9, hidden: flat))
    return Scene(children: layers)
  }
}

extension Catalog {
  public func accepts(_ s: BadgeSpec) -> Bool {
    badges.shapes.contains(s.shape) && badges.fills.contains(s.fill)
      && badges.bands.contains(s.band) && badges.decos.contains(s.deco)
      && icons.contains { $0.id == s.icon }
  }
}
