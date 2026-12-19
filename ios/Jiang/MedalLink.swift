// 实体奖牌的配对和连接。iOS 18 起。
// 真机配对与传输验收见 docs/HARDWARE.md。
// 流程：系统选择框 → 拿到 bluetoothIdentifier → CoreBluetooth 连接并一直保持 → 断了自动等它回来。
// 连上后自动把奖章放进去。打包和分包在 BadgeCase.swift，单张图在 BadgeFrame.swift。

import AccessorySetupKit
import CoreBluetooth
import JiangCore
import Observation
import OSLog
import UIKit

@MainActor @Observable
final class MedalLink: NSObject, MedalWire {
  enum State { case none, away, linking, on }
  /// INFO 的回复。model 和 fw 只有新固件才有。
  struct Info: Decodable {
    var rot, bl, bytes: Int
    var sleep_s: Int?
    var model: String?
  }
  /// 两款设备，功能一样：全息版（有棱镜，黑底、镜像）和小方块版（直接看屏幕，米白底）。镜像由固件管，App 不用管。
  enum Kind: String, CaseIterable {
    case holo, nano
    /// 设置页和系统选择框里都用这个名字
    var name: String { self == .holo ? "全息版" : "小方块版" }
    /// 每款自己的广播 ID，选择框靠它分清两款。固件里是 PRODUCT，也要写在 Info.plist 里
    var product: CBUUID {
      CBUUID(
        string: self == .holo
          ? "7A100011-6B36-4D47-A531-6CF3E591A100" : "7A100012-6B36-4D47-A531-6CF3E591A100")
    }
  }
  /// 配对过的奖牌。可以有多块，同一时间只连 current 这一块
  struct Device: Identifiable, Equatable {
    let id: UUID
    var kind: Kind
  }
  private(set) var devices = [Device]()
  private(set) var current: UUID?
  /// 正在用的是哪一款。不在身边时也能画对
  private(set) var kind = Kind.holo

  /// 同一款有两块以上时加编号
  func label(_ d: Device) -> String {
    let same = devices.filter { $0.kind == d.kind }
    guard same.count > 1, let i = same.firstIndex(of: d) else { return d.kind.name }
    return "\(d.kind.name) \(i + 1)"
  }

  #if DEBUG
    private var simulated = false
    func simulateConnection(two: Bool = false) {
      simulated = true
      state = .on
      kind = .nano
      info = Info(rot: 0, bl: 70, bytes: 0, sleep_s: 60, model: "nano")
      devices = (two ? [Kind.holo, .nano] : [.nano]).map { Device(id: UUID(), kind: $0) }
      current = devices.last?.id
    }
  #endif
  private(set) var state: State = .none
  private(set) var info: Info?
  private(set) var pickerError: String?
  private(set) var loading = false  // 「正在放奖章」

  /// App 启动时设一次：返回现在要放进去的奖章，没有就返回 nil。
  /// key 用 10 枚的外观拼成；画图较慢，所以放在 draw 里，真要传才画。
  var shelf: (() -> (key: String, draw: @MainActor (Kind) throws -> [Data])?)?

  static let service = CBUUID(string: "7A100001-6B36-4D47-A531-6CF3E591A100")
  static let control = CBUUID(string: "7A100002-6B36-4D47-A531-6CF3E591A100")

  static let dataID = CBUUID(string: "7A100003-6B36-4D47-A531-6CF3E591A100")

  private(set) var storedCount = 0
  private var started = false
  private var foreground = false
  private var removing = false

  func setForeground(_ visible: Bool) {
    guard foreground != visible else { return }
    foreground = visible
    guard visible, accessory != nil, !removing else { return }  // 退到后台不主动断开，回来再检查
    uploadFailures = 0
    if state == .on, peripheral?.state == .connected {
      guard !loading else { return }
      // 看着连着，其实可能早断了：问一声，没回就会自动重连
      Task {
        if (try? await send("INFO")) != nil { stock() }
      }
    } else if peripheral?.state == .connected, settling != nil {
      return  // 正在握手，别打断
    } else {
      reconnect(after: 0)
    }
  }

  private static let log = Logger(subsystem: "jiang", category: "medal")

