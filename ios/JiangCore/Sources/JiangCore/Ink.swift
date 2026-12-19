import Foundation

public struct Point: Equatable {
  public var x, y: Double
  public init(_ x: Double, _ y: Double) {
    self.x = x
    self.y = y
  }
  public func mix(_ b: Self, _ t: Double) -> Self { Point(x + (b.x - x) * t, y + (b.y - y) * t) }
  func distance(_ p: Point) -> Double { hypot(p.x - x, p.y - y) }
}

public struct Command: Decodable, Hashable {
  public let op: String
  public let v: [Double]
  public init(_ op: String, _ values: Double...) {
    self.op = op
    v = values
  }
  public init(from decoder: Decoder) throws {
    var a = try decoder.unkeyedContainer()
    op = try a.decode(String.self)
    var values = [Double]()
    while !a.isAtEnd { values.append(try a.decode(Double.self)) }
    guard ["M": 2, "L": 2, "C": 6, "Q": 4, "Z": 0][op] == values.count else {
      throw DecodingError.dataCorruptedError(in: a, debugDescription: "Invalid path")
    }
    v = values
  }
}
public typealias Curve = [Command]

struct Measure {
  private var points = [Point]()
  private var lengths = [Double]()
  var length: Double { lengths.last ?? 0 }
  init(_ path: Curve, steps: Int = 128) {
    var start = Point(0, 0)
    for cmd in path {
      let v = cmd.v
      switch cmd.op {
      case "Z": add(start)
      case "M":
        start = Point(v[0], v[1])
        add(start)
      case "L": add(Point(v[0], v[1]))
      default:
        let a = points.last ?? start
        let b = Point(v[0], v[1])
        let c = Point(v[2], v[3])
        let d = v.count == 6 ? Point(v[4], v[5]) : nil
        for i in 1...steps {
          let t = Double(i) / Double(steps)
          let m = b.mix(c, t)
          let q = a.mix(b, t).mix(m, t)
          add(d.map { q.mix(m.mix(c.mix($0, t), t), t) } ?? q)
        }
      }
    }
  }
  private mutating func add(_ p: Point) {
    lengths.append(length + (points.last?.distance(p) ?? 0))
    points.append(p)
  }
  func at(_ distance: Double) -> Point {
    guard !points.isEmpty else { return Point(0, 0) }
    let d = max(0, min(length, distance))
    var a = 0
    var b = points.count - 1
    while b - a > 1 {
      let m = (a + b) / 2
      if lengths[m] <= d { a = m } else { b = m }
    }
    let l = lengths[b] - lengths[a]
    return points[a].mix(points[b], l == 0 ? 0 : (d - lengths[a]) / l)
  }
}

public struct Pen: Decodable, Hashable {
  public let w, s, gap, j, k, br: Double
  public init(
    _ w: Double = 1.7, _ s: Double = 1, _ j: Double = 0.8, br: Double = 1, gap: Double = 0,
    k: Double = 1
  ) {
    self.w = w
    self.s = s
    self.j = j
    self.br = br
    self.gap = gap
    self.k = k
  }
  public static func rnd(_ seed: Double) -> Double {
    let x = sin(seed * 127.1 + 311.7) * 43758.5453
    return x - floor(x)
  }
  static func noise(_ t: Double, _ s: Double) -> Double {
    let i = floor(t)
    let f = t - i
    let u = f * f * (3 - 2 * f)
    return (rnd(i + s * 57) * (1 - u) + rnd(i + 1 + s * 57) * u) * 2 - 1
  }
  public func polygons(_ path: Curve) -> [[Point]] {
    var subs = [Curve]()
    var out = [[Point]]()
    for cmd in path {
      if cmd.op == "M" { subs.append([]) }
      if !subs.isEmpty { subs[subs.count - 1].append(cmd) }
    }
    for (n, sub) in subs.enumerated() {
      let m = Measure(sub, steps: 64)
      let l = m.length * (1 - gap)
      guard l > 0 else { continue }
      let step = max(2 * k, min(5 * k, l / 6))
      let count = max(2, Int(ceil(l / step - 1e-6)))
      let q = s * 13 + Double(n) * 7
      let cut = br != 0 && l > 90 * k && Self.rnd(q) > 0.55 ? 0.2 + Self.rnd(q + 1) * 0.6 : -1
      var left = [Point]()
      var right = [Point]()
      func flush() {
        if left.count > 1 { out.append(left + right.reversed()) }
        left = []
        right = []
      }
      for i in 0...count {
        let d = Double(i) / Double(count) * l
        if cut > 0 && abs(d - cut * l) < 2.6 * k {
          flush()
          continue
        }
        let p = m.at(d)
        let e = m.at(d + 0.6)
        let o = m.at(d - 0.6)
        let norm = e.distance(o)
        let length = norm == 0 ? 1 : norm
        let nx = -(e.y - o.y) / length
        let ny = (e.x - o.x) / length
        let off = Self.noise(d / (15 * k), q) * j * k
        let h =
          w * k / 2 * (0.72 + 0.38 * Self.noise(d / (26 * k), q + 3))
          * (i == 0 || i == count ? 0.45 : 1)
        left.append(Point(p.x + nx * (off + h), p.y + ny * (off + h)))
        right.append(Point(p.x + nx * (off - h), p.y + ny * (off - h)))
      }
      flush()
    }
    return out
  }
}
