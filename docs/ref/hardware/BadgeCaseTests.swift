// 标准答案来自网页版导出的 sample.hca。把它加进测试资源。没有编译过。
import XCTest
@testable import JiangCore

@MainActor
final class BadgeCaseTests: XCTestCase {
    func sample() throws -> Data {
        // 放在 Swift 包里用 Bundle.module；放在 App 测试里改成 Bundle(for: Self.self)
        let url = try XCTUnwrap(Bundle.module.url(forResource: "sample", withExtension: "hca"))
        return try Data(contentsOf: url)
    }
    func frames(_ d: Data) -> [Data] {
        let b = [UInt8](d); var p = 12, out: [Data] = []
        while p < b.count {
            let n = Int(b[p + 2]) | Int(b[p + 3]) << 8 | Int(b[p + 4]) << 16 | Int(b[p + 5]) << 24
            out.append(Data(b[p + 6 ..< p + 6 + n])); p += 6 + n
        }
        return out
    }

    func testCRC() throws {
        XCTAssertEqual(BadgeCase.crc32(Data("123456789".utf8)), "cbf43926")
        XCTAssertEqual(BadgeCase.crc32(try sample()), "473bda5e")
    }
    func testPackMatchesWeb() throws {
        let d = try sample(), f = frames(d)
        XCTAssertEqual(f.map(\.count), [11831, 12183, 11338])
        XCTAssertTrue(f.allSatisfy(BadgeCase.isBaselineJPEG))
        XCTAssertEqual(try BadgeCase(key: "", frames: f).packed(), d)
        XCTAssertThrowsError(try BadgeCase(key: "", frames: []).packed())
        XCTAssertThrowsError(try BadgeCase(key: "", frames: [Data([1, 2, 3])]).packed())
    }
    func testShelf() {
        let all = (0..<12).map { (id: $0, worn: $0 == 11) }
        XCTAssertEqual(BadgeCase.shelf(all, worn: { $0.worn }).map { $0.id }, [11, 0, 1, 2, 3, 4, 5, 6, 7, 8])
    }

    func testUpload() async throws {
        let d = try sample(), m = FakeMedal()
        try await MedalUpload.run(d, maxPacket: 182, over: m)
        XCTAssertEqual(m.stored, d)
        XCTAssertEqual(Array(m.packets.prefix(47)), Array(repeating: 182, count: 45) + [2, 182])
        XCTAssertEqual(m.log.last, "END")
    }
    func testPacketNeverExceedsReady() async throws {
        let m = FakeMedal(); m.limit = 20
        try await MedalUpload.run(try sample(), maxPacket: 500, over: m)
        XCTAssertEqual(m.packets.max(), 20)
    }
    func testDropKeepsOld() async throws {
        let m = FakeMedal(); m.stored = Data([9]); m.failAfter = 20000
        do { try await MedalUpload.run(try sample(), maxPacket: 182, over: m); XCTFail("应该抛错") } catch {}
        XCTAssertEqual(m.stored, Data([9]))
        XCTAssertEqual(m.log.last, "ABORT")
    }

    func testCubePose() {
        XCTAssertEqual([0, 3.9, 4.4, 4.5, 8.4, 8.5].map { CubePose.at($0, count: 3).index }, [0, 0, 0, 1, 1, 2])
        XCTAssertEqual(CubePose.at(12.5, count: 3).index, 0)
        XCTAssertEqual(CubePose.at(4.12, count: 3).dx, -9, accuracy: 0.01)
        XCTAssertEqual(CubePose.at(99, count: 1).dx, 0)
        XCTAssertEqual(CubePose.at(0, count: 1).lift, 2, accuracy: 0.01)
        XCTAssertEqual(CubePose.at(3.4, count: 1).lift, -4, accuracy: 0.01)
        XCTAssertEqual(CubePose.at(4, count: 3, reduceMotion: true), CubePose(index: 1))
    }
}

/// 照固件的规则来：每收满 8192 字节报一次进度，包超长就报错。
@MainActor
private final class FakeMedal: MedalWire {
    var limit = 182, failAfter = Int.max
    var stored = Data(), packets: [Int] = [], log: [String] = []
    private var incoming = Data(), total = 0, crc = "", reported = 0

    func send(_ text: String, timeout: Double) async throws -> String {
        let w = text.split(separator: " ").map(String.init)
        log.append(w[0])
        switch w[0] {
        case "START_ANIM": total = Int(w[1])!; crc = w[2]; incoming = Data(); reported = 0; return "READY \(limit)"
        case "END":
            guard incoming.count == total, BadgeCase.crc32(incoming) == crc else { throw MedalError.refused }
            stored = incoming; return "OK ANIM bytes=\(total)"
        default: incoming = Data(); return "OK ABORT"
        }
    }
    func write(_ data: Data) async throws {
        guard data.count <= limit, incoming.count + data.count <= total else { throw MedalError.refused }
        packets.append(data.count); incoming.append(data)
        if incoming.count > failAfter { throw MedalError.away }
        if incoming.count - reported >= 8192 || incoming.count == total { reported = incoming.count }
    }
    func resetProgress() { reported = 0 }
    func waitProgress(_ bytes: Int, timeout: Double) async throws {
        if reported < bytes { throw MedalError.slow }   // 真机上这里就是互相等死
    }
}
