// 把一枚奖章画成奖牌屏幕用的 240×240 JPEG。没有编译过。
import JiangCore
import SwiftUI
import UIKit

@MainActor
enum BadgeFrame {
    /// badge：你已有的奖章视图，内容是画布 (8,46,104,108) 那一块，能缩放到给定大小。
    /// 注意：这里 @halo 必须用 #fffdf7（浅色界面里它是透明的），否则奖章没有白边，在黑底上看不清。
    static func jpeg<Badge: View>(_ badge: Badge, on kind: MedalLink.Kind) throws -> Data {
        let page = badge
            .frame(width: 192, height: 199)
            .position(x: 120, y: 117.5)        // 左上角在 (24,18)
            .frame(width: 240, height: 240)
            // 全息版：黑的地方看起来是透明的。小方块：#faf6ec
            .background(kind == .holo ? Color.black : Color(red: 250 / 255, green: 246 / 255, blue: 236 / 255))
            .environment(\.colorScheme, .light)
        let r = ImageRenderer(content: page)
        r.scale = 1                            // 一定是 240 像素，不是 720
        r.isOpaque = true
        guard let drawn = r.uiImage else { throw MedalError.badFile }
        // 重画一次，固定成普通 sRGB、不透明，避免导出宽色域或带透明的图
        let f = UIGraphicsImageRendererFormat()
        f.scale = 1; f.opaque = true; f.preferredRange = .standard
        let flat = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 240), format: f).image { _ in
            drawn.draw(in: CGRect(x: 0, y: 0, width: 240, height: 240))
        }
        guard let d = flat.jpegData(compressionQuality: 0.85), BadgeCase.isBaselineJPEG(d) else { throw MedalError.badFile }
        return d
    }
}
