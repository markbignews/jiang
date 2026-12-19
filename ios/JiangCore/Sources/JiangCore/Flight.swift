import CoreGraphics
import Foundation

// 纸飞机的三段飞行，从 docs/ref/badge-flight-reference.mjs 移植。
// 不要换成 withAnimation、.offset、spring 或 keyframeAnimator：位置、朝向和奖章摆动都要逐帧算。

public struct FlightFrame: Equatable {
  public var x: Double, y: Double
  public var degrees: Double  // 顺时针为正，与 SwiftUI 相同
  public var point: CGPoint { CGPoint(x: x, y: y) }
}

public struct Flight {
  public enum Ease {
    case takeoff, deliver, pickup
    public func callAsFunction(_ t: Double) -> Double {
      switch self {
      case .takeoff: return 0.35 * t + 0.65 * t * t * (3 - 2 * t)
      case .deliver: return t + 0.05 * sin(2 * .pi * t)
      case .pickup: return t - 0.05 * sin(2 * .pi * t)
      }
    }
  }
  public struct Cubic { public var a: CGPoint, b: CGPoint, to: CGPoint }
  public struct Drop {
    public var from: FlightFrame, to: CGPoint, vx: Double, startWidth: Double, endWidth: Double
  }

  public let duration: Double
  public let planeWidth: Double
  public let badgeWidth: Double
  public let ease: Ease
  public let start: CGPoint
  public let curves: [Cubic]
  public let length: Double
  public let plane: [FlightFrame]
  public let badge: [FlightFrame]  // 没有奖章时为空
  public let pickupTime: Double?  // 从这一刻起，飞机钩住奖章，细绳出现
  public let drop: Drop?  // 松开后的下落，共 0.56 秒
  public static let dropDuration = 0.56

  public var releaseTime: Double { Double(max(0, badge.count - 1)) * step }
  private var step: Double { duration / Double(plane.count - 1) }

  // MARK: 三段

  /// center 是纸条中心，W 是画面宽。
  public static func takeoff(center c: CGPoint, W: Double) -> Flight {
    let x = c.x
    let y = c.y
    return Flight(
      start: c,
      curves: [
        cubic(x + 40, y + 64, W * 0.86, y + 56, W * 0.86, y - 36),
        cubic(W * 0.86, y - 150, W * 0.4, y - 135, W * 0.45, y - 40),
        cubic(W * 0.52, y + 52, W * 0.8, y - 50, W + 110, y - 250),
      ], duration: 2.1, planeWidth: 92, ease: .takeoff)
  }

  /// cat 是小猫在画面里的外框（宽高比 150:168）。
  public static func deliver(cat: CGRect, W: Double) -> Flight {
    let x = cat.minX + cat.width * 0.507
    let y = cat.minY - 64
    return Flight(
      start: CGPoint(x: -90, y: y - 130),
      curves: [
        cubic(W * 0.1, y - 100, x - 110, y, x, y),
        cubic(x + 110, y, W * 0.85, y - 70, W + 110, y - 170),
      ], duration: 2.6, planeWidth: 104, ease: .deliver, badgeWidth: 68,
      landing: CGPoint(x: x, y: cat.minY + cat.height * 0.575), landingWidth: cat.width * 0.32)
  }

  /// hook 是奖章上沿的挂点：小猫中线，小猫顶边往上 56。
  public static func pickup(hook h: CGPoint, W: Double) -> Flight {
    let x = h.x
    let y = h.y
    return Flight(
      start: CGPoint(x: -90, y: y - 130),
      curves: [
        cubic(W * 0.05, y - 110, x - 110, y - 22, x, y - 22),
        cubic(x + 110, y - 22, W * 0.82, y - 100, W + 130, y - 300),
      ], duration: 2.4, planeWidth: 116, ease: .pickup, badgeWidth: 83, hold: h)
  }

  private static func cubic(
    _ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ x: Double, _ y: Double
  ) -> Cubic {
    Cubic(a: CGPoint(x: ax, y: ay), b: CGPoint(x: bx, y: by), to: CGPoint(x: x, y: y))
  }

  // MARK: 计算

