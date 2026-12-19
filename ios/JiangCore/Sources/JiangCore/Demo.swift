// 演示用的内容：二十位陌生人的话，和 8 秒后飞回来的颁奖。
// 只有打开「设置 → 演示」才会用到，默认关。录音和标题始终是真的。
import Foundation

extension Entry {
  public static let examples = [
    Entry(
      id: -1, seed: 5, line: "今天订正完了英语阅读，错了九道但都弄懂了", raw: "英语阅读订正完了，错了九道，不过都弄懂了。", tag: "学习",
      name: nil, icon: nil),
    Entry(
      id: -2, seed: 18, line: "今天终于投出了简历，手一直在抖", raw: "简历改了三个星期，今天终于投出去了，点发送的时候手一直在抖。", tag: "职场",
      name: nil, icon: nil),
    Entry(
      id: -3, seed: 13, line: "今天停下来看了绣球，心里松了一点", raw: "路过小区门口的绣球开了，停下来看了一会儿，心里松了一点。", tag: "生活",
      name: nil, icon: nil),
    Entry(
      id: -4, seed: 8, line: "今天给自己煮了一碗面，还加了蛋", raw: "一个人也好好吃饭，煮了一碗面，还加了个蛋。", tag: "干饭", name: nil,
      icon: nil),
    Entry(
      id: -5, seed: 21, line: "今天改完了最后一版，天都快亮了", raw: "改完最后一版了，抬头一看天都快亮了，有点想哭又有点高兴。", tag: "熬夜",
      name: nil, icon: nil),
    Entry(
      id: -6, seed: 0, line: "今天跑完了三公里，最后一段是走的",
      raw: "下班去跑了三公里，最后五百米实在跑不动，走完的，不过也算跑完了。", tag: "运动", name: nil,
      icon: nil),
    Entry(
      id: -7, seed: 1, line: "今天给家人打了电话，聊了半个多小时",
      raw: "好久没给家里打电话了，今天打了，本来想说两句就挂，结果聊了半个多小时。", tag: "生活", name: nil,
      icon: nil),
    Entry(
      id: -8, seed: 2, line: "今天开会终于敢发言了，声音有点抖",
      raw: "开会的时候第一次主动发言，声音有点抖，但是把想说的都说完了。", tag: "职场", name: nil,
      icon: nil),
    Entry(
      id: -9, seed: 3, line: "今天把拖了一个月的房间收拾干净了",
      raw: "房间乱了一个月，今天终于收拾了，扔掉三大袋东西，地板都变大了。", tag: "生活", name: nil,
      icon: nil),
    Entry(
      id: -10, seed: 4, line: "今天没忍住哭了一场，哭完好多了",
      raw: "今天在地铁上没忍住哭了，也说不清为什么，哭完反而好多了。", tag: "情绪", name: nil,
      icon: nil),
    Entry(
      id: -11, seed: 6, line: "今天背完了五十个单词，忘了一半",
      raw: "背了五十个单词，睡前一测忘了一半，那也还记住二十五个呢。", tag: "学习", name: nil,
      icon: nil),
    Entry(
      id: -12, seed: 7, line: "今天扶起了路边倒掉的一排自行车",
      raw: "路过看到一排自行车全倒了，一辆一辆扶起来，手上全是灰，心情还挺好。", tag: "小事", name: nil,
      icon: nil),
    Entry(
      id: -13, seed: 9, line: "今天第一次做红烧肉，糊了一点但很香",
      raw: "第一次做红烧肉，糖色炒过头了，有点糊，但是特别香，配了两碗饭。", tag: "干饭", name: nil,
      icon: nil),
    Entry(
      id: -14, seed: 10, line: "今天凌晨三点改好了程序，终于能跑了",
      raw: "那个问题查了两天，凌晨三点终于改好了，跑起来那一下差点喊出来。", tag: "熬夜", name: nil,
      icon: nil),
    Entry(
      id: -15, seed: 11, line: "今天学会了换灯泡，厨房又亮了",
      raw: "厨房灯坏了一个星期，今天自己看视频学着换好了，原来这么简单。", tag: "小事", name: nil,
      icon: nil),
    Entry(
      id: -16, seed: 12, line: "今天面试没过，回家路上买了块蛋糕",
      raw: "面试没过，有点难过，回家路上给自己买了块蛋糕，明天接着投。", tag: "职场", name: nil,
      icon: nil),
    Entry(
      id: -17, seed: 14, line: "今天游了二十个来回，一口水都没呛",
      raw: "学游泳学了两个月，今天游了二十个来回，一口水都没呛到。", tag: "运动", name: nil,
      icon: nil),
    Entry(
      id: -18, seed: 15, line: "今天把想说的话说出口了，心里轻了",
      raw: "有句话憋了很久，今天终于跟朋友说了，说完觉得心里轻了好多。", tag: "情绪", name: nil,
      icon: nil),
    Entry(
      id: -19, seed: 16, line: "今天看完了一本书，是今年的第一本",
      raw: "今年买了好多书都没看，今天终于看完了一本，虽然是最薄的那本。", tag: "学习", name: nil,
      icon: nil),
    Entry(
      id: -20, seed: 17, line: "今天给楼下的流浪猫搭了个小窝",
      raw: "天冷了，用纸箱和旧毛衣给楼下的流浪猫搭了个窝，晚上去看，真的睡进去了。", tag: "小事", name: nil,
      icon: nil),
  ]
}
extension Journal {
  public mutating func deliverExamples(at date: Date) {
    for p in planes where p.example && p.award == nil && (p.demoDue ?? .distantFuture) <= date {
      let catalog = Catalog.shared
      let title = p.name ?? catalog.choices(p.tag).first ?? "小事奖"
      let gift = Gift(name: title, cite: p.cite ?? "",  // AI 没写出来就空着，不拿固定的话顶替
                      spec: catalog.spec(title, tag: p.tag, icon: p.icon))
      receive(p.key, gift: gift, at: date)
    }
  }
}
