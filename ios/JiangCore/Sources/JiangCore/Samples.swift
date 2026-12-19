// 自动化测试用的假录音和假概括。只编进调试版，正式版里没有；App 里也没有任何入口能走到这里。
#if DEBUG
import Foundation

public enum Samples {
  public static let citations = ["这一步不容易，你已经迈过去了。", "没人看见的时候你也在坚持，我看见了。", "慢一点也没关系，今天这样就很好。"]
  public static let sayings = [
    "今天在图书馆坐了一天，效率不高但没放弃。", "下班路上买了一束花，插在喝完的汽水瓶里。", "中午认真吃了一顿饭，没有看手机。", "跑了两公里，中间走了一半，也算跑完了。",
    "陪女朋友搬完了家，胳膊都抬不起来了。",
  ]
  public static let lines = [
    "今天在图书馆坐了一天，效率不高但没放弃", "今天下班路上买了一束花，插在喝完的汽水瓶里", "今天中午认真吃了一顿饭，没有看手机", "今天跑了两公里，中间走了一半，也算跑完了",
    "今天陪伴侣搬完了家，胳膊都抬不起来了",
  ]
  public static func summarize(_ text: String) -> Record {
    let rules = [
      ("图书馆|学|书|课|考|论文", "学习"), ("吃|饭|菜|面条|奶茶", "干饭"), ("简历|面试|上班|老板|会议|方案", "职场"),
      ("跑|走路|运动|健身|爬", "运动"), ("熬夜|凌晨|失眠|加班", "熬夜"), ("难过|哭|累|烦|低落", "情绪"), ("花|猫|天气|买|电影", "生活"),
    ]
    let tag = rules.first { text.range(of: $0.0, options: .regularExpression) != nil }?.1 ?? "小事"
    var s = text
    for (pattern, word) in [
      ("[男女]朋友|老公|老婆|丈夫|妻子|[男女]友", "伴侣"), ("(?<![其吉])[他她]", "TA"), ("帅哥|美女|小哥哥|小姐姐", "朋友"),
      ("[男女]生|[男女]孩子?", "同学"),
    ] {
      s = s.replacingOccurrences(of: pattern, with: word, options: .regularExpression)
    }
    let parts = s.replacingOccurrences(
      of: "^(今天|我们?|TA们?)[，,]?", with: "", options: .regularExpression
    ).components(separatedBy: CharacterSet(charactersIn: "，。！？；,.!?;\n")).map {
      $0.trimmingCharacters(in: .whitespaces)
    }.filter { !$0.isEmpty }
    var title = ""
    for part in parts {
      if !title.isEmpty && title.count + part.count > 38 { break }
      title += (title.isEmpty ? "" : "，") + part
    }
    let line =
      sayings.firstIndex(of: text).map { lines[$0] }
      ?? (title.isEmpty ? "" : (title.contains("今天") ? "" : "今天") + String(title.prefix(40)))
    return Record(line: line, tag: tag, cite: citations[0])
  }
}
#endif
