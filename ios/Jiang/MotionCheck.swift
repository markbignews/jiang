#if DEBUG
  import SwiftUI
  import JiangCore

  // Freeze the real views at the times of the web recording. Never use a user's journal.
  struct MotionCheck: View {
    let model: Diary
    @State private var index = 0
    let times: [Double]
    init(model: Diary, frames: String) {
      self.model = model
      times = frames.split(separator: ",").compactMap { Double($0) }
    }
    var body: some View {
      Root(model: model)
        .overlay {
          Color.clear.contentShape(Rectangle()).onTapGesture {
            if index + 1 < times.count {
              index += 1
              seek()
            }
          }
        }.onAppear { seek() }
    }
    func seek() {
      guard times.indices.contains(index) else { return }
      let t = times[index]
      model.sampleTime = t
      if index == 0 {
        model.book = Journal(now: Date(), seed: 0)
        model.book.name = "豆包"
        model.card = Samples.summarize(Samples.sayings[0])
        model.stage = .fold
        model.status = ""
      }
      switch index / 12 {
      case 0:
        model.catMood = t >= 0.85 ? "catch" : ""
        model.arriving = t >= 2.6
      case 1:
        model.arriving = false
        if index == 12 {
          model.stage = .idle
          model.book.post(model.card!, raw: Samples.sayings[0], example: true)
          model.sampleAward()
          model.panel = .near(1)
        } else if index == 13 {
          model.collect(1)
        }
      default:
        if index == 24 {
          model.navigate(.strangers)
          model.give(Entry.examples[1])
          model.draft.words = Samples.citations[0]
        } else if index == 25 {
          let d = model.draft
          model.panel = .send(
            Award(id: 1, tag: d.friend.tag, name: d.title, spec: d.spec, at: Date()))
        }
      }
    }
  }
#endif