  init(
    start: CGPoint, curves: [Cubic], duration: Double, planeWidth w: Double, ease: Ease,
    badgeWidth: Double = 0, hold: CGPoint? = nil, landing: CGPoint? = nil, landingWidth: Double = 0
  ) {
    let ruler = Ruler(start: start, curves: curves)
    let n = Int((duration * 1000 / 16.7).rounded())
    let dt = duration / Double(n)
    var frames: [FlightFrame] = []
    var hooks: [Spot] = []
    for i in 0...n {
      let d = ruler.length * ease(Double(i) / Double(n))
      let p = ruler.point(at: d)
      let f = ruler.point(at: d + 2)
      let b = ruler.point(at: d - 2)
      var g: Double = atan2(f.y - b.y, f.x - b.x) * 180 / .pi + 26  // 飞机图本身机头朝右上 26°
      if let last = frames.last?.degrees {
        while g - last > 180 { g -= 360 }
        while g - last < -180 { g += 360 }
      }
      frames.append(FlightFrame(x: p.x, y: p.y, degrees: g))
      let q = g * .pi / 180
      let bx = -0.02 * w
      let by = 0.19 * w
      hooks.append(Spot(x: p.x + bx * cos(q) - by * sin(q), y: p.y + bx * sin(q) + by * cos(q)))
    }

    let grip = hold.map { Spot(x: Double($0.x), y: Double($0.y)) }
    let landX = Double(landing?.x ?? 0)
    var swing: [FlightFrame] = []
    var near = 0
    var fall: Drop?
    if badgeWidth > 0 {
      func clamp(_ v: Double, _ m: Double) -> Double { max(-m, min(m, v)) }
      if let grip {
        let gaps = hooks.map { hypot($0.x - grip.x, $0.y - grip.y) }
        near = min(gaps.indices.min { gaps[$0] < gaps[$1] } ?? 0, n - 1)
      }
      var end = n
      if landing != nil { end = max(2, hooks.firstIndex(where: { $0.x >= landX - 34 }) ?? n) }
      var f = 0.0
      var v: Double = grip == nil ? 0 : clamp(-(hooks[near + 1].x - hooks[near].x) / dt / 70, 8)
      for i in 0...end {
        var p = hooks[i]
        if let grip, i < near {
          p = grip
        } else {
          let a: Double =
            i > 0 && i < n ? (hooks[i + 1].x - 2 * hooks[i].x + hooks[i - 1].x) / dt / dt : 0
          let pull = clamp(a / 70, 60)
          for _ in 0..<4 {
            v += (-55 * sin(f) - pull * cos(f) - 2.2 * v) * dt / 4
            f = clamp(f + v * dt / 4, 0.95)
          }
          if let grip {
            let z = max(0, 1 - Double(i - near) / 9)
            p.x += (grip.x - hooks[near].x) * z
            p.y += (grip.y - hooks[near].y) * z
          }
        }
        swing.append(FlightFrame(x: p.x, y: p.y, degrees: -f * 57.3))
      }
      if let landing {
        fall = Drop(
          from: swing[end], to: landing, vx: (hooks[end].x - hooks[end - 1].x) / dt,
          startWidth: badgeWidth, endWidth: landingWidth)
      }
    }
    self.start = start
    self.curves = curves
    self.duration = duration
    self.ease = ease
    self.planeWidth = w
    self.badgeWidth = badgeWidth
    length = ruler.length
    plane = frames
    badge = swing
    drop = fall
    pickupTime = hold == nil ? nil : Double(near) * dt
  }

  // MARK: 按时间取值

  public func planeFrame(at t: Double) -> FlightFrame? {
    t >= 0 && t < duration ? sample(plane, t) : nil
  }

  /// 返回奖章的位置、宽度，和要不要画细绳。
  public func badgeFrame(at t: Double) -> (frame: FlightFrame, width: Double, string: Bool)? {
    guard t >= 0, !badge.isEmpty else { return nil }
    if t < releaseTime { return (sample(badge, t), badgeWidth, t >= (pickupTime ?? 0)) }
    guard let drop, t < releaseTime + Self.dropDuration else { return nil }
    let u = (t - releaseTime) / Self.dropDuration
    let h = u * u * (3 - 2 * u)
    let r = 1 - u
    let toX = Double(drop.to.x)
    let toY = Double(drop.to.y)
    let x: Double =
      drop.from.x + (toX - drop.from.x) * h + drop.vx * Self.dropDuration * u * r * r * 0.6
    let y: Double = drop.from.y + (toY - drop.from.y) * u * u
    return (
      FlightFrame(x: x, y: y, degrees: drop.from.degrees * r * r),
      drop.startWidth + (drop.endWidth - drop.startWidth) * h, false
    )
  }

  private func sample(_ list: [FlightFrame], _ t: Double) -> FlightFrame {
    let k = min(max(t / step, 0), Double(list.count - 1))
    let i = min(Int(k), list.count - 2)
    let u = k - Double(i)
    let a = list[i]
    let b = list[i + 1]
    return FlightFrame(
      x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u,
      degrees: a.degrees + (b.degrees - a.degrees) * u)
  }
}

private struct Spot { var x: Double, y: Double }

/// 按长度在曲线上取点。
private struct Ruler {
  private var points: [Spot]
  private var distance: [Double] = [0]
  var length: Double { distance[distance.count - 1] }

  init(start: CGPoint, curves: [Flight.Cubic]) {
    var from = Spot(x: Double(start.x), y: Double(start.y))
    points = [from]
    for c in curves {
      let a = Spot(x: Double(c.a.x), y: Double(c.a.y))
      let b = Spot(x: Double(c.b.x), y: Double(c.b.y))
      let to = Spot(x: Double(c.to.x), y: Double(c.to.y))
      for i in 1...128 {
        let t = Double(i) / 128
        let m = 1 - t
        let k0 = m * m * m
        let k1 = 3 * m * m * t
        let k2 = 3 * m * t * t
        let k3 = t * t * t
        let x: Double = k0 * from.x + k1 * a.x + k2 * b.x + k3 * to.x
        let y: Double = k0 * from.y + k1 * a.y + k2 * b.y + k3 * to.y
        let last = points[points.count - 1]
        let total = length + hypot(x - last.x, y - last.y)
        distance.append(total)
        points.append(Spot(x: x, y: y))
      }
      from = to
    }
  }

  func point(at raw: Double) -> Spot {
    let d = max(0, min(length, raw))
    var a = 0
    var b = points.count - 1
    while b - a > 1 {
      let m = (a + b) / 2
      if distance[m] <= d { a = m } else { b = m }
    }
    let span = distance[b] - distance[a]
    let t = span > 0 ? (d - distance[a]) / span : 0
    return Spot(
      x: points[a].x + (points[b].x - points[a].x) * t,
      y: points[a].y + (points[b].y - points[a].y) * t)
  }
}
