import SwiftUI

// 纸飞机的三段飞行，从 docs/ref/badge-flight-reference.mjs 移植。
// 不要换成 withAnimation、.offset、spring 或 keyframeAnimator：位置、朝向和奖章摆动都要逐帧算。

struct FlightFrame: Equatable {
    var x: Double, y: Double
    var degrees: Double // 顺时针为正，与 SwiftUI 相同
    var point: CGPoint { CGPoint(x: x, y: y) }
}

struct Flight {
    enum Ease {
        case takeoff, deliver, pickup
        func callAsFunction(_ t: Double) -> Double {
            switch self {
            case .takeoff: return 0.35 * t + 0.65 * t * t * (3 - 2 * t)
            case .deliver: return t + 0.05 * sin(2 * .pi * t)
            case .pickup: return t - 0.05 * sin(2 * .pi * t)
            }
        }
    }
    struct Cubic { var a: CGPoint, b: CGPoint, to: CGPoint }
    struct Drop { var from: FlightFrame, to: CGPoint, vx: Double, startWidth: Double, endWidth: Double }

    let duration: Double
    let planeWidth: Double
    let badgeWidth: Double
    let ease: Ease
    let start: CGPoint
    let curves: [Cubic]
    let length: Double
    let plane: [FlightFrame]
    let badge: [FlightFrame]      // 没有奖章时为空
    let pickupTime: Double?       // 从这一刻起，飞机钩住奖章，细绳出现
    let drop: Drop?               // 松开后的下落，共 0.56 秒
    static let dropDuration = 0.56

    var releaseTime: Double { Double(max(0, badge.count - 1)) * step }
    private var step: Double { duration / Double(plane.count - 1) }

    // MARK: 三段

    /// center 是纸条中心，W 是画面宽。
    static func takeoff(center c: CGPoint, W: Double) -> Flight {
        let x = c.x, y = c.y
        return Flight(start: c, curves: [
            cubic(x + 40, y + 64, W * 0.86, y + 56, W * 0.86, y - 36),
            cubic(W * 0.86, y - 150, W * 0.4, y - 135, W * 0.45, y - 40),
            cubic(W * 0.52, y + 52, W * 0.8, y - 50, W + 110, y - 250),
        ], duration: 2.1, planeWidth: 92, ease: .takeoff)
    }

    /// cat 是小猫在画面里的外框（宽高比 150:168）。
    static func deliver(cat: CGRect, W: Double) -> Flight {
        let x = cat.minX + cat.width * 0.507, y = cat.minY - 64
        return Flight(start: CGPoint(x: -90, y: y - 130), curves: [
            cubic(W * 0.1, y - 100, x - 110, y, x, y),
            cubic(x + 110, y, W * 0.85, y - 70, W + 110, y - 170),
        ], duration: 2.6, planeWidth: 104, ease: .deliver, badgeWidth: 68,
           landing: CGPoint(x: x, y: cat.minY + cat.height * 0.575), landingWidth: cat.width * 0.32)
    }

    /// hook 是奖章上沿的挂点：小猫中线，小猫顶边往上 56。
    static func pickup(hook h: CGPoint, W: Double) -> Flight {
        let x = h.x, y = h.y
        return Flight(start: CGPoint(x: -90, y: y - 130), curves: [
            cubic(W * 0.05, y - 110, x - 110, y - 22, x, y - 22),
            cubic(x + 110, y - 22, W * 0.82, y - 100, W + 130, y - 300),
        ], duration: 2.4, planeWidth: 116, ease: .pickup, badgeWidth: 83, hold: h)
    }

    private static func cubic(_ ax: Double, _ ay: Double, _ bx: Double, _ by: Double, _ x: Double, _ y: Double) -> Cubic {
        Cubic(a: CGPoint(x: ax, y: ay), b: CGPoint(x: bx, y: by), to: CGPoint(x: x, y: y))
    }

    // MARK: 计算

