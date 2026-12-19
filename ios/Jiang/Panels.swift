import JiangCore
import SwiftUI

struct Panels: View {
  @Environment(Diary.self) var m
  @Environment(\.colorScheme) var scheme
  @AccessibilityFocusState var focus: Bool
  let panel: Panel
  var veiled: Bool { [.unpair, .arrived, .rename, .give, .reset, .offline].contains(panel) }
  var body: some View {
    ZStack {
      Color.paper("@p", scheme).opacity(veiled ? (scheme == .dark ? 0.91 : 0.85) : 1)
        .ignoresSafeArea()
      switch panel {
      case .settings: settings
      case .models: ModelPage()
      case .planes:
        Fit(alignment: .top) {
          PlaneStatus(popup: false).padding(.horizontal, 30).padding(.top, 115)
        }.overlay(alignment: .topLeading) { back }
      case .near(let id):
        VStack(spacing: 0) {
          Approach(id: id).id(id).overlay(alignment: .topLeading) { back }
          LabelButton("直接打开", primary: true) { m.collect(id) }.padding(.bottom, 24)
        }
      case .award(let a, let fresh): AwardPage(award: a, fresh: fresh).id(a.id)
      case .send(let a): Sending(award: a)
      case .give: GiftSheet().transition(.move(edge: .bottom))
      default: Fit { dialog.padding(.horizontal, 26).padding(.vertical, 20) }
      }
    }.accessibilityElement(children: .contain).accessibilityFocused($focus)
      .onAppear { focus = true }
  }
  var back: some View { LabelButton("返回") { m.dismiss() }.padding(.leading, 22).padding(.top, 16) }
  var settings: some View {
    Fit(alignment: .topLeading) {
      VStack(alignment: .leading, spacing: 18) {
        back
        VStack(alignment: .leading, spacing: 15) {
          Text("设置").script(28)
          Rule()
          Text("外观")
          Wrap(spacing: 8) {
            ForEach(["跟随系统", "浅色", "深色"], id: \.self) { look in
              LabelButton(look, on: m.appearance == look) { m.appearance = look }
            }
          }
          Rule()
          Text("硬件")
          let badges = BadgeCase.shelf(m.book.badges, worn: { $0.worn })
          let specs = badges.isEmpty ? [library.spec("小事做成奖", tag: "小事")] : badges.map(\.spec)
          if m.medal.state == .none {
            // 还没配对：两款并排，一样大
            HStack(spacing: 14) {
              ForEach(MedalLink.Kind.allCases, id: \.self) { kind in
                VStack(spacing: 4) {
                  TransparentCube(kind: kind, count: specs.count,
                                  color: { Color.paper($0, scheme) }) { index, width in
                    Medal(spec: specs[index], width: width)
                  }.frame(width: 144, height: 142.6)
                  Text(kind.name).script(17)
                }
              }
            }.frame(maxWidth: .infinity)
          } else {
            TransparentCube(kind: m.medal.kind, count: specs.count,
                            dimmed: m.medal.state == .away || m.medal.state == .linking,
                            color: { Color.paper($0, scheme) }) { index, width in
              Medal(spec: specs[index], width: width)
            }.frame(width: 206, height: 204).frame(maxWidth: .infinity)
            if m.medal.devices.count > 1 {
              Wrap(spacing: 8) {
                ForEach(m.medal.devices) { d in
                  LabelButton(m.medal.label(d), on: m.medal.current == d.id) { m.medal.choose(d.id) }
                }
              }
            }
          }
          switch m.medal.state {
          case .none:
            LabelButton("添加硬件", primary: true) { m.pair() }
          case .linking:
            Text("\(m.medal.kind.name) / 正在连接").script(17)
            LabelButton("取消配对") { m.panel = .unpair }
          case .away:
            Text("\(m.medal.kind.name) / 不在身边").script(17)
            LabelButton("再连一次") { m.medal.retryNow() }
            LabelButton("取消配对") { m.panel = .unpair }
          case .on:
            Text(m.medal.kind.name + (m.medal.loading ? " / 正在放奖章" : m.medal.storedCount == 0 ? " / 已连接" : " / 已放 \(m.medal.storedCount) 枚"))
              .script(17)
            LabelButton("取消配对") { m.panel = .unpair }
            Text("亮度").script(17)
            Wrap(spacing: 8) {
              ForEach([("暗", 30), ("正常", 70), ("亮", 100)], id: \.1) { name, value in
                LabelButton(name, on: m.medal.info?.bl == value) {
                  m.changeMedal { try await m.medal.brightness(value) }
                }
              }
            }
            Text("自动熄屏").script(17)
            Wrap(spacing: 8) {
              ForEach([("1 分钟", 60), ("5 分钟", 300), ("常亮", 0)], id: \.1) { name, value in
                LabelButton(name, on: m.medal.info?.sleep_s == value) {
                  m.changeMedal { try await m.medal.sleep(after: value) }
                }
              }
            }
            Text("画面方向").script(17)
            LabelButton("转一下") { m.changeMedal { try await m.medal.turn() } }
          }
          if m.medal.state != .none { LabelButton("添加硬件") { m.pair() } }
          Rule()
          Text("模型")
          Text("语音输入 / " + (m.models.onDevice ? "声音不出手机" : m.models.voice.ready ? "自己的 Key" : "后端")).script(17)
          Wrap(spacing: 8) {
            LabelButton("手机识别", on: m.models.onDevice) { m.hearOnDevice(true) }
            LabelButton("联网识别", on: !m.models.onDevice) { m.hearOnDevice(false) }
          }
          Text("分析 / " + (m.models.text.ready ? "自己的 Key" : "后端")).script(17)
          LabelButton("填 API Key") { m.panel = .models }
          Rule()
          Text("演示")
          Wrap(spacing: 8) {
            LabelButton("关", on: !m.demo) { m.setDemo(false) }
            LabelButton("开", on: m.demo) { m.setDemo(true) }
          }
          Text("今天还能说 \(m.book.left) 句").script(17)
          LabelButton("还原额度") { m.restoreDay() }
          Rule()
          Button("从头开始") {
            m.panel = .reset
          }.frame(minHeight: 44)
        }.padding(.horizontal, 34)
      }
    }
  }
  var dialog: some View {
    VStack(spacing: 16) {
      switch panel {
      case .unpair:
        if m.medal.devices.count > 1, let d = m.medal.devices.first(where: { $0.id == m.medal.current }) {
          Text("取消配对？").script(25)
          Text(m.medal.label(d)).script(15)
        } else {
          Text("取消配对？").script(25)
          Text("以后收奖章不用连接").script(15)
        }
        LabelButton("取消配对", primary: true) {
          Task { await m.medal.remove() }
          m.panel = .settings
        }
        LabelButton("返回") { m.dismiss() }
      case .reset:
        Text("从头开始？").script(25)
        Text("小猫、奖章和说过的话都会清空").script(15)
        LabelButton("清空", primary: true) { m.clear() }
        LabelButton("取消") { m.panel = .settings }
      case .rename:
        Text("它叫什么").script(25)
        NameField()
        LabelButton("就叫这个", primary: true) { m.nameCat() }
      case .offline:
        Text("还没连上").script(25)
        LabelButton("再试一次", primary: true) { Task { await m.retry() } }.disabled(m.retrying)
        LabelButton("填 API Key") { m.panel = .models }
      case .arrived:
        PlaneStatus(popup: true)
        LabelButton("稍后") { m.dismiss() }
      default: EmptyView()
      }
    }.padding(.vertical, 32).padding(.horizontal, 24).frame(maxWidth: .infinity)
      .background { if panel != .arrived { Border(style: .box, seed: 4, on: false) } }
      .overlay(alignment: .topTrailing) {
        if panel == .rename || panel == .offline { CloseButton() }
      }
  }
}
struct CloseButton: View {
  @Environment(Diary.self) var m
  var body: some View {
    Button {
      m.dismiss()
    } label: {
      Mark("x", 20).frame(width: 44, height: 44).ink()
    }.accessibilityLabel("关闭").padding(6)
  }
}
struct PlaneStatus: View {
  @Environment(Diary.self) var m
  let popup: Bool
  var body: some View {
    VStack(spacing: 14) {
      Plane(width: popup ? 150 : 202).padding(.bottom, 14)
      if let p = m.book.planes.first {
        Text(p.award == nil ? "纸飞机\n还在路上" : "纸飞机\n飞回来了")
          .multilineTextAlignment(.center).lineSpacing(8).script(popup ? 25 : 28)
        if p.award != nil {
          LabelButton("收下", primary: true) { m.approach(p.id) }
        } else {
          Text("有人颁奖，它就飞回来").script(15)
        }
        let waiting = m.book.planes.filter { $0.award == nil }.count
        if !popup && waiting > (p.award == nil ? 1 : 0) {
          Text("\(waiting) 架在路上").script(15)
        }
      } else {
        Text("还没有纸飞机").script(28)
      }
    }
  }
}
struct Approach: View {
  let id: Int
  @Environment(\.scenePhase) private var phase
  @State private var ready = false
  @State private var picked = false
  @Environment(Diary.self) var m
  @Environment(\.colorScheme) var scheme
  /// 配了不止一块，先让用户点一块。只有一块就不问
  var choosing: Bool { m.medal.devices.count > 1 && !picked }
  var body: some View {
    Fit {
      VStack(spacing: 40) {
        Text(choosing ? "放进哪一块" : "正在靠近奖牌").script(28)
        if choosing {
          LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 24) {
            ForEach(m.medal.devices) { d in
              Button {
                m.medal.choose(d.id)
                picked = true
              } label: {
                VStack(spacing: 4) {
                  device(d.kind, dimmed: false).frame(width: 144, height: 142.6)
                  Text(m.medal.label(d)).script(17)
                }.contentShape(Rectangle())
              }.buttonStyle(.plain).accessibilityLabel(m.medal.label(d))
            }
          }.padding(.horizontal, 34)
        } else {
          device(m.medal.kind, dimmed: m.medal.state != .on).frame(width: 206, height: 204)
        }
      }
    }
    .task {
      do {
        try await Task.sleep(for: .seconds(1.5))
        ready = true
      } catch {}
    }
    .onChange(of: ready && !choosing && phase == .active && m.medal.state == .on) {
      if ready, !choosing, phase == .active, m.medal.state == .on, m.panel == .near(id) {
        m.collect(id)
      }
    }
  }
  private func device(_ kind: MedalLink.Kind, dimmed: Bool) -> some View {
    TransparentCube(kind: kind, count: 0, dimmed: dimmed, color: { Color.paper($0, scheme) }) {
      _, width in
      Medal(spec: library.spec("小事做成奖", tag: "小事"), width: width)
    }
  }
}
struct Wrap: Layout {
  var spacing: CGFloat
  func layout(_ width: CGFloat, _ items: Subviews) -> ([CGPoint], CGFloat) {
    var result = [CGPoint]()
    var x: CGFloat = 0
    var y: CGFloat = 0
    var h: CGFloat = 0
    for sub in items {
      let size = sub.sizeThatFits(ProposedViewSize(width: width, height: nil))
      if x > 0 && x + size.width > width {
        x = 0
        y += h + spacing
        h = 0
      }
      result.append(CGPoint(x: x, y: y))
      x += size.width + spacing
      h = max(h, size.height)
    }
    return (result, y + h)
  }
  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let w = proposal.width ?? 320
    return CGSize(width: w, height: layout(w, subviews).1)
  }
  func placeSubviews(
    in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
  ) {
    for (p, v) in zip(layout(bounds.width, subviews).0, subviews) {
      v.place(
        at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), anchor: .topLeading,
        proposal: ProposedViewSize(width: bounds.width, height: nil))
    }
  }
}
struct StrangersPage: View {
  @Environment(Diary.self) var m
  @Environment(\.colorScheme) var scheme
  @Environment(\.dynamicTypeSize) var scale
  var body: some View {
    Fit(alignment: .topLeading) {
      VStack(alignment: .leading, spacing: 14) {
        Text("有人说").script(28).padding(.bottom, 12)
        if m.batch.isEmpty { Text("现在没有人在等奖章").script(16).padding(.top, 18) }
        ForEach(m.batch) { f in
          if f.id != m.batch.first?.id { Rule() }
          let a = m.book.given[f.id]
          VStack(alignment: .trailing, spacing: 10) {
            let layout =
              scale.isAccessibilitySize
              ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout(spacing: 16))
            Button {
              m.give(f)
            } label: {
              layout {
                Cat(
                  seed: f.seed, width: 82, mood: m.happyEntry == f.id ? "happy" : "",
                  tag: a == nil ? f.tag : nil, badge: a?.spec)
                VStack(alignment: .leading, spacing: 6) {

                  Text(f.line).script(20).fixedSize(horizontal: false, vertical: true)
                }.frame(maxWidth: .infinity, alignment: .leading)
              }.contentShape(Rectangle())
            }.disabled(a != nil).accessibilityLabel(f.line)
            if let a {
              Text(a.name).script(17).foregroundStyle(Color.paper("@b", scheme)).frame(
                minHeight: 44)
            } else {
              LabelButton("颁个奖") { m.give(f) }.accessibilityIdentifier("give\(f.id)")
            }
          }

        }
        if m.hasMore { LabelButton("换一批") { m.fill(next: true) }.frame(maxWidth: .infinity) }
      }.padding(.horizontal, 34).padding(.vertical, 8)
    }
  }
}
struct GiftSheet: View {
  @Environment(Diary.self) var m
  @Environment(\.dynamicTypeSize) var scale
  @Environment(\.colorScheme) var scheme
  @FocusState private var titleFocus: Bool
  var body: some View {
    @Bindable var vm = m
    let f = m.draft.friend
    Fit(alignment: .bottom) {
      VStack(spacing: 12) {
        let layout =
          scale.isAccessibilitySize
          ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout(spacing: 14))
        layout {
          Medal(spec: m.draft.spec, width: 92)
          VStack(alignment: .leading, spacing: 6) {
            Text(f.line).script(20).padding(.trailing, 32).fixedSize(
              horizontal: false, vertical: true)
            HStack {
              LabelButton("换一枚") {
                if m.draft.title.isEmpty { titleFocus = true } else { m.redraw() }
              }
              .disabled(m.busy || m.voice != nil)
              Spacer()
              Cat(seed: m.book.seed, width: 68, mood: m.voice == .gift ? "listen" : "", tag: f.tag)
            }
          }
        }
        if f.raw != f.line {
          ViewThatFits(in: .vertical) {
            Text(f.raw).fixedSize(horizontal: false, vertical: true)
            ScrollView { Text(f.raw).frame(maxWidth: .infinity, alignment: .leading) }
          }.script(16).frame(maxWidth: .infinity, maxHeight: 112, alignment: .leading)
        }
        Wrap(spacing: 7) {
          ForEach(f.choices + [""], id: \.self) { choice in
            Button {
              m.draft.choice = choice
              m.draft.resetIcon()
            } label: {
              Text(choice.isEmpty ? "自己起名" : choice).script(16)
                .padding(.horizontal, 9).frame(minHeight: 44).ink(
                  .soft, 2, on: m.draft.choice == choice)
            }
          }
        }.disabled(m.busy || m.voice != nil)
        if m.draft.choice.isEmpty {
          TextField("奖项名", text: $vm.draft.custom).focused($titleFocus).padding(12).frame(
            minHeight: 44
          ).ink(.box)
            .disabled(m.busy || m.voice != nil)
            .onChange(of: m.draft.custom) {
              m.draft.custom = String(m.draft.custom.prefix(10))
              m.draft.resetIcon()
            }
        }
        HStack(alignment: .bottom) {
          TextField("写一句，或按住说", text: $vm.draft.words, axis: .vertical).lineLimit(3...6)
            .accessibilityIdentifier("citation").disabled(m.busy || m.voice != nil)
            .onChange(of: m.draft.words) {
              if m.draft.words.count > 120 { m.draft.words = String(m.draft.words.prefix(120)) }
            }
          Mic(target: .gift, side: 50)
        }.padding(10).ink(.box, 4)
        LabelButton("颁出去", primary: true) { m.send() }
          .disabled(
            m.busy || m.voice != nil || m.draft.words.trimmed.isEmpty || m.draft.title.isEmpty)
      }.padding(.horizontal, 28).padding(.vertical, 22)
        .background(Color.paper("@p", scheme)).overlay(alignment: .topTrailing) { CloseButton() }
    }
  }
}
