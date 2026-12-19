import SwiftUI
import UIKit

/// 全 App 唯一的字体入口。界面里不要再写 .font(.body)、.system、Font.custom。
enum HandFont {
    static let name = "JiangHand-Regular"

    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom(name, size: size, relativeTo: style)
    }

    /// 给 UITextView、UITextField 和导出图片用。
    static func uiFont(_ size: CGFloat) -> UIFont {
        guard let font = UIFont(name: name, size: size) else {
            assertionFailure("手写字体没有打包，检查 UIAppFonts 和 Copy Bundle Resources")
            return .systemFont(ofSize: size)
        }
        return font
    }

    /// 测试用：返回字体里没有的字。字体没加载时返回全部。
    static func missing(in text: String) -> [Character] {
        guard let font = UIFont(name: name, size: 17) else { return Array(text) }
        return text.filter { character in
            let units = Array(String(character).utf16)
            var glyphs = [CGGlyph](repeating: 0, count: units.count)
            return !CTFontGetGlyphsForCharacters(font as CTFont, units, &glyphs, units.count)
        }
    }
}

extension View {
    func hand(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> some View {
        font(HandFont.font(size, relativeTo: style))
    }
}
