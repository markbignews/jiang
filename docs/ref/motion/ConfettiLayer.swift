// 得奖彩纸的画面，盖在得奖页最上面，整屏大小。没有编译过。
// 用法：小猫接住奖章后 0.58 秒放上来（奖章在 1.0 秒升起，正好对上拉炮响），done 时拿掉；
// 用户中途关页面也要马上拿掉。打开「减弱动态效果」时不放。
import JiangCore
import SwiftUI

struct TubeArt: Decodable {
    struct Layer: Decodable { let path: [CubeArt.Step]; let fill, stroke: String?; let strokeWidth: Double? }
    struct Tube: Decodable { let layers: [Layer] }
    let tube: Tube
    /// handoff/ref/data/confetti.json，放进 App 资源
    static let shared: [(path: Path, layer: Layer)] = {
        let url = Bundle.main.url(forResource: "confetti", withExtension: "json")!
        let art = try! JSONDecoder().decode(TubeArt.self, from: Data(contentsOf: url))
        return art.tube.layers.map { (CubeArt.Layer.outline($0.path), $0) }
    }()
}

struct ConfettiLayer: View {
    let done: () -> Void
    @State private var began = Date()

    init(done: @escaping () -> Void) { self.done = done }

    var body: some View {
        TimelineView(.animation) { now in
            let t = max(0, now.date.timeIntervalSince(began))
            Canvas { g, size in
                guard t < Confetti.duration else { return }
                g.translateBy(x: size.width / 2, y: size.height / 2)
                g.opacity = Confetti.opacity(t)
                let unit = min(size.width, size.height * 0.9)
                tubes(g, t, unit, size.height)
                for p in Confetti.pieces { piece(g, p, t, unit, size.height) }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .task {
            try? await Task.sleep(for: .seconds(Confetti.duration))
            if !Task.isCancelled { done() }
        }
    }

    private func tubes(_ base: GraphicsContext, _ t: Double, _ u: Double, _ h: Double) {
        let gone = min(1, max(0, (t - 1.25) / 0.45)), bang = Confetti.bang
        guard gone < 1 else { return }
        let e = min(1, t / 0.22) - 1, enter = 1 + 2.4 * e * e * e + 1.4 * e * e
        let out = (1 - enter) * 0.35 + gone * gone * 0.5
        let shake = t > 0.2 && t < bang ? sin(t * 95) * 0.035 : 0
        let kick = t > bang ? exp(-(t - bang) * 9) * 0.055 : 0
        let squeeze = t > bang - 0.12 && t < bang ? 0.93 : 1
        let w = 0.2 * u, tall = w * 1.4
        for side in [-1.0, 1.0] {
            var g = base
            g.translateBy(x: side * (0.43 + out * 0.6) * u, y: (0.37 + out) * h)
            g.rotate(by: .radians(-side * (0.62 + shake)))
            g.translateBy(x: 0, y: kick * u)
            g.scaleBy(x: 2 - squeeze, y: squeeze)
            g.translateBy(x: -w / 2, y: -tall * 0.2)
            g.scaleBy(x: w / 100, y: w / 100)
            for (path, l) in TubeArt.shared {
                if let f = l.fill { g.fill(path, with: .color(hex(f))) }
                if let s = l.stroke { g.stroke(path, with: .color(hex(s)), style: StrokeStyle(lineWidth: l.strokeWidth ?? 1, lineJoin: .round)) }
            }
        }
    }

    private func piece(_ base: GraphicsContext, _ p: Confetti.Piece, _ t: Double, _ u: Double, _ h: Double) {
        guard let at = p.path[min(p.path.count - 1, Int((t * 60).rounded()))] else { return }
        let s = p.size * u, age = at.age, ink = GraphicsContext.Shading.color(hex("#1e1b18"))
        var g = base
        g.translateBy(x: at.x * u * 1.04, y: at.y * h)
        g.rotate(by: .radians(p.phase + p.spin * age * (age < 1 ? 1 : 0.55 + 0.45 / age)))
        if p.kind == .rect || p.kind == .dot { g.scaleBy(x: 1, y: 0.18 + 0.82 * abs(cos(p.phase + p.flip * age))) }
        var path = Path()
        switch p.kind {
        case .rect:
            path.addLines([CGPoint(x: -s * 0.75, y: -s * 0.45), CGPoint(x: s * 0.7, y: -s * 0.5), CGPoint(x: s * 0.78, y: s * 0.42), CGPoint(x: -s * 0.7, y: s * 0.5)])
            path.closeSubpath()
        case .dot:
            path.addEllipse(in: CGRect(x: -s * 0.5, y: -s * 0.46, width: s, height: s * 0.92))
        case .star:
            path.addLines((0..<10).map { k in
                let a = Double(k) * .pi / 5, r = s * (k % 2 == 1 ? 0.32 : 0.74)
                return CGPoint(x: sin(a) * r, y: -cos(a) * r)
            })
            path.closeSubpath()
        case .curl:
            path.addLines((0...24).map { k in
                let f = Double(k) / 24
                return CGPoint(x: (f - 0.5) * s * 3, y: sin(f * 11 + age * 5) * s * 0.36)
            })
            let round = { (w: Double) in StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round) }
            g.stroke(path, with: ink, style: round(u * 0.0125))
            g.stroke(path, with: .color(hex(p.color)), style: round(u * 0.0085))
            return
        }
        g.fill(path, with: .color(hex(p.color)))
        g.stroke(path, with: ink, style: StrokeStyle(lineWidth: max(0.8, u * 0.0042), lineCap: .round, lineJoin: .round))
    }

    private func hex(_ s: String) -> Color {
        let v = Int(s.dropFirst(), radix: 16) ?? 0
        return Color(red: Double(v >> 16 & 255) / 255, green: Double(v >> 8 & 255) / 255, blue: Double(v & 255) / 255)
    }
}
