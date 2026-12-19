/// 手机识别在停顿后有时会把前面的字清空、从头再来（iOS 18 的已知问题）。这里把清空前的那段留住。
public struct Stitcher {
  private var done = "", last = ""
  public init() {}
  /// 最后一次有时给整段，有时只给停顿后的那段；比较时不看标点
  public var text: String { Self.bare(last).hasPrefix(Self.bare(done)) ? last : done + last }
  private static func bare(_ s: String) -> String { s.filter { $0.isLetter || $0.isNumber } }
  public mutating func take(_ new: String) {
    guard !new.isEmpty else { return }
    // 突然短了一半以上，开头也对不上，就是重新开始了；平时的改字不会这样
    if last.count >= 4, new.count * 2 <= last.count, new.first != last.first { done = text }
    last = new
  }
}
