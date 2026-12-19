// 和网页导出的 confetti.json 核对。把它加进测试资源。没有编译过。
import XCTest
@testable import JiangCore

final class ConfettiTests: XCTestCase {
    struct Answer: Decodable {
        struct One: Decodable { let i: Int; let kind, color: String; let size, spin, flip, phase: Double; let at: [[Double]] }
        let check: [One]
    }
    func testMatchesWeb() throws {
        let url = try XCTUnwrap(Bundle.module.url(forResource: "confetti", withExtension: "json"))
        let all = try JSONDecoder().decode(Answer.self, from: Data(contentsOf: url)).check
        XCTAssertEqual(Confetti.pieces.count, 118)
        for a in all {
            let p = Confetti.pieces[a.i]
            XCTAssertEqual(p.kind.rawValue, a.kind)
            XCTAssertEqual(p.color, a.color)
            for (x, y) in [(p.size, a.size), (p.spin, a.spin), (p.flip, a.flip), (p.phase, a.phase)] { XCTAssertEqual(x, y, accuracy: 1e-3) }
            for k in a.at {
                let got = p.path[Int(k[0])]
                guard k.count == 4 else { XCTAssertNil(got); continue }
                let g = try XCTUnwrap(got)
                XCTAssertEqual(g.x, k[1], accuracy: 1e-3); XCTAssertEqual(g.y, k[2], accuracy: 1e-3); XCTAssertEqual(g.age, k[3], accuracy: 1e-3)
            }
        }
    }
}
