import Foundation
import JiangCore
import Security

// The delete queue must survive an offline reset, including an app restart.
struct Identity: Codable {
  var token: String?
  var deleting = [String]()
  static var query: [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "jiang.anonymous",
      kSecAttrAccount as String: Bundle.main.object(forInfoDictionaryKey: "JiangServer") as? String
        ?? "default",
    ]
  }
  static func read() throws -> Identity {
    var query = Self.query
    query[kSecReturnData as String] = true
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return Identity() }
    guard status == errSecSuccess, let data = result as? Data else { throw Problem.other }
    return try JSONDecoder().decode(Self.self, from: data)
  }
  func save() throws {
    let attributes: [String: Any] = [
      kSecValueData as String: try JSONEncoder().encode(self),
      kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
    ]
    var status = SecItemUpdate(Self.query as CFDictionary, attributes as CFDictionary)
    if status == errSecItemNotFound {
      status = SecItemAdd(Self.query.merging(attributes) { $1 } as CFDictionary, nil)
    }
    guard status == errSecSuccess else { throw Problem.other }
  }
}
extension Diary {
  var testing: Bool { file.lastPathComponent != "journal.json" || !persist }
  var pool: [Entry] {
    (demo || scripted ? Entry.examples : feed).filter { book.given[$0.id] == nil }
  }
  var hasMore: Bool { pool.contains { f in !batch.contains { $0.id == f.id } } }
  func fill(next: Bool = false) {
    guard panel == nil else { return }
    let all = pool
    var picks =
      next
      ? []
      : batch.compactMap { old in book.given[old.id] != nil ? old : all.first { $0.id == old.id } }
    if next { skipped.formUnion(batch.map { $0.id }) }
    var rest = all.filter { f in !skipped.contains(f.id) && !picks.contains { $0.id == f.id } }
    if rest.isEmpty && picks.isEmpty {
      skipped = []
      rest = all
    }
    picks += rest.prefix(3 - picks.count)
    batch = picks
  }
  /// 开着时不和后端交换，演示的纸条不会上传
  func setDemo(_ on: Bool) {
    guard demo != on else { return }
    demo = on
    if !testing { UserDefaults.standard.set(on, forKey: "demo") }
    syncTask?.cancel()
    batch = []
    skipped = []
    if !on {
      book.dropExamples()
      nextSync = .distantPast
      poll()
    }
  }
  func restoreDay() {
    book.restoreDay()
    batch = []
    skipped = []
    notify("还原了")
  }
  func pauseSync() {
    active = false
    syncTask?.cancel()
  }
  func wakeSync() {
    active = true
    nextSync = .distantPast
    poll()
  }
  func poll() {
    guard active, !testing, !demo, let api, syncTask == nil, now() >= nextSync else {
      return
    }
    let rev = generation
    syncTask = Task {
      defer { syncTask = nil }
      do {
        var identity = try Identity.read()
        @MainActor func check() throws {
          try Task.checkCancellation()
          guard rev == generation, active, !demo else { throw CancellationError() }
        }
        while let old = identity.deleting.first {
          do { try await api.leave(old) } catch Problem.who {}
          try check()
          identity.deleting.removeFirst()
          try identity.save()
        }
        guard !book.name.isEmpty else {
          nextSync = now() + 5
          return
        }
        if identity.token == nil {
          let new = try await api.join(book.seed)
          if generation != rev {
            var updated = try Identity.read()
            updated.deleting.append(new)
            try updated.save()
            return
          }
          identity.token = new
          try identity.save()
        }
        try check()
        guard let token = identity.token else { return }
        for p in book.planes where p.remoteID == nil && p.award == nil && !p.example {
          let remote = try await api.publish(p, token: token)
          try check()
          book.sent(p.key, id: remote)
        }
        for id in book.toAck {
          guard persisted else { throw Problem.other }
          try await api.opened(id, token: token)
          try check()
          book.toAck.removeAll { $0 == id }
        }
        let state = try await api.sync(token)
        try check()
        let previous = book
        var merged = previous
        merged.merge(state)
        if merged != previous { book = merged }
        feed = state.feed.filter { (0..<27).contains($0.seed) && !library.choices($0.tag).isEmpty }
        fill()
        nextSync = now() + 5
      } catch Problem.who {
        if rev == generation {
          forgetToken()
          nextSync = .distantPast
        }
      } catch is CancellationError {} catch {
        if rev == generation && !Task.isCancelled { nextSync = now() + 15 }
      }
    }
  }
  func forgetToken() {
    do {
      var id = try Identity.read()
      id.token = nil
      try id.save()
      book.lostAccount()
    } catch { notify(Problem.other.message) }
  }
  func clearIdentity() -> Bool {
    generation += 1
    syncTask?.cancel()
    if !testing {
      do {
        var id = try Identity.read()
        if let t = id.token { id.deleting.append(t) }
        id.token = nil
        try id.save()
      } catch {
        notify(Problem.other.message)
        return false
      }
    }
    skipped = []
    feed = []
    batch = []
    nextSync = .distantPast
    return true
  }
}
