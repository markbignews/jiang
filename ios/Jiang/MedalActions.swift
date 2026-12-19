import JiangCore
import SwiftUI

extension Diary {
  func picture(_ kind: MedalLink.Kind) -> UIImage? {
    let spec = library.spec("小事做成奖", tag: "小事")
    let view = TransparentCube(
      kind: kind, count: 1, preview: true, color: { Color.paper($0, .light) }
    ) { _, width in
      Medal(spec: spec, width: width)
    }.frame(width: 206, height: 204).padding(14)
      // 线条是深色的，垫一张纸，系统深色模式下也看得清
      .background(Color.paper("@p", .light), in: RoundedRectangle(cornerRadius: 36))
    let r = ImageRenderer(content: view)
    r.scale = 3
    return r.uiImage
  }
  func pair() {
    guard let holo = picture(.holo), let nano = picture(.nano) else {
      notify("没连上，靠近一点再试")
      return
    }
    medal.add(holo: holo, nano: nano)
  }

  func changeMedal(_ operation: @escaping () async throws -> Void) {
    Task {
      do { try await operation() } catch { notify("没改成，靠近一点再试") }
    }
  }
}