  private let session = ASAccessorySession()
  private var accessory: ASAccessory?
  private var picked: ASAccessory?
  private var central: CBCentralManager?
  private var peripheral: CBPeripheral?
  private var ctl: CBCharacteristic?
  private var dat: CBCharacteristic?
  private var got = 0
  private var expectedBytes = 0
  private var lost: MedalError?
  private var later: Task<Void, Never>?
  private var retryTask: Task<Void, Never>?
  private var settling: Task<Void, Never>?  // 连上后 8 秒内没握完手就重来
  private var patience: Task<Void, Never>?  // 等太久就显示「不在身边」，连接请求还留着
  private var uploadFailures = 0
  private var buffer = Data()
  private var waiting: CheckedContinuation<String, Error>?
  private var ticket = 0
  private var busy = false

  /// App 启动时调一次，授权由系统管理。
  func start() {
    guard !started else { return }
    #if targetEnvironment(simulator)
      return
    #else
      started = true
      session.activate(on: .main) { [weak self] event in
        MainActor.assumeIsolated { self?.handle(event) }
      }
    #endif
  }

  private func handle(_ event: ASAccessoryEvent) {
    switch event.eventType {
    case .activated:
      refreshDevices()
      let last = UserDefaults.standard.string(forKey: "medal.current").flatMap(UUID.init)
      let all = session.accessories
      if let a = all.first(where: { $0.bluetoothIdentifier == last }) ?? all.first { adopt(a) }
    case .accessoryAdded:
      picked = event.accessory
    case .pickerDidDismiss:
      // 等选择框收起来再连，避免两个界面打架
      if let a = picked {
        picked = nil
        refreshDevices()
        adopt(a)
      }
    case .accessoryRemoved:
      // 用户也可能在系统「设置」里移除
      if let id = event.accessory?.bluetoothIdentifier { removed(id) }
    default:
      break
    }
  }

  /// 「添加硬件」
  func add(holo: UIImage, nano: UIImage) {
    pickerError = nil
    guard started else {
      pickerError = "没连上，靠近一点再试"
      return
    }
    // ID 必须写在 Info.plist 里，否则会崩溃。只认 ID 不认蓝牙名：iOS 会缓存旧名字
    func item(_ kind: Kind, _ image: UIImage) -> ASPickerDisplayItem {
      let d = ASDiscoveryDescriptor()
      d.bluetoothServiceUUID = kind.product
      return ASPickerDisplayItem(name: kind.name, productImage: image, descriptor: d)
    }
    session.showPicker(for: [item(.holo, holo), item(.nano, nano)]) { [weak self] error in
      let code = (error as? ASError)?.code
      guard error != nil, code != .userCancelled else { return }
      Task { @MainActor in self?.pickerError = "没连上，靠近一点再试" }
    }
  }

  /// 「取消配对」。系统里的授权一起收回。
  func remove() async {
    guard let a = accessory, !removing else { return }
    removing = true
    defer { removing = false }
    later?.cancel()
    while loading { do { try await Task.sleep(for: .milliseconds(50)) } catch { return } }
    // 新固件收到 CLEAR 会清掉奖章，回到配对画面；不在身边就算了
    if state == .on, info?.model != nil { _ = try? await send("CLEAR") }
    do {
      let id = a.bluetoothIdentifier
      try await session.removeAccessory(a)
      if let id { removed(id) }
    } catch {
      if accessory != nil { pickerError = "没改成，靠近一点再试" }
    }
  }

  /// 「从头开始」：全部取消
  func removeAll() async {
    for _ in devices {
      let before = current
      await remove()
      if current == before { return }  // 没取消成，别反复试
    }
  }

  /// 换一块用。马上断开现在这块，连选中的那块，连上后自动放奖章
  func choose(_ id: UUID) {
    guard current != id, !removing else { return }
    #if DEBUG
      if simulated, let d = devices.first(where: { $0.id == id }) {
        current = id
        kind = d.kind
        return
      }
    #endif
    guard let a = session.accessories.first(where: { $0.bluetoothIdentifier == id }) else { return }
    adopt(a)
  }

