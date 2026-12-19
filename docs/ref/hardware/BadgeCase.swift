// 奖牌里放的奖章：选哪几枚、怎么打包、怎么分包、演示怎么动。
// 只用 Foundation，放进 JiangCore，用 BadgeCaseTests.swift 测，不需要真机。没有编译过。

import Foundation

/// 一次要放进奖牌的内容。key 相同就是同一批，不用重传。
public struct BadgeCase {
    public static let room = 10
    /// 每帧都写这个值，固件就当成奖章集：不轮播，摇一下换一枚。
    public static let stay: UInt16 = 65535

    public let key: String
    public let frames: [Data]
    public init(key: String, frames: [Data]) { self.key = key; self.frames = frames }

    /// 戴着的排最前，其余保持原顺序（本来就是最新在前），最多 10 枚。
    public static func shelf<B>(_ badges: [B], worn: (B) -> Bool) -> [B] {
        Array((badges.filter(worn) + badges.filter { !worn($0) }).prefix(room))
    }

    /// HCA1，小端。一枚也这样打包。
    public func packed() throws -> Data {
        guard (1...120).contains(frames.count) else { throw MedalError.badFile }
        let total = 12 + frames.reduce(0) { $0 + 6 + $1.count }
        guard total <= 1_048_576 else { throw MedalError.badFile }
        var d = Data(capacity: total)
        d.append(contentsOf: Array("HCA1".utf8))
        d.appendLE(UInt16(frames.count)); d.appendLE(UInt16(0)); d.appendLE(UInt32(total))
        for f in frames {
            guard Self.isBaselineJPEG(f) else { throw MedalError.badFile }
            d.appendLE(Self.stay); d.appendLE(UInt32(f.count)); d.append(f)
        }
        return d
    }

    /// 固件只会解 Baseline JPEG，并且要正好是 240×240。
    public static func isBaselineJPEG(_ data: Data) -> Bool {
        let b = [UInt8](data)
        guard b.count > 4, b[0] == 0xFF, b[1] == 0xD8, b[b.count - 2] == 0xFF, b[b.count - 1] == 0xD9 else { return false }
        var p = 2
        while p + 8 < b.count, b[p] == 0xFF {
            let mark = b[p + 1]
            if mark == 0xC0 {
                return Int(b[p + 5]) << 8 | Int(b[p + 6]) == 240 && Int(b[p + 7]) << 8 | Int(b[p + 8]) == 240
            }
            if mark == 0xC1 || mark == 0xC2 || mark == 0xDA { return false }
            p += 2 + (Int(b[p + 2]) << 8 | Int(b[p + 3]))
        }
        return false
    }

    /// IEEE CRC32，8 位小写十六进制。"123456789" 是 cbf43926。
    public static func crc32(_ data: Data) -> String {
        var c: UInt32 = 0xFFFF_FFFF
        for x in data {
            c ^= UInt32(x)
            for _ in 0..<8 { c = (c >> 1) ^ (c & 1 == 1 ? 0xEDB8_8320 : 0) }
        }
        return String(format: "%08x", c ^ 0xFFFF_FFFF)
    }
}

extension Data {
    fileprivate mutating func appendLE<T: FixedWidthInteger>(_ v: T) {
        Swift.withUnsafeBytes(of: v.littleEndian) { append(contentsOf: $0) }
    }
}

public enum MedalError: Error { case away, refused, slow, badFile }

/// 传输要用到的四件事。真机由 MedalLink 实现，测试里用假的。
@MainActor public protocol MedalWire: AnyObject {
    /// 发一条命令，等一行回复；回复是 ERR 就抛错
    func send(_ text: String, timeout: Double) async throws -> String
    /// 写一包图片数据，等系统允许再写
    func write(_ data: Data) async throws
    /// 开始新的一次传输，清掉旧的进度和错误
    func resetProgress()
    /// 等到设备说收满 bytes 字节
    func waitProgress(_ bytes: Int, timeout: Double) async throws
}

@MainActor public enum MedalUpload {
    /// 每 8192 字节停下来等一次确认；窗口最后一包要截短，不能跨过边界，否则会互相等死。
    public static func run(_ file: Data, maxPacket: Int, over wire: MedalWire) async throws {
        wire.resetProgress()
        let ready = try await wire.send("START_ANIM \(file.count) \(BadgeCase.crc32(file))", timeout: 5)
        do {
            let words = ready.split(separator: " ")
            guard words.first == "READY", words.count == 2, let limit = Int(words[1]) else { throw MedalError.refused }
            let size = max(1, min(limit, maxPacket, 500))
            var at = 0
            while at < file.count {
                let edge = min(file.count, at + 8192)
                while at < edge {
                    let next = min(edge, at + size)
                    try await wire.write(file.subdata(in: file.startIndex + at ..< file.startIndex + next))
                    at = next
                }
                try await wire.waitProgress(edge, timeout: 15)
            }
            let done = try await wire.send("END", timeout: 45)
            guard done.hasPrefix("OK ANIM") else { throw MedalError.refused }
        } catch {
            // 设备收到后丢掉这次的，旧的还在
            _ = try? await wire.send("ABORT", timeout: 3)
            throw error
        }
    }
}

/// App 里透明方块的演示：每 4 秒自己摇 0.6 秒，摇到 0.48 秒换下一枚。
public struct CubePose: Equatable {
    public var index = 0
    public var dx = 0.0, degrees = 0.0   // 整个方块
    public var lift = 0.0                // 奖章上下浮动，画布单位
    public var fade = 1.0                // 刚换上的 0.5 秒淡入

    public static func at(_ t: Double, count: Int, reduceMotion: Bool = false) -> CubePose {
        var p = CubePose()
        let turn = count > 1 ? Int(t / 4) : 0, part = t - Double(turn) * 4
        let swap = reduceMotion ? 0 : 0.48
        if count > 1 { p.index = (turn == 0 ? 0 : turn - (part < swap ? 1 : 0)) % count }
        guard !reduceMotion else { return p }
        // 浮动：2 到 −4，单程 3.4 秒
        let leg = (t / 3.4).truncatingRemainder(dividingBy: 2)
        p.lift = 2 - 6 * smooth(leg < 1 ? leg : 2 - leg)
        if turn > 0 {
            if part < 0.6 {
                let keys = [0.0, -1, 1, -1, 1, 0], x = part / 0.12, i = min(4, Int(x))
                let v = keys[i] + (keys[i + 1] - keys[i]) * smooth(x - Double(i))
                p.dx = 9 * v; p.degrees = 5 * v
            }
            if part >= swap { p.fade = min(1, (part - swap) / 0.5) }
        }
        return p
    }
    private static func smooth(_ x: Double) -> Double { let t = min(1, max(0, x)); return t * t * (3 - 2 * t) }
}