    init(start: CGPoint, curves: [Cubic], duration: Double, planeWidth w: Double, ease: Ease,
         badgeWidth: Double = 0, hold: CGPoint? = nil, landing: CGPoint? = nil, landingWidth: Double = 0) {
        let ruler = Ruler(start: start, curves: curves)
        let n = Int((duration * 1000 / 16.7).rounded()), dt = duration / Double(n)
        var frames: [FlightFrame] = [], hooks: [Spot] = []
        for i in 0...n {
            let d = ruler.length * ease(Double(i) / Double(n))
            let p = ruler.point(at: d), f = ruler.point(at: d + 2), b = ruler.point(at: d - 2)
            var g: Double = atan2(f.y - b.y, f.x - b.x) * 180 / .pi + 26 // 飞机图本身机头朝右上 26°
            if let last = frames.last?.degrees {
                while g - last > 180 { g -= 360 }
                while g - last < -180 { g += 360 }
            }
            frames.append(FlightFrame(x: p.x, y: p.y, degrees: g))
            let q = g * .pi / 180, bx = -0.02 * w, by = 0.19 * w
            hooks.append(Spot(x: p.x + bx * cos(q) - by * sin(q), y: p.y + bx * sin(q) + by * cos(q)))
        }

        let grip = hold.map { Spot(x: Double($0.x), y: Double($0.y)) }
        let landX = Double(landing?.x ?? 0)
        var swing: [FlightFrame] = [], near = 0, fall: Drop?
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
                    let a: Double = i > 0 && i < n ? (hooks[i + 1].x - 2 * hooks[i].x + hooks[i - 1].x) / dt / dt : 0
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
                fall = Drop(from: swing[end], to: landing, vx: (hooks[end].x - hooks[end - 1].x) / dt,
                            startWidth: badgeWidth, endWidth: landingWidth)
            }
        }
        self.start = start; self.curves = curves; self.duration = duration; self.ease = ease
        self.planeWidth = w; self.badgeWidth = badgeWidth
        length = ruler.length; plane = frames; badge = swing; drop = fall
        pickupTime = hold == nil ? nil : Double(near) * dt
    }

    // MARK: 按时间取值

    func planeFrame(at t: Double) -> FlightFrame? {
        t >= 0 && t < duration ? sample(plane, t) : nil
    }

    /// 返回奖章的位置、宽度，和要不要画细绳。
    func badgeFrame(at t: Double) -> (frame: FlightFrame, width: Double, string: Bool)? {
        guard t >= 0, !badge.isEmpty else { return nil }
        if t < releaseTime { return (sample(badge, t), badgeWidth, t >= (pickupTime ?? 0)) }
        guard let drop, t < releaseTime + Self.dropDuration else { return nil }
        let u = (t - releaseTime) / Self.dropDuration, h = u * u * (3 - 2 * u), r = 1 - u
        let toX = Double(drop.to.x), toY = Double(drop.to.y)
        let x: Double = drop.from.x + (toX - drop.from.x) * h + drop.vx * Self.dropDuration * u * r * r * 0.6
        let y: Double = drop.from.y + (toY - drop.from.y) * u * u
        return (FlightFrame(x: x, y: y, degrees: drop.from.degrees * r * r),
                drop.startWidth + (drop.endWidth - drop.startWidth) * h, false)
    }

    var path: Path {
        Path { p in
            p.move(to: start)
            for c in curves { p.addCurve(to: c.to, control1: c.a, control2: c.b) }
        }
    }

    private func sample(_ list: [FlightFrame], _ t: Double) -> FlightFrame {
        let k = min(max(t / step, 0), Double(list.count - 1)), i = min(Int(k), list.count - 2), u = k - Double(i)
        let a = list[i], b = list[i + 1]
        return FlightFrame(x: a.x + (b.x - a.x) * u, y: a.y + (b.y - a.y) * u, degrees: a.degrees + (b.degrees - a.degrees) * u)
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
            let a = Spot(x: Double(c.a.x), y: Double(c.a.y)), b = Spot(x: Double(c.b.x), y: Double(c.b.y))
            let to = Spot(x: Double(c.to.x), y: Double(c.to.y))
            for i in 1...128 {
                let t = Double(i) / 128, m = 1 - t
                let k0 = m * m * m, k1 = 3 * m * m * t, k2 = 3 * m * t * t, k3 = t * t * t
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
        var a = 0, b = points.count - 1
        while b - a > 1 {
            let m = (a + b) / 2
            if distance[m] <= d { a = m } else { b = m }
        }
        let span = distance[b] - distance[a], t = span > 0 ? (d - distance[a]) / span : 0
        return Spot(x: points[a].x + (points[b].x - points[a].x) * t, y: points[a].y + (points[b].y - points[a].y) * t)
    }
}