  /// 哪一款：先信设备自己报过的，再看配对时认的广播 ID
  private func kind(of a: ASAccessory) -> Kind {
    if let id = a.bluetoothIdentifier,
      let saved = UserDefaults.standard.string(forKey: "medal.kind.\(id)").flatMap(Kind.init)
    {
      return saved
    }
    return Kind.allCases.first { $0.product == a.descriptor.bluetoothServiceUUID } ?? .holo
  }
  private func refreshDevices(without gone: UUID? = nil) {
    devices = session.accessories.compactMap { a in
      guard let id = a.bluetoothIdentifier, id != gone else { return nil }
      return Device(id: id, kind: kind(of: a))
    }
  }
  /// 一块被取消了。是正在用的那块，就换到剩下的第一块。重复调用没关系
  private func removed(_ id: UUID) {
    UserDefaults.standard.removeObject(forKey: "medal.kind.\(id)")
    UserDefaults.standard.removeObject(forKey: "medal.put.\(id)")
    refreshDevices(without: id)
    guard current == id else { return }
    detach()
    if let next = session.accessories.first(where: {
      $0.bluetoothIdentifier != nil && $0.bluetoothIdentifier != id
    }) {
      adopt(next)
    }
  }

  private func adopt(_ a: ASAccessory) {
    if accessory != nil, current != a.bluetoothIdentifier { detach() }
    accessory = a
    current = a.bluetoothIdentifier
    kind = kind(of: a)
    if let current { UserDefaults.standard.set(current.uuidString, forKey: "medal.current") }
    state = .linking
    // 有了授权再建 CBCentralManager，这样不会弹蓝牙权限
    if central == nil {
      central = CBCentralManager(delegate: self, queue: .main)
    } else {
      connect()
    }
  }

  private func connect() {
    guard foreground, !removing, let c = central, c.state == .poweredOn,
      let id = accessory?.bluetoothIdentifier
    else { return }
    guard let p = c.retrievePeripherals(withIdentifiers: [id]).first else {
      state = .away
      scheduleRetry()
      return
    }
    retryTask?.cancel()
    peripheral = p
    p.delegate = self
    Self.log.info("connect, state \(p.state.rawValue)")
    switch p.state {
    case .connected:
      shakeHands(p)
    case .disconnecting:
      scheduleRetry(0.5)  // 上一次还没断干净，等一下再连。不能什么都不做，否则再也连不上
    default:
      // connect 不会超时：设备不在身边就一直等，回来了自动连上
      if p.state == .disconnected { c.connect(p) }
      patience?.cancel()
      patience = Task { [weak self] in
        do { try await Task.sleep(for: .seconds(5)) } catch { return }
        if let self, self.peripheral === p, p.state != .connected { self.state = .away }
      }
    }
  }

