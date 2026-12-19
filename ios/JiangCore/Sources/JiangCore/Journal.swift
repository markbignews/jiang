import Foundation

public struct Award: Codable, Hashable, Identifiable {
  public let id: Int, tag, name: String, spec: BadgeSpec, at: Date
  public var worn = false
  public var raw: String?, line: String?, cite: String?, key: String?, remoteID: Int?
  public init(id: Int, tag: String, name: String, spec: BadgeSpec, at: Date) {
    self.id = id
    self.tag = tag
    self.name = name
    self.spec = spec
    self.at = at
  }
}

public struct Entry: Codable, Equatable, Identifiable {
  public let id: Int, seed: Int, line: String, raw: String, tag: String, name: String?,
    icon: String?
  public var choices: [String] {
    var values = name.map { [$0] } ?? []
    for n in Catalog.shared.choices(tag) where !values.contains(n) { values.append(n) }
    return Array(values.prefix(3))
  }
  public static let blank = Entry(
    id: 0, seed: 1, line: "", raw: "", tag: "小事", name: nil, icon: nil)
}
public struct Gift: Codable, Equatable {
  public let name: String, cite: String, spec: BadgeSpec
  public init(name: String, cite: String, spec: BadgeSpec) {
    self.name = name
    self.cite = cite
    self.spec = spec
  }
}
public struct Snapshot: Decodable {
  public struct Item: Decodable {
    public let id: Int, key: String, line: String, raw: String, tag: String, award: Gift?,
      at: Double?
  }
  public let feed: [Entry], planes: [Item]
}
public struct Letter: Codable, Equatable, Identifiable {
  public let id: Int, key: String, line: String, raw: String, tag: String, name: String?,
    icon: String?
  public var remoteID: Int?, award: Award?, told = false
  public let example: Bool
  public var demoDue: Date?, cite: String?
}
public struct Journal: Codable, Equatable {
  public private(set) var version = 2, seed: Int, day: Date, count = 0, nextID = 0
  public var name = "", toAck = [Int]()
  public private(set) var planes = [Letter](), badges = [Award](), given = [Int: Award]()
  public init(now: Date = Date(), seed: Int = CatNames.choices.randomElement()!) {
    self.seed = seed
    day = Calendar.current.startOfDay(for: now)
  }
  /// 选猫。只在起名之前能换：起名后外观会告诉后端，陌生人看到的就是它
  public mutating func choose(cat: Int) {
    guard name.isEmpty, CatNames.choices.contains(cat) else { return }
    seed = cat
  }
  public static func restore(_ data: Data) throws -> Journal {
    struct Legacy: Decodable {
      let version: Int, seed: Int, day: Date, count: Int, nextID: Int, name: String, badges: [Award]
    }
    let decoder = JSONDecoder()
    let old = try decoder.decode(Legacy.self, from: data)
    guard (0..<27).contains(old.seed) else { throw Problem.bad }
    if old.version == 2 { return try decoder.decode(Journal.self, from: data) }
    guard old.version == 1 else { throw Problem.bad }
    var result = Journal(now: old.day, seed: old.seed)
    result.name = old.name
    result.count = old.count
    result.nextID = old.nextID
    // Version one shipped with three sample medals and synthetic flights. Never upload them.
    result.badges = old.badges.filter { $0.id > 3 }
    return result
  }
  public mutating func refresh(_ now: Date) {
    let start = Calendar.current.startOfDay(for: now)
    if start != day {
      day = start
      count = 0
      given.removeAll()
    }
  }
  /// 每天 5 句，给一个人颁奖就多一句
  public static let daily = 5
  public var left: Int { max(0, Self.daily + given.count - count) }
  public mutating func accept(_ record: Record, counted: Bool, now: Date) -> Bool {
    refresh(now)
    guard record.care != true, let line = record.line, !line.isEmpty, counted || left > 0 else {
      return false
    }
    if !counted { count += 1 }
    return true
  }

  public mutating func post(_ record: Record, raw: String, example: Bool = false, now: Date = Date()) {
    guard record.care != true, let line = record.line, !line.isEmpty, !raw.isEmpty else { return }
    nextID += 1
    planes.append(
      Letter(
        id: nextID, key: UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased(),
        line: String(line.prefix(44)), raw: raw, tag: record.tag ?? "小事", name: record.name,
        icon: record.icon, example: example, demoDue: example ? now.addingTimeInterval(8) : nil,
        cite: example ? record.cite : nil))
  }
  /// 还原额度：今天又能说 5 句，也能再给演示里的陌生人颁奖
  public mutating func restoreDay() {
    count = 0
    given = given.filter { $0.key > 0 }
  }
  /// 演示关掉后，没收的演示纸飞机不会再有人颁奖，清掉
  public mutating func dropExamples() { planes.removeAll { $0.example } }
  public mutating func sent(_ key: String, id: Int) {
    if let i = planes.firstIndex(where: { $0.key == key }) { planes[i].remoteID = id }
  }
  public mutating func lostAccount() {
    toAck.removeAll()
    for i in planes.indices {
      planes[i].remoteID = nil
      planes[i].award?.remoteID = nil
    }
  }
  public mutating func receive(_ key: String, gift: Gift, at: Date) {
    guard Catalog.shared.accepts(gift.spec), let i = planes.firstIndex(where: { $0.key == key }),
      planes[i].award == nil
    else { return }
    let p = planes[i]
    var a = Award(id: p.id, tag: p.tag, name: gift.name, spec: gift.spec, at: at)
    a.cite = gift.cite
    a.raw = p.raw
    a.line = p.line
    a.key = p.key
    a.remoteID = p.remoteID
    planes[i].award = a
    planes.sort { ($0.award?.at ?? .distantFuture) < ($1.award?.at ?? .distantFuture) }
  }
  public mutating func merge(_ snapshot: Snapshot) {
    for item in snapshot.planes {
      guard !toAck.contains(item.id), !badges.contains(where: { $0.key == item.key }) else {
        continue
      }
      if !planes.contains(where: { $0.key == item.key }) {
        nextID += 1
        planes.append(
          Letter(
            id: nextID, key: item.key, line: item.line, raw: item.raw, tag: item.tag, name: nil,
            icon: nil, example: false))
      }
      sent(item.key, id: item.id)
      if let gift = item.award, let ms = item.at {
        receive(item.key, gift: gift, at: Date(timeIntervalSince1970: ms / 1000))
      }
    }
  }
  public mutating func shouldNotify() -> Bool {
    guard let p = planes.first, p.award != nil, !p.told else { return false }
    planes[0].told = true
    return true
  }
  public mutating func collect(_ id: Int) -> Award? {
    guard let i = planes.firstIndex(where: { $0.id == id }), let a = planes[i].award else {
      return nil
    }
    planes.remove(at: i)
    badges.insert(a, at: 0)
    if let remote = a.remoteID { toAck.append(remote) }
    return a
  }
  public mutating func wear(_ id: Int) {
    if let i = badges.firstIndex(where: { $0.id == id }) { badges[i].worn = true }
  }
  public mutating func give(_ a: Award, entry: Int, now: Date) {
    refresh(now)
    if given[entry] == nil { given[entry] = a }
  }
}

public struct Ticket {
  private var current = 0
  public init() {}
  @discardableResult public mutating func next() -> Int {
    current += 1
    return current
  }
  public func valid(_ id: Int) -> Bool { id == current }
}