// MARK: - 画面

/// 铺满整个页面，坐标原点是页面左上角，和计算 Flight 时用同一个坐标系。
/// plane：art.plane，宽高比 120:92。badge(画不画细绳)：细绳加奖章，画布 [0,14,120,140]，宽高比 120:140。
struct FlightLayer<PlaneArt: View, BadgeArt: View>: View {
    let flight: Flight
    let startedAt: Date
    let trail: Color // 主题色 b
    @ViewBuilder var planeArt: PlaneArt
    @ViewBuilder var badgeArt: (Bool) -> BadgeArt

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(startedAt)
            ZStack(alignment: .topLeading) {
                trailView(t)
                if let b = flight.badgeFrame(at: t) {
                    let h = b.width * 140 / 120
                    badgeArt(b.string)
                        .frame(width: b.width, height: h)
                        .rotationEffect(.degrees(b.frame.degrees), anchor: .top) // 绕挂点摆
                        .position(x: b.frame.x, y: b.frame.y + h / 2)
                }
                if let p = flight.planeFrame(at: t) {
                    let w = flight.planeWidth, h = w * 92 / 120, ay = 0.383 * 120 / 92
                    planeArt
                        .frame(width: w, height: h)
                        .rotationEffect(.degrees(p.degrees), anchor: UnitPoint(x: 0.5, y: ay))
                        .position(x: p.x, y: p.y + (0.5 - ay) * h)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// 点状航迹：先画整条点线，再用同一条路径露出飞过的部分，这样点不会跟着跑。
    private func trailView(_ t: Double) -> some View {
        let shown = flight.ease(min(max(t / flight.duration, 0), 1))
        let fade = min(max((t - flight.duration + 0.15) / 0.7, 0), 1)
        return flight.path
            .stroke(trail, style: StrokeStyle(lineWidth: 2.4, lineCap: .round, dash: [1, 10]))
            .mask { flight.path.trimmedPath(from: 0, to: shown).stroke(style: StrokeStyle(lineWidth: 12)) }
            .opacity(1 - fade)
    }
}

// MARK: - 纸条折成飞机（起飞前 0.85 秒）

/// 用法：纸条保持原来的填充色 f，文字 0.26 秒淡出，同时
/// card.clipShape(PaperFold(progress: p)).modifier(PaperFoldPose(progress: p))，p 由 TimelineView 从 0 走到 1。
/// 到 1 时藏起纸条，同一刻让飞机从纸条中心起飞。
enum PaperFoldKeys {
    static let times: [Double] = [0, 0.3, 0.58, 0.82, 1]
    static let poses: [(sx: Double, sy: Double, deg: Double)] = [(1, 1, 0), (0.62, 0.8, 0), (0.56, 0.8, 0), (0.5, 0.8, 12), (0.3, 0.6, 62)]
    private static let sheet: [(Double, Double)] = [(0, 0), (0.5, 0), (1, 0), (1, 1), (0, 1)]
    private static let house: [(Double, Double)] = [(0, 0.45), (0.5, 0), (1, 0.45), (1, 1), (0, 1)]
    private static let dart: [(Double, Double)] = [(0.28, 1), (0.5, 0), (0.72, 1), (0.6, 1), (0.4, 1)]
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
        let (i, u) = PaperFoldKeys.segment(progress), a = PaperFoldKeys.shapes[i], b = PaperFoldKeys.shapes[i + 1]
        return Path { p in
            p.addLines(a.indices.map { k in
                CGPoint(x: r.minX + (a[k].0 + (b[k].0 - a[k].0) * u) * r.width,
                        y: r.minY + (a[k].1 + (b[k].1 - a[k].1) * u) * r.height)
            })
            p.closeSubpath()
        }
    }
}

struct PaperFoldPose: ViewModifier {
    var progress: Double
    func body(content: Content) -> some View {
        let (i, u) = PaperFoldKeys.segment(progress), a = PaperFoldKeys.poses[i], b = PaperFoldKeys.poses[i + 1]
        content
            .rotationEffect(.degrees(a.deg + (b.deg - a.deg) * u)) // 先转，再压扁
            .scaleEffect(x: a.sx + (b.sx - a.sx) * u, y: a.sy + (b.sy - a.sy) * u)
    }
}