  /// 连上以后：找服务 → 订阅 → INFO。任何一步卡住都重来。
  private func shakeHands(_ p: CBPeripheral) {
    patience?.cancel()
    settling?.cancel()
    buffer = Data()
    ctl = nil
    dat = nil
    state = .linking
    settling = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(8)) } catch { return }
      guard let self, self.peripheral === p, self.state != .on else { return }
      Self.log.error("handshake timed out")
      self.reconnect(after: 1)
    }
    p.discoverServices([Self.service])
  }

  /// 「再连一次」：丢掉现在的连接请求，从头来
  func retryNow() {
    guard accessory != nil, !removing else { return }
    uploadFailures = 0
    reconnect(after: 0.3)
    state = .linking
  }

  /// 放下正在用的这块，不动系统里的配对
  private func detach() {
    later?.cancel()
    retryTask?.cancel()
    settling?.cancel()
    patience?.cancel()
    uploadFailures = 0
    storedCount = 0
    if let p = peripheral {
      p.delegate = nil
      central?.cancelPeripheralConnection(p)
    }
    accessory = nil
    current = nil
    lost = .away  // 正在传的马上停，设备上旧的奖章还在
    peripheral = nil
    ctl = nil
    dat = nil
    info = nil
    drop(.away)
    state = .none
  }

  // MARK: 命令。一次只发一条，不带换行；回复会拆片，按 \n 拼回来。

  /// 「转一下」
  func turn() async throws {
    guard let i = info else { throw MedalError.away }
    // 新固件只转四个方向；旧固件不报 model，八种轮着来
    info?.rot = try await set(
      "ROT", i.model == nil ? (i.rot + 5) % 8 : (i.rot & 4) | ((i.rot + 1) & 3))
  }
  /// 设置页三档：暗 30、正常 70、亮 100
  func brightness(_ percent: Int) async throws { info?.bl = try await set("BL", percent) }
  /// 设置页三档：1 分钟 60、5 分钟 300、常亮 0
  func sleep(after seconds: Int) async throws { info?.sleep_s = try await set("SLEEP", seconds) }

  /// 设备回「OK BL 70」，以它回的数为准。设备自己会记住，App 不用存。
  private func set(_ name: String, _ value: Int) async throws -> Int {
    while loading { try await Task.sleep(for: .milliseconds(50)) }
    guard !removing, state == .on else { throw MedalError.away }
    let line = try await send("CFG \(name) \(value)")
    guard line.hasPrefix("OK \(name) "), let value = line.split(separator: " ").dropFirst(2).first,
      let v = Int(value)
    else { throw MedalError.refused }
    return v
  }

  func send(_ text: String, timeout: Double = 3) async throws -> String {
    while busy { try await Task.sleep(for: .milliseconds(20)) }
    guard let p = peripheral, p.state == .connected, let c = ctl else { throw MedalError.away }
    busy = true
    defer { busy = false }
    ticket += 1
    let mine = ticket
    Task { @MainActor [weak self] in
      try? await Task.sleep(for: .seconds(timeout))
      guard let self, self.ticket == mine, self.waiting != nil else { return }
      Self.log.error("command timed out: \(text, privacy: .public)")
      self.drop(.slow)
      // 晚到的回复会错配给下一条命令，所以断开，干净地重连
      self.reconnect(after: 1)
    }
    let line = try await withCheckedThrowingContinuation {
      (k: CheckedContinuation<String, Error>) in
      waiting = k
      p.writeValue(Data(text.utf8), for: c, type: .withResponse)
    }
    if line.hasPrefix("ERR") { throw MedalError.refused }
    return line
  }

  // MARK: 放奖章

  /// 收到新奖章、戴上或摘下后调。等 3 秒再传，免得和得奖动画抢。
  func badgesChanged() {
    uploadFailures = 0
    later?.cancel()
    later = Task { [weak self] in
      try? await Task.sleep(for: .seconds(3))
      if !Task.isCancelled { self?.stock() }
    }
  }

  private func stock() {
    guard foreground, !removing, !loading, uploadFailures < 3, state == .on, let p = peripheral, let id = current,
      let s = shelf?()
    else { return }
    let record = "medal.put.\(id)"  // 每块各记各的，来回换不用重传
    let old = UserDefaults.standard.dictionary(forKey: record)
    let kind = kind
    let key = kind.rawValue + "\n" + s.key  // 两种设备底色不同，换了要重传
    if old?["key"] as? String == key, old?["size"] as? Int == info?.bytes {
      storedCount = s.key.split(separator: "\n").count
      return
    }  // 没变就不传
    loading = true
    Task {
      var ok = false
      do {
        let file = try BadgeCase(key: key, frames: s.draw(kind)).packed()
        expectedBytes = file.count
        try await MedalUpload.run(
          file, maxPacket: p.maximumWriteValueLength(for: .withoutResponse), over: self)
        guard self.peripheral === p, state == .on else { throw MedalError.away }
        storedCount = s.key.split(separator: "\n").count
        info?.bytes = file.count
        UserDefaults.standard.set(["key": key, "size": file.count], forKey: record)
        ok = true
        uploadFailures = 0
      } catch {
        // 不提示：旧的还在。重新连上会再传，连着失败 3 次就先停
        if current == id { uploadFailures += 1 }  // 换了一块不算失败
        Self.log.error("upload failed: \(String(describing: error), privacy: .public)")
      }
      loading = false
      // 重新连上时这次还没收尾，会错过那次的 stock()，这里补上
      if !ok, !removing, self.peripheral === p, state == .on { reconnect(after: 1) }
      if ok || self.peripheral !== p { stock() }  // 传的时候又有新奖章，或者换了一块
    }
  }

  func resetProgress() {
    got = 0
    lost = nil
  }
  func waitProgress(_ bytes: Int, timeout: Double) async throws {
    try await poll(timeout) { self.got >= bytes }
  }
  func write(_ data: Data) async throws {
    guard let p = peripheral, let c = dat else { throw MedalError.away }
    try await poll(15) { p.canSendWriteWithoutResponse }
    p.writeValue(data, for: c, type: .withoutResponse)
  }
  private func poll(_ timeout: Double, until done: () -> Bool) async throws {
    let end = ContinuousClock.now + .seconds(timeout)
    while true {
      if removing { throw MedalError.away }
      if let lost { throw lost }
      if peripheral?.state != .connected { throw MedalError.away }
      if done() { return }
      if ContinuousClock.now > end { throw MedalError.slow }
      try await Task.sleep(for: .milliseconds(4))
    }
  }

  private func drop(_ e: MedalError) {
    let k = waiting
    waiting = nil
    k?.resume(throwing: e)
  }

  private func received(_ d: Data) {
    buffer.append(d)
    while let i = buffer.firstIndex(of: 0x0A) {
      let line = String(decoding: buffer[buffer.startIndex..<i], as: UTF8.self).trimmingCharacters(
        in: .whitespaces)
      buffer = Data(buffer[buffer.index(after: i)...])
      if line.isEmpty { continue }
      if line.hasPrefix("PROG") {
        let fields = line.split(separator: " ")
        guard fields.count == 3, let bytes = Int(fields[1]), let total = Int(fields[2]),
          total == expectedBytes, bytes >= got, bytes <= total
        else {
          lost = .refused
          continue
        }
        got = bytes
        continue
      }
      if waiting == nil {
        if line.hasPrefix("ERR") { lost = .refused }
        continue
      }  // 传到一半设备报错
      let k = waiting
      waiting = nil
      k?.resume(returning: line)
    }
  }

  private func greet() async {
    guard let connection = peripheral else { return }
    do {
      let reply = try await send("INFO")
      guard peripheral === connection else { return }
      info = try JSONDecoder().decode(Info.self, from: Data(reply.utf8))
      kind = info?.model.flatMap(Kind.init) ?? .holo
      if let current {
        UserDefaults.standard.set(kind.rawValue, forKey: "medal.kind.\(current)")
        if let i = devices.firstIndex(where: { $0.id == current }) { devices[i].kind = kind }
      }
      settling?.cancel()
      settling = nil
      state = .on
      Self.log.info("on")
      stock()
    } catch {
      Self.log.error("INFO failed: \(String(describing: error), privacy: .public)")
      if peripheral === connection { reconnect(after: 1) }
    }
  }
}

