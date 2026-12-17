import XCTest
@testable import FadioCore

final class FlexibleIDTests: XCTestCase {
    func testDecodesNumbersAndStringsAndEncodesBackTheSameWay() throws {
        let ids = try JSONDecoder().decode([FlexibleID].self, from: Data(#"[812, "abc", 4012.0]"#.utf8))
        XCTAssertEqual(ids.map(\.rawValue), ["812", "abc", "4012"])
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(ids), as: UTF8.self), #"[812,"abc",4012]"#)
        XCTAssertEqual(FlexibleID(812), FlexibleID("812"))
    }
}
