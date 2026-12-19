import AVFoundation
import JiangCore
import SwiftUI

@main struct JiangApp: App {
  @State private var diary = Diary()
  var body: some SwiftUI.Scene {
    WindowGroup {
      #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTest"),
          let frames = ProcessInfo.processInfo.environment["JIANG_FRAMES"]
        {
          MotionCheck(model: diary, frames: frames)
        } else if args.contains("-uiTest") && args.contains("-fontCheck") {
          FontCheck()
        } else if args.contains("-uiTest") && args.contains("-small") {
          Root(model: diary).frame(width: 375, height: 667)
        } else {
          Root(model: diary)
        }
      #else
        Root(model: diary)
      #endif
    }
  }
}
@MainActor struct Root: View {
  @Environment(\.colorScheme) var system
  @Environment(\.scenePhase) var phase
  @Environment(\.accessibilityReduceMotion) var still
  let model: Diary
  var body: some View {
    let scheme = model.color ?? system
    ZStack {
      Color.paper("@p", scheme).ignoresSafeArea()
      #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-gallery") { Gallery() } else { content }
      #else
        content
      #endif
      if !model.toast.isEmpty {
        VStack {
          Text(model.toast).script(16).padding(.horizontal, 20).padding(.vertical, 12).ink(.box)
          Spacer()
        }
        .padding().allowsHitTesting(false)
      }
      Grain().ignoresSafeArea().allowsHitTesting(false).accessibilityHidden(true)
    }
    .buttonStyle(Press()).foregroundStyle(Color.paper("@k", scheme)).tint(Color.paper("@b", scheme))
    .script().environment(model).environment(\.colorScheme, scheme).preferredColorScheme(
      model.color
    )
    .sheet(isPresented: Binding(get: { model.share != nil }, set: { if !$0 { model.share = nil } }))
    {
      if let image = model.share { Sharing(image: image) }
    }
    .task {
      model.still = still
      #if DEBUG
        if !ProcessInfo.processInfo.arguments.contains("-uiTest") { model.medal.start() }
      #else
        model.medal.start()
      #endif
      if phase == .active { model.wakeSync() }
      model.tick()
      #if DEBUG
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTest"), args.contains("-listening") {
          model.book.name = "豆包"
          model.press(.note)
        }
      #endif
      await model.connect()
    }
    .task(id: phase) {
      model.medal.setForeground(phase != .background)
      guard phase == .active else { return }
      while !Task.isCancelled {
        try? await Task.sleep(for: .seconds(1))
        if !Task.isCancelled { model.tick() }
      }
    }
    .onChange(of: still) { model.still = still }
    .onChange(of: model.medal.pickerError) {
      if let error = model.medal.pickerError { model.notify(error) }
    }
    .onChange(of: phase) {
      if phase == .active {
        model.wakeSync()
        model.tick()
      } else {
        model.pauseSync()
        if phase == .background { model.release() }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.interruptionNotification)) {
      note in
      if note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
        == AVAudioSession.InterruptionType.began.rawValue
      {
        model.release()
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) {
      note in
      if note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
        == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
      {
        model.release()
      }
    }
  }
  @ViewBuilder var content: some View {
    if model.book.name.isEmpty {
      Naming()
    } else {
      Home().allowsHitTesting(model.panel == nil).disabled(model.panel != nil).accessibilityHidden(
        model.panel != nil)
      if let panel = model.panel {
        Panels(panel: panel).accessibilityElement(children: .contain).accessibilityAddTraits(
          .isModal
        )
        .accessibilityAction(.escape) { model.dismiss() }
      }
    }
  }
}
struct Grain: View {
  private static let tile: UIImage = {
    let f = UIGraphicsImageRendererFormat()
    f.scale = 1
    f.opaque = true
    return UIGraphicsImageRenderer(size: CGSize(width: 180, height: 180), format: f).image { r in
      for i in 0..<32400 {
        r.cgContext.setFillColor(gray: Pen.rnd(Double(i)), alpha: 1)
        r.fill(CGRect(x: i % 180, y: i / 180, width: 1, height: 1))
      }
    }
  }()
  var body: some View {
    Image(uiImage: Self.tile).resizable(resizingMode: .tile).interpolation(.none).blendMode(
      .softLight
    ).opacity(0.09)
  }
}
struct Sharing: UIViewControllerRepresentable {
  let image: UIImage
  func makeUIViewController(context: Context) -> UIActivityViewController {
    UIActivityViewController(activityItems: [image], applicationActivities: nil)
  }
  func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
struct Fit<Content: View>: View {
  var alignment: Alignment = .center
  @ViewBuilder var content: () -> Content
  var body: some View {
    GeometryReader { size in
      ScrollView {
        content().frame(
          maxWidth: .infinity, minHeight: max(0, size.size.height), alignment: alignment)
      }
      .scrollIndicators(.hidden).scrollBounceBehavior(.basedOnSize).scrollDismissesKeyboard(
        .interactively)
    }
  }
}
struct Naming: View {
  @Environment(Diary.self) var model
  var body: some View {
    Fit {
      VStack(spacing: 16) {
        Cat(seed: model.book.seed, width: 210, mood: model.naming ? "happy" : "")
        CatPicker().padding(.horizontal, -34)
        Text("给它起个名字").script(28)
        NameField()
        LabelButton("就叫这个", primary: true) { model.nameCat() }.padding(.top, 14)
      }.padding(.horizontal, 34).padding(.vertical, 30)
    }
  }
}
/// 一排小猫，左右滑，点哪只就是哪只。先随机选中一只，不挑也能往下走
struct CatPicker: View {
  @Environment(Diary.self) var model
  var body: some View {
    ScrollViewReader { row in
      ScrollView(.horizontal) {
        HStack(spacing: 8) {
          ForEach(CatNames.choices, id: \.self) { i in
            let on = model.book.seed == i
            Button {
              model.book.choose(cat: i)
            } label: {
              Sketch(node: library.cats[i]).frame(width: 56, height: 62.7).padding(8)
                .ink(.soft, Double(i), on: on).contentShape(Rectangle())
            }.buttonStyle(.plain).id(i)
              .accessibilityLabel(CatNames.of(i)).accessibilityIdentifier("cat-\(i)")
              .accessibilityAddTraits(on ? .isSelected : [])
          }
        }.padding(.horizontal, 34).padding(.vertical, 4)
      }.scrollIndicators(.hidden).disabled(model.naming)
        .onAppear { row.scrollTo(model.book.seed, anchor: .center) }
    }
  }
}
struct NameField: View {
  @Environment(Diary.self) var model
  var body: some View {
    @Bindable var m = model
    TextField(CatNames.of(m.book.seed), text: $m.name).multilineTextAlignment(.center).script(19)
      .padding(.horizontal, 10).frame(minHeight: 46).ink(.box, 4).accessibilityLabel("给小猫起个名字")
      .onChange(of: m.name) { if m.name.count > 8 { m.name = String(m.name.prefix(8)) } }
      .onSubmit { m.nameCat() }.submitLabel(.done)
  }
}
struct Home: View {
  @Environment(Diary.self) var m
  @Environment(\.colorScheme) var scheme
  @Namespace private var selected
  @AccessibilityFocusState var focus: String?
  @State private var trigger: String?
  var body: some View {
    GeometryReader { geo in
      let h = geo.size.height
      VStack(spacing: 0) {
        HStack(spacing: 10) {
          tool(m.page == .shelf ? "back" : "gear", m.page == .shelf ? "返回" : "设置") {
            if m.page == .shelf { m.navigate(m.home) } else { m.present(.settings) }
          }
          Spacer()
          tool("plane", "纸飞机") { m.present(.planes) }
            .overlay(alignment: .topTrailing) {
              if !m.book.planes.isEmpty {
                Circle().fill(Color.paper("@dot", scheme)).frame(width: 6, height: 6).padding(5)
                  .allowsHitTesting(false)
              }
            }
            .scaleEffect(m.arriving && !m.still ? 1.2 : 1)
            .rotationEffect(.degrees(m.arriving && !m.still ? -8 : 0))
            .animation(.spring(duration: 0.3), value: m.arriving)
          tool("medal", "我的奖项", m.page == .shelf) { m.navigate(.shelf) }
        }.padding(.horizontal, 26).padding(.top, h < 650 ? 6 : 16)
        Group {
          switch m.page {
          case .record: RecordPage(compact: h < 700)
          case .strangers: StrangersPage()
          case .shelf: Shelf()
          }
        }.padding(.top, 10).frame(maxHeight: .infinity)
        if m.stage != .editing {
          HStack(spacing: 0) {
            tab(.record, "pencil", "记录")
            tab(.strangers, "friends", "颁个奖").accessibilityIdentifier("strangers")
          }.padding(6).frame(width: 176, height: 62).ink(.pill, 7)
            .padding(.top, 18).padding(.bottom, geo.safeAreaInsets.bottom > 0 ? 0 : 12)
            // The ink ends 4 pixels inside the 3× frame. Align its visible edge.
            .offset(y: geo.safeAreaInsets.bottom > 0 ? geo.safeAreaInsets.bottom - 21 + 4.0 / 3 : 0)
        }
      }
    }
    .onChange(of: m.panel) { if m.panel == nil { focus = trigger } }
  }
  func tool(_ icon: String, _ name: String, _ on: Bool = false, action: @escaping () -> Void)
    -> some View
  {
    Button {
      trigger = name
      action()
    } label: {
      Mark(icon).frame(width: 46, height: 46).ink(.soft, 3, on: on)
    }
    .accessibilityLabel(name).accessibilityFocused($focus, equals: name)
  }
  func tab(_ page: Page, _ icon: String, _ name: String) -> some View {
    Button {
      m.navigate(page)
    } label: {
      Mark(icon, 34).frame(width: 82, height: 50).background {
        if m.home == page {
          Border(style: .pill, seed: 1, on: true).matchedGeometryEffect(id: "active", in: selected)
        }
      }.contentShape(Rectangle())
    }.accessibilityLabel(name).accessibilityAddTraits(m.home == page ? .isSelected : [])
      .animation(m.still ? nil : .spring(duration: 0.32, bounce: 0.18), value: m.home)
  }
}
#if DEBUG
  #Preview("First Launch") { Root(model: Diary(persist: false)) }
#endif