extension MedalLink: @preconcurrency CBCentralManagerDelegate, @preconcurrency CBPeripheralDelegate
{
  func centralManagerDidUpdateState(_ c: CBCentralManager) {
    Self.log.info("bluetooth state \(c.state.rawValue)")
    if c.state == .poweredOn { connect() } else if accessory != nil { reconnect(after: 1) }
  }
  func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
    guard peripheral === p else {
      c.cancelPeripheralConnection(p)
      return
    }
    Self.log.info("didConnect")
    shakeHands(p)
  }
  func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
    Self.log.error("didFailToConnect \(String(describing: error), privacy: .public)")
    if peripheral === p { reconnect(after: 1) }
  }
  func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?)
  {
    Self.log.info("didDisconnect \(String(describing: error), privacy: .public)")
    // 已经在重新连了，这是上一次迟到的通知，不管它
    guard peripheral === p, p.state != .connecting, p.state != .connected else { return }
    reconnect(after: 1)
  }
  /// 唯一的重来入口：清掉旧连接，过一会儿从头连
  private func reconnect(after seconds: Double) {
    settling?.cancel()
    settling = nil
    patience?.cancel()
    peripheral?.delegate = nil
    if let p = peripheral, central?.state == .poweredOn, p.state != .disconnected {
      central?.cancelPeripheralConnection(p)
    }
    peripheral = nil
    ctl = nil
    dat = nil
    lost = .away
    drop(.away)
    guard accessory != nil else { return }
    state = .away
    scheduleRetry(seconds)
  }
  private func scheduleRetry(_ seconds: Double = 2.5) {
    retryTask?.cancel()
    retryTask = Task { [weak self] in
      do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
      self?.connect()
    }
  }
  func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
    guard let s = p.services?.first(where: { $0.uuid == Self.service }) else {
      reconnect(after: 1)
      return
    }
    p.discoverCharacteristics([Self.control, Self.dataID], for: s)
  }
  func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
    dat = s.characteristics?.first { $0.uuid == Self.dataID }
    guard dat != nil, let c = s.characteristics?.first(where: { $0.uuid == Self.control }) else {
      reconnect(after: 1)
      return
    }
    p.setNotifyValue(true, for: c)
  }
  func peripheral(
    _ p: CBPeripheral, didUpdateNotificationStateFor c: CBCharacteristic, error: Error?
  ) {
    guard c.isNotifying else {
      reconnect(after: 1)
      return
    }
    ctl = c  // 订阅成功以后才能发 INFO
    Task { await greet() }
  }
  func peripheral(_ p: CBPeripheral, didUpdateValueFor c: CBCharacteristic, error: Error?) {
    if let v = c.value { received(v) }
  }
}
