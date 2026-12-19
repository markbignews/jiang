// 得奖彩纸的计算，放进 JiangCore，只用 Foundation。没有编译过。
// 每片的路线都由编号算出来，每次一样。不要换成 CAEmitterLayer、SpriteKit 或系统随机数。
import Foundation

public struct Confetti {
    public static let duration = 5.0
    public static let bang = 0.42          // 拉炮响的时刻，要和奖章升起对齐
    public static let count = 118

    public enum Kind: String { case rect, curl, dot, star }
    public struct Place { public let x, y, age: Double }
    public struct Piece {
        public let kind: Kind
        public let color: String
        public let size, spin, flip, phase: Double
        public let path: [Place?]          // 每秒 60 格；还没喷出来是 nil
    }

    public static let pieces: [Piece] = (0..<count).map(make)
    static let paper = ["#e2674a", "#f2b63c", "#7fb08a", "#6ea6cf", "#eba3ad", "#fff4dc"]

    static func random(_ s: Double) -> Double {
        let v = sin(s * 127.1 + 311.7) * 43758.5453
        return v - v.rounded(.down)
    }

    static func make(_ i: Int) -> Piece {
        func r(_ k: Double) -> Double { random(Double(i) * 9.7 + k) }
        let side = i % 2 == 1 ? 1.0 : -1.0
        let angle = (-0.12 + r(1) * 1.02) * side, speed = 1.5 + r(2) * 2.5, late = r(3) * 0.09
        let kind: Kind = r(4) < 0.5 ? .rect : r(4) < 0.68 ? .curl : r(4) < 0.86 ? .dot : .star
        let drag = kind == .curl ? 3.1 : 2.5 + r(5) * 0.9
        let fall = (kind == .curl ? 0.24 : 0.27) + r(6) * 0.17
        let swing = 2.2 + r(7) * 2, shift = r(8) * 6
        var x = -side * 0.4, y = 0.31, vx = sin(angle) * speed, vy = -cos(angle) * speed
        var path: [Place?] = []
        let d = 1.0 / 60
        for f in 0...Int(duration * 60) {
            let t = Double(f) / 60 - bang - late
            guard t > 0 else { path.append(nil); continue }
            vx += -vx * drag * d
            vy += (fall * (1 + 2.2 * max(0, t - 2.3)) - vy) * drag * d
            x += (vx + sin(t * swing + shift) * 0.13 * min(1, t)) * d
            y += vy * d
            path.append(Place(x: x, y: y, age: t))
        }
        return Piece(kind: kind, color: paper[Int(r(9) * 6)], size: 0.026 + r(10) * 0.02,
                     spin: (r(11) - 0.5) * 9, flip: 3 + r(12) * 6, phase: r(13) * 6, path: path)
    }

    /// 最后半秒整体淡掉
    public static func opacity(_ t: Double) -> Double { min(1, max(0, (duration - t) / 0.5)) }
}
